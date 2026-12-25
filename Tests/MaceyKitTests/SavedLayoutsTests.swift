import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct SavedLayoutsTests {
    let left = CGRect(x: 0, y: 25, width: 700, height: 800)
    let right = CGRect(x: 720, y: 25, width: 700, height: 800)
    let date = Date(timeIntervalSinceReferenceDate: 1000)

    let fileURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("saved-layouts-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("layouts.json")
    let listing = FakeWindowListing()
    let access = FakeWindowAccess()
    let permission = FakePermission(granted: true)
    let alerts = LauncherModelTests.Counter()
    let store: SavedLayoutStore
    let arranger: WindowArranger

    init() {
        store = SavedLayoutStore(fileURL: fileURL)
        arranger = WindowArranger(listing: listing, access: access)
    }

    @discardableResult
    private func open(
        _ app: String, _ title: String, pid: Int32, frame: CGRect?, isMinimized: Bool = false
    ) -> WindowHandle {
        let handle = WindowHandle(pid: pid, token: AnyHashable("\(pid)-\(listing.windows.count)"))
        listing.windows.append(OpenWindow(
            handle: handle, title: title, appName: app, appURL: nil, isMinimized: isMinimized,
            bundleID: "test.\(app)"
        ))
        access.frames[handle] = frame
        return handle
    }

    private func saved(_ app: String, _ title: String = "", frame: CGRect? = nil) -> SavedWindow {
        SavedWindow(
            bundleID: "test.\(app)", appName: app, title: title, frame: frame ?? left,
            display: FakeWindowAccess.standardDisplays[0]
        )
    }

    private func screen(_ query: String = "") -> SavedLayoutsScreenModel {
        let alerts = self.alerts
        let date = self.date
        return SavedLayoutsScreenModel(
            query: query, store: store, arranger: arranger, permission: permission,
            alert: { alerts.count += 1 }, now: { date }
        )
    }

    private func performPrimary(_ screen: SavedLayoutsScreenModel) throws {
        switch try #require(screen.selectedResult?.actions.first).effect {
        case .screenCommand(let command), .dismissingCommand(let command):
            screen.perform(command: command)
        default:
            Issue.record("unexpected effect")
        }
    }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: fileURL)
    }

    private func expectOnlyFrameChanges() {
        #expect(listing.activated.isEmpty)
        #expect(listing.minimized.isEmpty)
        #expect(listing.closed.isEmpty)
        #expect(listing.focusedCalls.isEmpty)
    }

    // MARK: Store

    @Test func storePersistsEveryChange() throws {
        #expect(!store.loadFailed)
        let layout = try #require(store.add(name: "Work", windows: [saved("Mail")], at: date))
        #expect(SavedLayoutStore(fileURL: fileURL).library == store.library)
        #expect(store.replaceWindows(id: layout.id, windows: [saved("Notes")], at: date))
        #expect(SavedLayoutStore(fileURL: fileURL).library.layouts.first?.appNames == ["Notes"])
        #expect(store.remove(id: layout.id))
        #expect(!store.remove(id: layout.id))
        #expect(SavedLayoutStore(fileURL: fileURL).library.layouts.isEmpty)
        let folder = fileURL.deletingLastPathComponent().path
        let mode = try FileManager.default.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @Test(arguments: ["not json", "{\"version\":2,\"layouts\":[]}"])
    func unusableFilesAreKept(text: String) throws {
        try write(text)
        let store = SavedLayoutStore(fileURL: fileURL)
        #expect(store.loadFailed)
        #expect(store.library.layouts.isEmpty)
        #expect(store.add(name: "Work", windows: [saved("Mail")], at: date) == nil)
        #expect(!store.replaceWindows(id: UUID(), windows: [saved("Mail")], at: date))
        #expect(!store.remove(id: UUID()))
        #expect(try Data(contentsOf: fileURL) == Data(text.utf8))
    }

    @Test func failedWritesLeaveTheLibrary() throws {
        // A file where the folder should be.
        try Data().write(to: fileURL.deletingLastPathComponent())
        let store = SavedLayoutStore(fileURL: fileURL.deletingLastPathComponent().appendingPathComponent("a/b.json"))
        #expect(store.add(name: "Work", windows: [saved("Mail")], at: date) == nil)
        #expect(store.library.layouts.isEmpty)
    }

    // MARK: Arranger

    @Test func captureSkipsMinimizedAndUnresponsiveWindows() {
        open("Mail", "Inbox", pid: 1, frame: left)
        open("Mail", "Hidden", pid: 1, frame: right, isMinimized: true)
        open("Stuck", "First", pid: 2, frame: nil)
        open("Stuck", "Second", pid: 2, frame: right)
        open("Notes", "Shopping", pid: 3, frame: CGRect(x: 1500, y: 10, width: 400, height: 300))
        let windows = arranger.capture()
        #expect(windows.map(\.title) == ["Inbox", "Shopping"])
        #expect(windows.map(\.bundleID) == ["test.Mail", "test.Notes"])
        #expect(windows.map(\.display.name) == ["Built-in Display", "Studio Display"])
        #expect(windows[0].frame == left)
        #expect(listing.listCalls == 1)
        access.screens = []
        #expect(arranger.capture().isEmpty)
        #expect(access.setCalls.isEmpty)
        expectOnlyFrameChanges()
    }

    @Test func restoreOnlySetsFrames() throws {
        let mail = open("Mail", "Inbox", pid: 1, frame: right)
        open("Other", "Window", pid: 5, frame: right)
        let layout = try #require(store.add(
            name: "Work", windows: [saved("Mail", "Inbox"), saved("Notes"), saved("Notes")], at: date
        ))
        let outcome = arranger.restore(layout)
        #expect(outcome.moved == 1)
        #expect(outcome.failed == 0)
        #expect(outcome.missing.map(\.appName) == ["Notes", "Notes"])
        #expect(!outcome.isComplete)
        #expect(access.setCalls.map(\.window) == [mail])
        #expect(access.frames[mail] == left)
        expectOnlyFrameChanges()
    }

    @Test func restoringWindowsInPlaceKeepsEachFrame() throws {
        let first = open("Safari", "News", pid: 1, frame: left)
        let second = open("Safari", "Docs", pid: 1, frame: right)
        let layout = try #require(store.add(name: "Work", windows: arranger.capture(), at: date))
        listing.windows = listing.windows.reversed().map { window in
            OpenWindow(
                handle: window.handle, title: "New \(window.title)", appName: window.appName, appURL: nil,
                isMinimized: false, bundleID: window.bundleID
            )
        }
        #expect(arranger.restore(layout).isComplete)
        #expect(access.setCalls.count == 2)
        #expect(access.setCalls.first { $0.window == first }?.frame == left)
        #expect(access.setCalls.first { $0.window == second }?.frame == right)
        expectOnlyFrameChanges()
    }

    @Test func refusedMovesCountUnlessTheFrameMatches() throws {
        access.setFrameResult = false
        open("Mail", "Inbox", pid: 1, frame: left)
        open("Notes", "List", pid: 2, frame: right)
        open("Stuck", "A", pid: 3, frame: nil)
        open("Stuck", "B", pid: 3, frame: nil)
        let layout = try #require(store.add(
            name: "Work",
            windows: [saved("Mail", "Inbox"), saved("Notes", "List"), saved("Stuck", "A"), saved("Stuck", "B")],
            at: date
        ))
        let outcome = arranger.restore(layout)
        #expect(outcome.moved == 1)
        #expect(outcome.failed == 3)
        #expect(outcome.missing.isEmpty)
        // The second window of the app that stopped answering is not messaged.
        #expect(access.setCalls.map(\.window.pid) == [1, 2, 3])
    }

    // MARK: Screen

    @Test func withoutPermissionNothingIsReadOrMoved() throws {
        open("Mail", "Inbox", pid: 1, frame: right)
        store.add(name: "Work", windows: [saved("Mail", "Inbox")], at: date)
        permission.isGranted = false
        let screen = self.screen()
        #expect(screen.status == "Saved layouts need Accessibility. Allow Cut and Run in System Settings > Privacy & Security.")
        let actions = try #require(screen.selectedResult).actions
        #expect(actions.map(\.id) == ["restore", "replace", "delete", "allow-access"])
        #expect(actions.allSatisfy { $0.effect == .screenCommand($0.id) })
        #expect(permission.requests == 0)
        screen.perform(command: SavedLayoutCommand.restore)
        #expect(permission.requests == 1)
        screen.query = "New"
        #expect(screen.selectedResult?.id == "layout:save")
        screen.perform(command: SavedLayoutCommand.save)
        #expect(permission.requests == 2)
        #expect(store.library.layouts.map(\.name) == ["Work"])
        #expect(listing.listCalls == 0)
        #expect(access.setCalls.isEmpty)
        #expect(alerts.count == 0)
    }

    @Test func rowsDescribeTheirLayout() throws {
        open("Mail", "Inbox", pid: 1, frame: left)
        let work = try #require(store.add(name: "Work", windows: [saved("Mail"), saved("Notes")], at: date))
        store.add(name: "Mail", windows: [saved("Mail")], at: date)
        let rows = screen().results
        #expect(rows.map(\.title) == ["Mail", "Work"])
        #expect(rows[0].subtitle == "Mail · 1 window")
        #expect(rows[0].actions == [
            ResultAction(id: "restore", title: "Restore Layout", effect: .dismissingCommand("restore")),
            ResultAction(id: "replace", title: "Replace with Current Windows", effect: .screenCommand("replace")),
            ResultAction(id: "delete", title: "Delete Layout", effect: .screenCommand("delete")),
        ])
        #expect(rows[1].id == "layout:\(work.id.uuidString)")
        #expect(rows[1].subtitle == "Mail, Notes · 2 windows · 1 not open")
        #expect(rows[1].actions.first?.effect == .screenCommand("restore"))
        #expect(listing.listCalls == 1)
    }

    @Test func saveRowNeedsANewValidName() {
        store.add(name: "Work", windows: [saved("Mail")], at: date)
        let screen = self.screen()
        #expect(screen.results.map(\.title) == ["Work"])
        screen.query = "work"
        #expect(screen.results.map(\.title) == ["Work"])
        screen.query = " Home "
        #expect(screen.results.map(\.title) == ["Save Current Windows as \"Home\""])
        screen.query = String(repeating: "x", count: 65)
        #expect(screen.results.isEmpty)
        #expect(screen.notice == "No matching layouts.")
    }

    @Test func returnOnANewNameSaves() throws {
        open("Mail", "Inbox", pid: 1, frame: left)
        store.add(name: "Conference desk", windows: [saved("Mail")], at: date)
        let screen = self.screen("Code")
        #expect(screen.results.map(\.title) == ["Save Current Windows as \"Code\"", "Conference desk"])
        #expect(screen.selection == 0)
        try performPrimary(screen)
        #expect(store.library.layout(named: "Code")?.windows.map(\.title) == ["Inbox"])
        #expect(store.library.layout(named: "Code")?.savedAt == date)
        #expect(screen.status == "Saved \"Code\" with 1 window.")
        #expect(screen.query == "Code")
        #expect(access.setCalls.isEmpty)
        #expect(alerts.count == 0)
    }

    @Test func startOfAnExistingNameListsTheSaveRowLast() {
        store.add(name: "Work desk", windows: [saved("Mail")], at: date)
        #expect(screen("Wor").results.map(\.title) == ["Work desk", "Save Current Windows as \"Wor\""])
        #expect(screen("wor").results.last?.id == "layout:save")
    }

    @Test func savingSelectsTheNewLayout() {
        open("Mail", "Inbox", pid: 1, frame: left)
        store.add(name: "Work desk", windows: [saved("Mail")], at: date)
        store.add(name: "Work travel", windows: [saved("Mail")], at: date)
        let screen = self.screen("Work")
        screen.moveSelection(by: 10)
        #expect(screen.selectedResult?.id == "layout:save")
        screen.perform(command: SavedLayoutCommand.save)
        #expect(screen.selectedResult?.title == "Work")
        #expect(store.library.layouts.count == 3)
    }

    @Test func savingWithoutWindowsAlerts() {
        let screen = self.screen("Work")
        screen.perform(command: SavedLayoutCommand.save)
        #expect(screen.status == "No open windows to save.")
        #expect(alerts.count == 1)
        #expect(store.library.layouts.isEmpty)
        screen.query = "Work 2"
        #expect(screen.status == nil)
    }

    @Test func replaceRecordsTheCurrentWindows() {
        open("Notes", "List", pid: 1, frame: left)
        open("Notes", "Other", pid: 1, frame: right)
        store.add(name: "Work", windows: [saved("Mail")], at: .distantPast)
        let screen = self.screen()
        screen.perform(command: SavedLayoutCommand.replace)
        #expect(store.library.layouts.first?.windows.map(\.title) == ["List", "Other"])
        #expect(store.library.layouts.first?.savedAt == date)
        #expect(screen.status == "Updated \"Work\" with 2 windows.")
        #expect(access.setCalls.isEmpty)
    }

    @Test func restoreReportsWhatIsMissing() {
        open("Mail", "Inbox", pid: 1, frame: right)
        store.add(name: "Work", windows: [saved("Mail"), saved("Notes"), saved("Notes")], at: date)
        let screen = self.screen()
        screen.perform(command: SavedLayoutCommand.restore)
        #expect(screen.status == "Restored 1 of 3 windows. Not open: Notes.")
        #expect(alerts.count == 1)

        access.setFrameResult = false
        access.frames[listing.windows[0].handle] = right
        screen.perform(command: SavedLayoutCommand.restore)
        #expect(screen.status == "Restored 0 of 3 windows. Not open: Notes. 1 could not be moved.")
        #expect(alerts.count == 2)
        expectOnlyFrameChanges()
    }

    @Test func completeRestoreIsQuiet() {
        open("Mail", "Inbox", pid: 1, frame: right)
        store.add(name: "Work", windows: [saved("Mail")], at: date)
        screen().perform(command: SavedLayoutCommand.restore)
        #expect(access.setCalls.map(\.frame) == [left])
        #expect(alerts.count == 0)
    }

    @Test func deleteRemovesOnlyTheSelectedLayout() {
        for name in ["A", "B", "C"] {
            store.add(name: name, windows: [saved("Mail")], at: date)
        }
        let screen = self.screen()
        screen.select(1)
        screen.perform(command: SavedLayoutCommand.delete)
        #expect(store.library.layouts.map(\.name) == ["A", "C"])
        #expect(screen.status == "Deleted \"B\".")
        #expect(screen.selectedResult?.title == "C")
        screen.perform(command: SavedLayoutCommand.delete)
        #expect(screen.selection == 0)
        screen.perform(command: SavedLayoutCommand.delete)
        #expect(screen.notice == "No saved layouts. Type a name and press Return to save the current windows.")
        #expect(screen.selectedResult == nil)
        #expect(access.setCalls.isEmpty)
    }

    @Test func unreadableFileShowsANotice() throws {
        try write("not json")
        let screen = SavedLayoutsScreenModel(
            query: "Work", store: SavedLayoutStore(fileURL: fileURL), arranger: arranger, permission: permission
        )
        #expect(screen.results.isEmpty)
        #expect(screen.notice == "Could not read the saved layouts file. Saved layouts are unavailable.")
    }
}
