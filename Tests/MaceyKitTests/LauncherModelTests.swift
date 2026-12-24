import AppKit
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

final class StubFiles: FileSearching {
    let entries: [FileEntry]

    init(entries: [FileEntry] = []) {
        self.entries = entries
    }

    func search(name: String, limit: Int) async -> [FileEntry] {
        Array(entries.prefix(limit))
    }
}

@MainActor
final class StubPerformer: ActionPerforming {
    private(set) var effects: [ActionEffect] = []

    func perform(_ effect: ActionEffect) {
        effects.append(effect)
    }
}

/// Temp-dir app roots and usage file for one test.
struct Fixture {
    let base: URL
    let appsRoot: URL
    let usageURL: URL

    init(apps: [String]) throws {
        base = FileManager.default.temporaryDirectory
            .appendingPathComponent("MaceyKitTests-\(UUID().uuidString)", isDirectory: true)
        appsRoot = base.appendingPathComponent("Applications", isDirectory: true)
        usageURL = base.appendingPathComponent("Support/usage.json")
        for app in apps {
            try FileManager.default.createDirectory(
                at: appsRoot.appendingPathComponent("\(app).app", isDirectory: true),
                withIntermediateDirectories: true
            )
        }
    }

    func appURL(_ name: String) -> URL {
        appsRoot.appendingPathComponent("\(name).app")
    }
}

@MainActor
struct LauncherModelTests {
    let fixture: Fixture
    let performer = StubPerformer()
    let usage: UsageStore
    let root: RootScreenModel
    let model: LauncherModel
    var dismissals: Int { dismissCounter.count }
    let dismissCounter = Counter()

    final class Counter {
        var count = 0
    }

    init() throws {
        fixture = try Fixture(apps: ["Alpha", "Beta"])
        usage = UsageStore(fileURL: fixture.usageURL)
        let files = StubFiles()
        root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.phase1,
            files: files,
            usage: usage
        )
        model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            screen == .fileSearch ? FileSearchScreenModel(query: query, files: files) : nil
        }
        let counter = dismissCounter
        model.onDismiss = { counter.count += 1 }
    }

    private func selectAlpha() async {
        await root.refreshApps()
        model.query = "Alpha"
        await root.fileLookup?.value
    }

    @Test func secondaryActionByKeyboardLeavesScreenSelection() async throws {
        await selectAlpha()
        let result = try #require(model.top.selectedResult)
        #expect(result.id == "app:\(fixture.appURL("Alpha").path)")
        #expect(result.actions.count == 3)

        model.actionsVisible = true
        #expect(model.actionsVisible)
        model.moveSelection(by: 1)
        #expect(model.actionSelection == 1)
        #expect(root.selection == 0)

        model.performPrimary()

        #expect(performer.effects == [.revealInFinder(fixture.appURL("Alpha"))])
        #expect(root.selection == 0)
        #expect(!model.actionsVisible)
        #expect(dismissals == 1)
    }

    @Test func actionSelectionResetsAndClamps() async {
        await selectAlpha()
        model.actionsVisible = true
        model.moveSelection(by: 10)
        #expect(model.actionSelection == 2)
        model.moveSelection(by: -10)
        #expect(model.actionSelection == 0)
        model.moveSelection(by: 1)
        #expect(model.actionSelection == 1)

        model.actionsVisible = false
        #expect(model.actionSelection == 0)
        model.actionsVisible = true
        #expect(model.actionSelection == 0)
    }

    @Test func actionsCannotShowWithoutSelection() async {
        model.query = "zzqx"
        model.performPrimary()
        // Search Files fallback pushed the file screen with no results yet.
        #expect(model.stack.count == 2)
        #expect(model.top.selectedResult == nil)
        model.actionsVisible = true
        #expect(!model.actionsVisible)
    }

    @Test func queryChangeHidesActions() async {
        await selectAlpha()
        model.actionsVisible = true
        model.query = "Alph"
        #expect(!model.actionsVisible)
    }

    @Test func hiddenOverlayMovesScreenSelection() async {
        await root.refreshApps()
        root.select(0)
        model.moveSelection(by: 1)
        #expect(root.selection == 1)
        #expect(model.actionSelection == 0)
    }

    @Test func primaryPerformsFirstActionAndRecordsUsage() async throws {
        await selectAlpha()
        model.performPrimary()
        let id = "app:\(fixture.appURL("Alpha").path)"
        #expect(performer.effects == [.open(fixture.appURL("Alpha"))])
        #expect(usage.history.records[id]?.count == 1)
        #expect(dismissals == 1)

        let reloaded = UsageStore(fileURL: fixture.usageURL)
        #expect(reloaded.history.records[id]?.count == 1)
    }

    @Test func calculatorCopiesWithoutRecordingUsage() {
        model.query = "6*7"
        #expect(model.top.selectedResult?.id == "calculator")
        model.performPrimary()
        #expect(performer.effects == [.copyText("42")])
        #expect(usage.history.records.isEmpty)
        #expect(dismissals == 1)
    }

    @Test func pushScreenFromFallbackCarriesQuery() {
        model.query = "zzqx"
        model.performPrimary()
        #expect(model.stack.count == 2)
        #expect(model.top is FileSearchScreenModel)
        #expect(model.top.query == "zzqx")
        #expect(model.top.title == "Search Files")
        #expect(performer.effects.isEmpty)
        #expect(dismissals == 0)
    }

    @Test func escapeOrder() async {
        await selectAlpha()
        model.actionsVisible = true

        model.escape()
        #expect(!model.actionsVisible)
        #expect(root.query == "Alpha")

        model.query = "zzqx"
        model.performPrimary()
        #expect(model.stack.count == 2)

        model.escape()
        #expect(model.stack.count == 1)
        #expect(root.query == "zzqx")

        model.escape()
        #expect(root.query == "")
        #expect(dismissals == 0)

        model.escape()
        #expect(dismissals == 1)
    }

    @Test func prepareForShowResets() {
        model.query = "zzqx"
        model.performPrimary()
        #expect(model.stack.count == 2)

        model.prepareForShow()

        #expect(model.stack.count == 1)
        #expect(model.top === root)
        #expect(root.query == "")
        #expect(!model.actionsVisible)
    }

    @Test func prepareForShowOpensAScreen() {
        model.query = "zzqx"
        #expect(model.topScreenID == nil)

        model.prepareForShow(opening: .fileSearch)

        #expect(model.stack.count == 2)
        #expect(model.top is FileSearchScreenModel)
        #expect(model.topScreenID == .fileSearch)
        #expect(model.top.query == "")
        #expect(root.query == "")

        model.pop()
        #expect(model.stack.count == 1)
        #expect(model.topScreenID == nil)
    }

    @Test func prepareForShowClearsTheTopScreenID() {
        model.prepareForShow(opening: .fileSearch)
        model.prepareForShow(opening: .fileSearch)
        #expect(model.stack.count == 2)

        model.prepareForShow()
        #expect(model.stack.count == 1)
        #expect(model.topScreenID == nil)
    }

    // MARK: Hotkeys

    @Test func configureHotKeyDismissesWithoutRecordingUsage() throws {
        let result = SearchResult.command(CommandCatalog.askAI)
        model.perform(try #require(result.actions.last), on: result)
        #expect(performer.effects == [.configureHotKey("macey.ask-ai")])
        #expect(dismissals == 1)
        #expect(usage.history.records.isEmpty)
    }

    @Test func performerPassesTheCommandToConfigure() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var configured: [String] = []
        let performer = SystemActionPerformer(pasteboard: pasteboard, configureHotKey: { configured.append($0) })
        performer.perform(.configureHotKey("macey.ask-ai"))
        #expect(configured == ["macey.ask-ai"])
    }
}
