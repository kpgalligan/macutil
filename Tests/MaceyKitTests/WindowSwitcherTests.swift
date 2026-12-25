import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

/// A fixed window list; records every call and returns the configured outcomes.
@MainActor
final class FakeWindowListing: WindowListing {
    var windows: [OpenWindow] = []
    var focused: [Int32: WindowHandle] = [:]
    var activateResult = true
    var minimizeResult = true
    var closeOutcome = WindowCloseOutcome.closed
    private(set) var listCalls = 0
    private(set) var focusedCalls: [Int32] = []
    private(set) var activated: [WindowHandle] = []
    private(set) var minimized: [WindowHandle] = []
    private(set) var closed: [WindowHandle] = []

    @discardableResult
    func add(
        pid: Int32, app: String, title: String, appURL: URL? = nil, isMinimized: Bool = false
    ) -> WindowHandle {
        let handle = WindowHandle(pid: pid, token: AnyHashable("\(pid)-\(windows.count)"))
        windows.append(OpenWindow(handle: handle, title: title, appName: app, appURL: appURL, isMinimized: isMinimized))
        return handle
    }

    func openWindows() -> [OpenWindow] {
        listCalls += 1
        return windows
    }

    func focusedWindow(pid: Int32) -> WindowHandle? {
        focusedCalls.append(pid)
        return focused[pid]
    }

    func activate(_ window: WindowHandle) -> Bool {
        activated.append(window)
        return activateResult
    }

    func minimize(_ window: WindowHandle) -> Bool {
        minimized.append(window)
        return minimizeResult
    }

    func close(_ window: WindowHandle) -> WindowCloseOutcome {
        closed.append(window)
        return closeOutcome
    }
}

@MainActor
struct WindowSwitcherTests {
    let safariURL = URL(fileURLWithPath: "/Applications/Safari.app")
    let listing = FakeWindowListing()
    let permission = FakePermission(granted: true)
    let frontApps = FakeFrontApps(FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42))
    let alerts = LauncherModelTests.Counter()
    let notes: WindowHandle
    let news: WindowHandle
    let docs: WindowHandle
    let mail: WindowHandle

    init() {
        notes = listing.add(pid: 7, app: "Notes", title: "Shopping", isMinimized: true)
        news = listing.add(pid: 42, app: "Safari", title: "News", appURL: safariURL)
        docs = listing.add(pid: 42, app: "Safari", title: "Swift Docs", appURL: safariURL)
        mail = listing.add(pid: 9, app: "Mail", title: "")
        listing.focused[42] = docs
    }

    private func open(_ query: String = "") -> WindowSwitcherScreenModel {
        let alerts = self.alerts
        return WindowSwitcherScreenModel(
            query: query, windows: listing, frontApps: frontApps, permission: permission
        ) { alerts.count += 1 }
    }

    private func titles(_ screen: WindowSwitcherScreenModel) -> [String] {
        screen.results.map(\.title)
    }

    // MARK: Order and rows

    @Test func frontAppWindowsLeadWithTheFocusedOne() {
        let screen = open()
        #expect(titles(screen) == ["Swift Docs", "News", "Shopping", "Mail"])
        #expect(screen.results.map(\.id) == ["window:42:0", "window:42:1", "window:7:2", "window:9:3"])
        #expect(listing.listCalls == 1)
        #expect(listing.focusedCalls == [42])
        #expect(screen.notice == nil)
    }

    @Test func rowsDescribeTheirWindow() {
        let rows = open().results
        #expect(rows.allSatisfy { $0.kind == .window && $0.alias == nil })
        #expect(rows[0].subtitle == "Safari")
        #expect(rows[0].icon == .fileIcon(safariURL))
        #expect(rows[0].actions == [
            ResultAction(id: "switch", title: "Switch to Window", effect: .dismissingCommand("switch")),
            ResultAction(id: "minimize", title: "Minimize Window", effect: .screenCommand("minimize")),
            ResultAction(id: "close", title: "Close Window", effect: .screenCommand("close")),
        ])
        #expect(rows[2].subtitle == "Notes · Minimized")
        #expect(rows[2].actions.map(\.id) == ["switch", "close"])
        #expect(rows[3].title == "Mail")
        #expect(rows[3].icon == .symbol(name: "macwindow", tintHex: "#1f7a54"))
    }

    // MARK: Selection

    @Test func blankQueryStartsOnThePreviousWindow() {
        let screen = open()
        #expect(screen.selection == 1)
        #expect(screen.selectedResult?.title == "News")

        screen.query = "s"
        #expect(screen.selection == 0)
        screen.query = ""
        #expect(screen.selection == 1)
        screen.query = "  "
        #expect(screen.selection == 1)
        #expect(open("docs").selection == 0)
    }

    @Test func singleRowStartsOnItself() {
        listing.windows = listing.windows.filter { $0.handle == docs }
        let screen = open()
        #expect(screen.results.count == 1)
        #expect(screen.selection == 0)
    }

    @Test func unknownCurrentWindowStartsOnTheFirstRow() {
        listing.focused[42] = WindowHandle(pid: 42, token: AnyHashable("a dialog"))
        let screen = open()
        #expect(titles(screen) == ["News", "Swift Docs", "Shopping", "Mail"])
        #expect(screen.selection == 0)
    }

    @Test func focusedWindowIsSkippedWithoutAWindowOfTheFrontApp() {
        frontApps.current = FrontApp(name: "Finder", bundleID: "com.apple.finder", pid: 5)
        let screen = open()
        #expect(titles(screen) == ["Shopping", "News", "Swift Docs", "Mail"])
        #expect(screen.selection == 0)
        frontApps.current = nil
        #expect(open().selection == 0)
        #expect(listing.focusedCalls.isEmpty)
    }

    @Test func selectionClamps() {
        let screen = open()
        screen.moveSelection(by: 10)
        #expect(screen.selection == 3)
        screen.moveSelection(by: -10)
        #expect(screen.selection == 0)
        screen.select(2)
        #expect(screen.selection == 2)
        screen.select(9)
        #expect(screen.selection == 2)
    }

    // MARK: Filter

    @Test func filterMatchesTitleAndApp() {
        let screen = open()
        screen.query = "safari"
        #expect(titles(screen) == ["Swift Docs", "News"])
        screen.query = "shop"
        #expect(titles(screen) == ["Shopping"])
        screen.query = "mail"
        #expect(titles(screen) == ["Mail"])
        screen.query = "zzqx"
        #expect(screen.results.isEmpty)
        #expect(screen.selectedResult == nil)
        #expect(screen.notice == "No matching windows.")
        #expect(listing.listCalls == 1)
    }

    @Test func betterMatchesComeFirst() {
        let screen = open()
        // "News" starts with it; "Notes" only contains the letters in order.
        screen.query = "ne"
        #expect(titles(screen) == ["News", "Shopping"])
    }

    @Test func emptySnapshotHasANotice() {
        listing.windows = []
        let screen = open()
        #expect(screen.notice == "No open windows.")
        #expect(screen.selectedResult == nil)
        screen.perform(command: WindowSwitcherCommand.activate)
        #expect(listing.activated.isEmpty)
    }

    // MARK: Commands

    @Test func switchActivatesTheSelectedWindow() {
        let screen = open()
        screen.perform(command: WindowSwitcherCommand.activate)
        #expect(listing.activated == [news])
        #expect(alerts.count == 0)

        listing.activateResult = false
        screen.perform(command: WindowSwitcherCommand.activate)
        #expect(alerts.count == 1)
    }

    @Test func minimizeMarksTheRow() {
        let screen = open()
        listing.minimizeResult = false
        screen.perform(command: WindowSwitcherCommand.minimize)
        #expect(alerts.count == 1)
        #expect(screen.selectedResult?.subtitle == "Safari")

        listing.minimizeResult = true
        screen.perform(command: WindowSwitcherCommand.minimize)
        #expect(listing.minimized == [news, news])
        #expect(alerts.count == 1)
        #expect(screen.selectedResult?.subtitle == "Safari · Minimized")
        #expect(screen.selectedResult?.actions.map(\.id) == ["switch", "close"])
    }

    @Test func closedRemovesTheRowAndClampsSelection() {
        let screen = open()
        screen.select(3)
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(listing.closed == [mail])
        #expect(titles(screen) == ["Swift Docs", "News", "Shopping"])
        #expect(screen.selection == 2)
        #expect(screen.results.map(\.id) == ["window:42:0", "window:42:1", "window:7:2"])
        #expect(listing.activated.isEmpty)
        #expect(alerts.count == 0)
    }

    @Test func closingTheCurrentWindowResetsTheDefaultRow() {
        let screen = open()
        screen.select(0)
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(listing.closed == [docs])
        screen.query = ""
        #expect(screen.selection == 0)
    }

    @Test func stillOpenKeepsTheRowAndActivates() {
        listing.closeOutcome = .stillOpen
        let screen = open()
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(screen.results.count == 4)
        #expect(listing.activated == [news])
        #expect(alerts.count == 0)

        listing.activateResult = false
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(alerts.count == 1)
    }

    @Test func failedCloseAlerts() {
        listing.closeOutcome = .failed
        let screen = open()
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(screen.results.count == 4)
        #expect(listing.activated.isEmpty)
        #expect(alerts.count == 1)
    }

    // MARK: Permission

    @Test func withoutPermissionOffersAccessAndReadsNothing() {
        permission.isGranted = false
        let screen = open()
        #expect(titles(screen) == ["Allow Window Control"])
        #expect(screen.selectedResult?.id == "window:allow-access")
        #expect(screen.selectedResult?.kind == .command)
        #expect(screen.selectedResult?.actions.map(\.effect) == [.screenCommand("allow-access")])
        #expect(screen.notice == nil)
        #expect(permission.requests == 0)

        screen.perform(command: WindowSwitcherCommand.activate)
        screen.perform(command: WindowSwitcherCommand.close)
        #expect(permission.requests == 0)
        screen.perform(command: WindowSwitcherCommand.allowAccess)
        #expect(permission.requests == 1)
        #expect(listing.listCalls == 0)
        #expect(listing.focusedCalls.isEmpty)
        #expect(listing.activated.isEmpty)
        #expect(listing.closed.isEmpty)
    }
}
