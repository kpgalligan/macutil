import AppKit
import Foundation
import MaceyCore
import Observation

/// `.screenCommand` and `.dismissingCommand` ids the Saved Window Layouts screen handles.
public enum SavedLayoutCommand {
    public static let restore = "restore"
    public static let save = "save"
    public static let replace = "replace"
    public static let delete = "delete"
    public static let allowAccess = "allow-access"
}

/// State of the pushed Saved Window Layouts screen: query, selection and the last command's message.
@MainActor
@Observable
public final class SavedLayoutsScreenModel: ScreenModel {
    private enum Row {
        case save(name: String)
        case layout(SavedLayout)

        var id: String {
            switch self {
            case .save: return "layout:save"
            case .layout(let layout): return SavedLayoutsScreenModel.rowID(layout.id)
            }
        }
    }

    private static let tintHex = "#1f7a54"

    public let title = "Saved Window Layouts"
    public let placeholder = "Search saved layouts or type a name to save one"

    @ObservationIgnored private let store: SavedLayoutStore
    @ObservationIgnored private let arranger: WindowArranger
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let alert: @MainActor () -> Void
    @ObservationIgnored private let now: @MainActor () -> Date
    /// The windows open when the screen appeared; nil without access.
    @ObservationIgnored private let snapshot: WindowSnapshot?

    private var storedQuery: String
    private var message: String?
    public private(set) var selection = 0

    public init(
        query: String,
        store: SavedLayoutStore,
        arranger: WindowArranger,
        permission: any AccessibilityPermission,
        alert: @escaping @MainActor () -> Void = { NSSound.beep() },
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.store = store
        self.arranger = arranger
        self.permission = permission
        self.alert = alert
        self.now = now
        storedQuery = query
        snapshot = permission.isGranted ? arranger.snapshot() : nil
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selection = 0
            message = nil
        }
    }

    public var results: [SearchResult] {
        rows.map(result(for:))
    }

    public var selectedResult: SearchResult? {
        selectedRow.map(result(for:))
    }

    /// Shown instead of the list.
    public var notice: String? {
        if store.loadFailed {
            return "Could not read the saved layouts file. Saved layouts are unavailable."
        }
        guard rows.isEmpty else { return nil }
        if store.library.layouts.isEmpty, isBlank {
            return "No saved layouts. Type a name and press Return to save the current windows."
        }
        return "No matching layouts."
    }

    /// One line above the list: the last command's message, else the access warning.
    public var status: String? {
        if let message { return message }
        guard !permission.isGranted else { return nil }
        return "Saved layouts need Accessibility. Allow Cut and Run in System Settings > Privacy & Security."
    }

    public func moveSelection(by delta: Int) {
        selection = min(max(selection + delta, 0), max(0, rows.count - 1))
    }

    public func select(_ index: Int) {
        guard rows.indices.contains(index) else { return }
        selection = index
    }

    public func perform(command: String) {
        switch command {
        case SavedLayoutCommand.restore, SavedLayoutCommand.save, SavedLayoutCommand.replace,
             SavedLayoutCommand.allowAccess:
            guard permission.isGranted else {
                permission.request()
                return
            }
        default:
            break
        }
        switch (command, selectedRow) {
        case (SavedLayoutCommand.save, .save(let name)):
            save(name)
        case (SavedLayoutCommand.restore, .layout(let layout)):
            restore(layout)
        case (SavedLayoutCommand.replace, .layout(let layout)):
            replace(layout)
        case (SavedLayoutCommand.delete, .layout(let layout)):
            delete(layout)
        default:
            break
        }
    }

    // MARK: - Private

    private var isBlank: Bool {
        storedQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var selectedRow: Row? {
        let rows = self.rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    /// The matching layouts, plus a save row for a new name. The save row leads unless the query starts an
    /// existing name, so Return on a new name saves instead of restoring a loose match.
    private var rows: [Row] {
        guard !store.loadFailed else { return [] }
        let library = store.library
        let layouts = library.matches(query: storedQuery).map(Row.layout)
        guard let name = SavedLayoutLibrary.normalizedName(storedQuery),
              library.layout(named: name) == nil,
              library.layouts.count < SavedLayoutLibrary.maxLayouts
        else { return layouts }
        let startsExistingName = library.layouts.contains {
            $0.name.range(of: name, options: [.anchored, .caseInsensitive]) != nil
        }
        return startsExistingName ? layouts + [.save(name: name)] : [.save(name: name)] + layouts
    }

    private func save(_ name: String) {
        guard let windows = captureWindows() else { return }
        guard let layout = store.add(name: name, windows: windows, at: now()) else {
            refuse("Could not save the layout.")
            return
        }
        message = "Saved \"\(layout.name)\" with \(Self.windowCount(layout.windows.count))."
        let id = Self.rowID(layout.id)
        selection = rows.firstIndex { $0.id == id } ?? 0
    }

    private func replace(_ layout: SavedLayout) {
        guard let windows = captureWindows() else { return }
        guard store.replaceWindows(id: layout.id, windows: windows, at: now()) else {
            refuse("Could not save the layout.")
            return
        }
        let count = store.library.layout(named: layout.name)?.windows.count ?? windows.count
        message = "Updated \"\(layout.name)\" with \(Self.windowCount(count))."
    }

    private func restore(_ layout: SavedLayout) {
        let outcome = arranger.restore(layout)
        var parts = ["Restored \(outcome.moved) of \(Self.windowCount(layout.windows.count))."]
        if !outcome.missing.isEmpty {
            var seen: Set<String> = []
            let missing = outcome.missing.map(\.appName).filter { seen.insert($0).inserted }
            parts.append("Not open: \(missing.joined(separator: ", ")).")
        }
        if outcome.failed > 0 {
            parts.append("\(outcome.failed) could not be moved.")
        }
        message = parts.joined(separator: " ")
        if !outcome.isComplete { alert() }
    }

    private func delete(_ layout: SavedLayout) {
        guard store.remove(id: layout.id) else {
            alert()
            return
        }
        selection = min(selection, max(0, rows.count - 1))
        message = "Deleted \"\(layout.name)\"."
    }

    /// nil, after telling the user, when there is nothing to save.
    private func captureWindows() -> [SavedWindow]? {
        let windows = arranger.capture()
        guard !windows.isEmpty else {
            refuse("No open windows to save.")
            return nil
        }
        return windows
    }

    private func refuse(_ reason: String) {
        message = reason
        alert()
    }

    private func result(for row: Row) -> SearchResult {
        switch row {
        case .save(let name):
            return SearchResult(
                id: row.id,
                title: "Save Current Windows as \"\(name)\"",
                subtitle: "Records every open window's app, title and position",
                kind: .command,
                alias: nil,
                icon: .symbol(name: "plus.rectangle.on.rectangle", tintHex: Self.tintHex),
                actions: [Self.command(SavedLayoutCommand.save, "Save Current Windows")]
            )
        case .layout(let layout):
            let missing = snapshot.map { arranger.plan(layout, in: $0).missing.count } ?? 0
            var subtitle = "\(layout.appNames.joined(separator: ", ")) · \(Self.windowCount(layout.windows.count))"
            if missing > 0 {
                subtitle += " · \(missing) not open"
            }
            let isGranted = permission.isGranted
            // An incomplete restore keeps the screen open to show what is missing.
            let restore = isGranted && missing == 0
                ? ActionEffect.dismissingCommand(SavedLayoutCommand.restore)
                : .screenCommand(SavedLayoutCommand.restore)
            var actions = [
                ResultAction(id: SavedLayoutCommand.restore, title: "Restore Layout", effect: restore),
                Self.command(SavedLayoutCommand.replace, "Replace with Current Windows"),
                Self.command(SavedLayoutCommand.delete, "Delete Layout"),
            ]
            if !isGranted {
                actions.append(Self.command(SavedLayoutCommand.allowAccess, "Allow Window Control"))
            }
            return SearchResult(
                id: row.id,
                title: layout.name,
                subtitle: subtitle,
                kind: .command,
                alias: nil,
                icon: .symbol(name: "rectangle.3.group", tintHex: Self.tintHex),
                actions: actions
            )
        }
    }

    private nonisolated static func rowID(_ id: UUID) -> String {
        "layout:\(id.uuidString)"
    }

    private static func windowCount(_ count: Int) -> String {
        count == 1 ? "1 window" : "\(count) windows"
    }

    private static func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
