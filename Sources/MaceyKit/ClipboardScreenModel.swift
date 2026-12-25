import Foundation
import MaceyCore
import Observation

/// `.screenCommand` and `.dismissingCommand` ids the clipboard screen handles.
public enum ClipboardCommand {
    public static let paste = "paste"
    public static let copy = "copy"
    public static let pin = "pin"
    public static let unpin = "unpin"
    public static let createSnippet = "create-snippet"
    public static let delete = "delete"
    public static let clear = "clear"
    public static let turnOn = "turn-on"
    public static let turnOff = "turn-off"
    public static let allowPaste = "allow-paste"
    public static let filterPrefix = "filter:"
}

/// State of the pushed Clipboard History screen: filter, query, selection and the paste target.
@MainActor
@Observable
public final class ClipboardScreenModel: ScreenModel {
    public static let pasteAskedDefaultsKey = "paste.accessAsked"
    static let resultID = "macey.clipboard-history"
    static let tintHex = "#a8482a"

    public let title = "Clipboard History"
    public let placeholder = "Type to filter clipboard"
    /// The app that was frontmost when the screen opened.
    public let target: FrontApp?

    @ObservationIgnored let store: ClipboardStore
    @ObservationIgnored private let clipboard: any ClipboardAccess
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let paster: any Pasting
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let now: @MainActor () -> Date

    private var storedQuery: String
    public private(set) var filter: ClipFilter = .all
    private var selectedID: UUID?
    private var pasteAsked: Bool

    public init(
        query: String,
        store: ClipboardStore,
        clipboard: any ClipboardAccess,
        frontApps: any FrontAppProviding,
        permission: any AccessibilityPermission,
        paster: any Pasting,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.store = store
        self.clipboard = clipboard
        self.permission = permission
        self.paster = paster
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.target = frontApps.current
        self.storedQuery = query
        self.pasteAsked = defaults.bool(forKey: Self.pasteAskedDefaultsKey)
        selectFirst()
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selectFirst()
        }
    }

    public var isEnabled: Bool {
        store.isEnabled
    }

    public var accessNotice: String? {
        guard store.isEnabled else { return nil }
        switch clipboard.accessState {
        case .denied:
            return "macOS is blocking Cut and Run from reading the clipboard. Allow it in System Settings > Privacy & Security."
        case .asks:
            return "macOS may ask before Cut and Run reads a copy. Choose Allow in System Settings > Privacy & Security to stop the alerts."
        case .allowed:
            return nil
        }
    }

    public var sections: [ClipSection] {
        store.history.sections(query: storedQuery, filter: filter, now: now(), calendar: calendar)
    }

    /// The selected item, or the first one when the selected item is gone.
    public var selectedItem: ClipItem? {
        let items = flatItems
        if let selectedID, let item = items.first(where: { $0.id == selectedID }) {
            return item
        }
        return items.first
    }

    public var selectedResult: SearchResult? {
        guard store.isEnabled else {
            return screenResult([command(ClipboardCommand.turnOn, "Turn On Clipboard History")])
        }
        guard let item = selectedItem else {
            var actions = [
                command(ClipboardCommand.filterPrefix + ClipFilter.all.rawValue, "Show All Types"),
                command(ClipboardCommand.clear, "Clear Unpinned History"),
                command(ClipboardCommand.turnOff, "Turn Off Clipboard History"),
            ]
            if let allow = allowPasteAction {
                actions.append(allow)
            }
            return screenResult(actions)
        }

        let copy = ResultAction(
            id: ClipboardCommand.copy,
            title: "Copy to Clipboard",
            effect: .dismissingCommand(ClipboardCommand.copy)
        )
        var actions: [ResultAction] = []
        if let target, permission.isGranted || !pasteAsked {
            actions.append(ResultAction(
                id: ClipboardCommand.paste,
                title: "Paste to \(target.name)",
                effect: .dismissingCommand(ClipboardCommand.paste)
            ))
        }
        actions.append(copy)
        actions.append(
            item.pinned
                ? command(ClipboardCommand.unpin, "Unpin")
                : command(ClipboardCommand.pin, "Pin")
        )
        if item.snippetText != nil {
            actions.append(ResultAction(
                id: ClipboardCommand.createSnippet,
                title: "Create Snippet",
                effect: .pushScreen(.snippetEditor, query: "clip:\(item.id.uuidString)")
            ))
        }
        actions.append(command(ClipboardCommand.delete, "Delete"))
        actions.append(command(ClipboardCommand.clear, "Clear Unpinned History"))
        actions.append(command(ClipboardCommand.turnOff, "Turn Off Clipboard History"))
        if let allow = allowPasteAction {
            actions.append(allow)
        }
        return SearchResult(
            id: "clip:\(item.id.uuidString)",
            title: item.rowTitle,
            subtitle: item.kind.label,
            kind: .command,
            alias: nil,
            icon: .symbol(name: item.kind.symbol, tintHex: item.kind.tintHex),
            actions: actions
        )
    }

    public func moveSelection(by delta: Int) {
        let items = flatItems
        guard !items.isEmpty else { return }
        let current = selectedItem.flatMap { item in items.firstIndex { $0.id == item.id } } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    public func select(id: UUID) {
        guard flatItems.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    public func setFilter(_ filter: ClipFilter) {
        self.filter = filter
        selectFirst()
    }

    public func perform(command: String) {
        switch command {
        case ClipboardCommand.paste:
            guard let item = selectedItem, let payload = store.payload(for: item) else { return }
            clipboard.write(payload)
            guard let target else { return }
            if permission.isGranted {
                paster.paste(into: target)
            } else {
                defaults.set(true, forKey: Self.pasteAskedDefaultsKey)
                pasteAsked = true
                permission.request()
            }
        case ClipboardCommand.copy:
            guard let item = selectedItem, let payload = store.payload(for: item) else { return }
            clipboard.write(payload)
        case ClipboardCommand.pin:
            guard let item = selectedItem else { return }
            store.setPinned(true, id: item.id)
        case ClipboardCommand.unpin:
            guard let item = selectedItem else { return }
            store.setPinned(false, id: item.id)
        case ClipboardCommand.delete:
            delete()
        case ClipboardCommand.clear:
            store.clearUnpinned()
        case ClipboardCommand.turnOn:
            store.isEnabled = true
        case ClipboardCommand.turnOff:
            store.isEnabled = false
        case ClipboardCommand.allowPaste:
            permission.request()
        case ScreenCommand.tab:
            let all = ClipFilter.allCases
            let index = all.firstIndex(of: filter) ?? 0
            setFilter(all[(index + 1) % all.count])
        default:
            if command.hasPrefix(ClipboardCommand.filterPrefix),
               let filter = ClipFilter(rawValue: String(command.dropFirst(ClipboardCommand.filterPrefix.count))) {
                setFilter(filter)
            }
        }
    }

    // MARK: - Private

    private var flatItems: [ClipItem] {
        sections.flatMap(\.items)
    }

    private var allowPasteAction: ResultAction? {
        guard target != nil, !permission.isGranted else { return nil }
        return command(ClipboardCommand.allowPaste, "Allow Paste to Apps")
    }

    private func selectFirst() {
        selectedID = flatItems.first?.id
    }

    private func delete() {
        guard let item = selectedItem else { return }
        let items = flatItems
        var replacement: UUID?
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            if items.indices.contains(index + 1) {
                replacement = items[index + 1].id
            } else if index > 0 {
                replacement = items[index - 1].id
            }
        }
        store.remove(id: item.id)
        selectedID = replacement
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }

    private func screenResult(_ actions: [ResultAction]) -> SearchResult {
        SearchResult(
            id: Self.resultID,
            title: title,
            subtitle: "",
            kind: .command,
            alias: nil,
            icon: .symbol(name: "clipboard", tintHex: Self.tintHex),
            actions: actions
        )
    }
}
