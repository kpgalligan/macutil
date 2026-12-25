import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct ClipboardScreenModelTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)

    let fixture: Fixture
    let clip = ClipFixture()
    let store: ClipboardStore
    let clipboard = FakeClipboard()
    let frontApps: FakeFrontApps
    let permission = FakePermission(granted: true)
    let paster = FakePaster()
    let performer = StubPerformer()
    let usage: UsageStore
    let model: LauncherModel
    let dismissCounter = LauncherModelTests.Counter()

    init() throws {
        fixture = try Fixture(apps: [])
        store = ClipboardStore(directory: clip.directory, defaults: clip.defaults)
        frontApps = FakeFrontApps(safari)
        usage = UsageStore(fileURL: fixture.usageURL)
        let root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.all,
            files: StubFiles(),
            usage: usage
        )
        let store = self.store
        let clipboard = self.clipboard
        let frontApps = self.frontApps
        let permission = self.permission
        let paster = self.paster
        let defaults = clip.defaults
        let now = self.now
        model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            guard screen == .clipboardHistory else { return nil }
            return ClipboardScreenModel(
                query: query,
                store: store,
                clipboard: clipboard,
                frontApps: frontApps,
                permission: permission,
                paster: paster,
                defaults: defaults,
                calendar: Self.calendar,
                now: { now }
            )
        }
        let counter = dismissCounter
        model.onDismiss = { counter.count += 1 }
    }

    private var dismissals: Int { dismissCounter.count }

    private func open() throws -> ClipboardScreenModel {
        model.push(.clipboardHistory, query: "")
        return try #require(model.top as? ClipboardScreenModel)
    }

    /// Turns history on and records `texts` oldest first, one minute apart.
    private func record(_ texts: [String]) {
        store.isEnabled = true
        for (index, text) in texts.enumerated() {
            store.record(.text(text), source: safari, at: now - Double(60 * (texts.count - index)))
        }
    }

    private func actionIDs(_ screen: ClipboardScreenModel) -> [String] {
        screen.selectedResult?.actions.map(\.id) ?? []
    }

    // MARK: Off and empty

    @Test func offStateTurnsOn() throws {
        let screen = try open()
        #expect(!screen.isEnabled)
        #expect(actionIDs(screen) == [ClipboardCommand.turnOn])

        model.performPrimary()

        #expect(store.isEnabled)
        #expect(dismissals == 0)
    }

    @Test func emptyHistoryActionsAreReachable() throws {
        store.isEnabled = true
        let screen = try open()
        let result = try #require(screen.selectedResult)
        #expect(result.id == "macey.clipboard-history")
        #expect(result.actions.map(\.id) == ["filter:all", "clear", "turn-off"])

        model.performPrimary()
        #expect(store.isEnabled)
        #expect(dismissals == 0)
        #expect(model.stack.count == 2)

        model.actionsVisible = true
        #expect(model.actionsVisible)
        model.moveSelection(by: 2)
        model.performPrimary()
        #expect(!store.isEnabled)
        #expect(dismissals == 0)
    }

    @Test func noMatchPrimaryShowsAllTypes() throws {
        record(["hello"])
        let screen = try open()
        screen.setFilter(.links)
        model.query = "zzqx"
        #expect(screen.selectedItem == nil)

        model.performPrimary()

        #expect(screen.filter == .all)
    }

    // MARK: Paste and copy

    @Test func grantedPastePastesIntoTarget() throws {
        record(["hello"])
        let screen = try open()
        let result = try #require(screen.selectedResult)
        #expect(result.actions.first?.title == "Paste to Safari")
        #expect(result.actions.map(\.id) == ["paste", "copy", "pin", "delete", "clear", "turn-off"])

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(paster.pasted == [safari])
        #expect(dismissals == 1)
        #expect(performer.effects.isEmpty)
        #expect(usage.history.records.isEmpty)
        #expect(store.history.items.map(\.text) == ["hello"])
    }

    @Test func missingImageFilePastesNothing() throws {
        permission.isGranted = false
        store.isEnabled = true
        let png = ClipFixture.png()
        store.record(.image(png: png, width: 3, height: 2), source: safari, at: now)
        let item = try #require(store.history.items.first)
        try FileManager.default.removeItem(at: try #require(store.imageURL(for: item)))
        let screen = try open()
        #expect(screen.selectedResult?.actions.first?.id == "paste")

        model.performPrimary()

        #expect(clipboard.writes.isEmpty)
        #expect(paster.pasted.isEmpty)
        #expect(permission.requests == 0)
        #expect(!clip.defaults.bool(forKey: ClipboardScreenModel.pasteAskedDefaultsKey))
        #expect(dismissals == 1)
    }

    @Test func firstPasteWithoutPermissionAsks() throws {
        permission.isGranted = false
        record(["hello"])
        let screen = try open()
        #expect(screen.selectedResult?.actions.first?.title == "Paste to Safari")
        #expect(actionIDs(screen).last == "allow-paste")

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(permission.requests == 1)
        #expect(paster.pasted.isEmpty)
        #expect(dismissals == 1)

        let next = try open()
        let result = try #require(next.selectedResult)
        #expect(result.actions.first?.title == "Copy to Clipboard")
        #expect(result.actions.first?.id == "copy")
        #expect(result.actions.last?.id == "allow-paste")
    }

    @Test func noTargetCopies() throws {
        frontApps.current = nil
        permission.isGranted = false
        record(["hello"])
        let screen = try open()
        #expect(screen.target == nil)
        #expect(actionIDs(screen) == ["copy", "pin", "delete", "clear", "turn-off"])

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(paster.pasted.isEmpty)
        #expect(permission.requests == 0)
        #expect(dismissals == 1)
    }

    // MARK: Pin, delete, clear

    @Test func pinUnpinDeleteAndClear() throws {
        record(["a", "b", "c"])
        let screen = try open()
        #expect(screen.selectedItem?.text == "c")

        screen.perform(command: ClipboardCommand.pin)
        #expect(screen.sections.map(\.title) == ["Pinned", "Today"])
        #expect(screen.selectedItem?.text == "c")
        #expect(actionIDs(screen).contains("unpin"))

        screen.perform(command: ClipboardCommand.unpin)
        #expect(screen.sections.map(\.title) == ["Today"])
        #expect(actionIDs(screen).contains("pin"))

        screen.moveSelection(by: 1)
        #expect(screen.selectedItem?.text == "b")
        screen.perform(command: ClipboardCommand.delete)
        #expect(store.history.items.map(\.text) == ["c", "a"])
        #expect(screen.selectedItem?.text == "a")

        screen.perform(command: ClipboardCommand.delete)
        #expect(screen.selectedItem?.text == "c")

        screen.perform(command: ClipboardCommand.pin)
        record(["d"])
        screen.perform(command: ClipboardCommand.clear)
        #expect(store.history.items.map(\.text) == ["c"])
        #expect(store.history.items.first?.pinned == true)
    }

    // MARK: Filters, query and selection

    @Test func tabCyclesFilters() throws {
        store.isEnabled = true
        let screen = try open()
        var seen: [ClipFilter] = []
        for _ in 0..<6 {
            let previous = screen.filter
            model.actionsVisible = true
            model.handleTab()
            #expect(model.actionsVisible && screen.filter == previous)
            model.escape()
            model.handleTab()
            #expect(!model.actionsVisible)
            seen.append(screen.filter)
        }
        #expect(seen == [.text, .links, .images, .colors, .files, .all])
    }

    @Test func queryNarrowsAndReselectsFirst() throws {
        record(["apple pie", "banana", "apple tart"])
        let screen = try open()
        screen.moveSelection(by: 1)
        #expect(screen.selectedItem?.text == "banana")

        model.query = "apple"

        #expect(screen.sections.flatMap(\.items).map(\.text) == ["apple tart", "apple pie"])
        #expect(screen.selectedItem?.text == "apple tart")
    }

    @Test func newCopyKeepsSelection() throws {
        record(["a", "b"])
        let screen = try open()
        screen.moveSelection(by: 1)
        let selected = try #require(screen.selectedItem?.id)

        store.record(.text("c"), source: safari, at: now)

        #expect(store.history.items.first?.text == "c")
        #expect(screen.selectedItem?.id == selected)
        #expect(screen.selectedResult?.id == "clip:\(selected.uuidString)")
    }
}
