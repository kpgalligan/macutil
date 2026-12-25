import AppKit
import Foundation
import MaceyCore
import Observation

/// `.screenCommand` and `.dismissingCommand` ids the Switch Windows screen handles.
public enum WindowSwitcherCommand {
    public static let activate = "switch"
    public static let minimize = "minimize"
    public static let close = "close"
    public static let allowAccess = "allow-access"
}

/// State of the pushed Switch Windows screen: the windows open when it appeared, query and selection.
@MainActor
@Observable
public final class WindowSwitcherScreenModel: ScreenModel {
    private struct Row {
        let id: String
        var window: OpenWindow
    }

    private static let tintHex = "#1f7a54"

    public let title = "Switch Windows"
    public let placeholder = "Search open windows by title or app"

    @ObservationIgnored private let windows: any WindowListing
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let alert: @MainActor () -> Void
    /// The front app's focused window when the screen opened.
    @ObservationIgnored private let currentWindow: WindowHandle?

    /// The front app's windows first, led by its focused window.
    private var snapshot: [Row]
    private var storedQuery: String
    public private(set) var selection = 0

    public init(
        query: String,
        windows: any WindowListing,
        frontApps: any FrontAppProviding,
        permission: any AccessibilityPermission,
        alert: @escaping @MainActor () -> Void = { NSSound.beep() }
    ) {
        self.windows = windows
        self.permission = permission
        self.alert = alert
        storedQuery = query

        var ordered = permission.isGranted ? windows.openWindows() : []
        var focused: WindowHandle?
        if let pid = frontApps.current?.pid {
            let front = ordered.filter { $0.handle.pid == pid }
            if !front.isEmpty {
                ordered = front + ordered.filter { $0.handle.pid != pid }
                if let handle = windows.focusedWindow(pid: pid),
                   let index = ordered.firstIndex(where: { $0.handle == handle }) {
                    ordered.insert(ordered.remove(at: index), at: 0)
                    focused = handle
                }
            }
        }
        currentWindow = focused
        snapshot = ordered.enumerated().map { index, window in
            Row(id: "window:\(window.handle.pid):\(index)", window: window)
        }
        selection = defaultSelection
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selection = defaultSelection
        }
    }

    public var results: [SearchResult] {
        guard permission.isGranted else { return [Self.allowAccessResult] }
        return rows.map(Self.result(for:))
    }

    public var selectedResult: SearchResult? {
        let results = self.results
        return results.indices.contains(selection) ? results[selection] : nil
    }

    public var notice: String? {
        guard permission.isGranted else { return nil }
        if snapshot.isEmpty { return "No open windows." }
        return rows.isEmpty ? "No matching windows." : nil
    }

    public func moveSelection(by delta: Int) {
        selection = min(max(selection + delta, 0), max(0, results.count - 1))
    }

    public func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selection = index
    }

    public func perform(command: String) {
        guard permission.isGranted else {
            if command == WindowSwitcherCommand.allowAccess { permission.request() }
            return
        }
        let rows = self.rows
        guard rows.indices.contains(selection) else { return }
        let row = rows[selection]
        let handle = row.window.handle
        switch command {
        case WindowSwitcherCommand.activate:
            if !windows.activate(handle) { alert() }
        case WindowSwitcherCommand.minimize:
            guard windows.minimize(handle) else {
                alert()
                return
            }
            if let index = snapshot.firstIndex(where: { $0.id == row.id }) {
                snapshot[index].window.isMinimized = true
            }
        case WindowSwitcherCommand.close:
            switch windows.close(handle) {
            case .closed:
                snapshot.removeAll { $0.id == row.id }
                selection = min(selection, max(0, self.rows.count - 1))
            case .stillOpen:
                // The app may be asking to confirm; bring its sheet forward.
                if !windows.activate(handle) { alert() }
            case .failed:
                alert()
            }
        default:
            break
        }
    }

    private var isBlank: Bool {
        storedQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The previous window when the list starts with the current one, as Cmd-Tab does.
    private var defaultSelection: Int {
        guard isBlank, snapshot.count >= 2, let currentWindow, snapshot[0].window.handle == currentWindow
        else { return 0 }
        return 1
    }

    /// The windows matching the query, best first; ties and a blank query keep the snapshot's order.
    private var rows: [Row] {
        guard !isBlank else { return snapshot }
        return snapshot.enumerated().compactMap { offset, row -> (offset: Int, row: Row, score: Int)? in
            let score = [row.window.title, row.window.appName]
                .compactMap { FuzzyMatcher.score(query: storedQuery, candidate: $0) }
                .max()
            return score.map { (offset, row, $0) }
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
        .map(\.row)
    }

    private static func result(for row: Row) -> SearchResult {
        let window = row.window
        var actions = [ResultAction(
            id: WindowSwitcherCommand.activate,
            title: "Switch to Window",
            effect: .dismissingCommand(WindowSwitcherCommand.activate)
        )]
        if !window.isMinimized {
            actions.append(command(WindowSwitcherCommand.minimize, "Minimize Window"))
        }
        actions.append(command(WindowSwitcherCommand.close, "Close Window"))
        return SearchResult(
            id: row.id,
            title: window.title.isEmpty ? window.appName : window.title,
            subtitle: window.isMinimized ? "\(window.appName) · Minimized" : window.appName,
            kind: .window,
            alias: nil,
            icon: window.appURL.map(IconSpec.fileIcon) ?? .symbol(name: "macwindow", tintHex: tintHex),
            actions: actions
        )
    }

    private static let allowAccessResult = SearchResult(
        id: "window:allow-access",
        title: "Allow Window Control",
        subtitle: "Switching windows needs Accessibility",
        kind: .command,
        alias: nil,
        icon: .symbol(name: "macwindow", tintHex: tintHex),
        actions: [command(WindowSwitcherCommand.allowAccess, "Allow Window Control")]
    )

    private static func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
