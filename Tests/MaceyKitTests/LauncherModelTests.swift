import AppKit
import Foundation
import MaceyCore
@testable import MaceyKit
import Observation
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

// Avoid saturating the cooperative pool with simultaneous Launch Services calls during fixture scans.
@Suite(.serialized)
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

    @Test func contextualChoicesPersistAndResetSelection() async throws {
        let fixture = try Fixture(apps: ["Terminal", "TextEdit"])
        let usage = UsageStore(fileURL: fixture.usageURL)
        let root = RootScreenModel(indexer: .init(roots: [fixture.appsRoot]), catalog: [], files: StubFiles(), usage: usage)
        usage.onReset = { [weak root] in root?.rankingDidReset() }
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in nil }
        await root.refreshApps()
        for explicit in [false, true] {
            for query in ["te", "  TÉ "] {
                launcher.query = query
                #expect(root.flatResults.map(\.title) == ["Terminal", "TextEdit"])
                root.select(1)
                launcher.performPrimary()
            }
            let reloaded = UsageStore(fileURL: fixture.usageURL)
            #expect(reloaded.preferredID(for: "TE") == "app:\(fixture.appURL("TextEdit").path)")
            #expect(reloaded.preferredID(for: "t") == nil)
            #expect(reloaded.history.queryChoices.keys.allSatisfy { Data(base64Encoded: $0)?.count == 32 })
            let bytes = try String(contentsOf: fixture.usageURL, encoding: .utf8)
            #expect(!bytes.contains("\"te\"") && !bytes.contains("TÉ"))
            launcher.query = "t"
            #expect(root.selectedResult?.title == "Terminal")
            launcher.query = "te"
            #expect(root.selectedResult?.title == "TextEdit")
            if explicit { root.select(0) }
            try usage.reset()
            #expect(root.flatResults.map(\.title) == ["Terminal", "TextEdit"])
            #expect(root.selection == (explicit ? 1 : 0))
            launcher.performPrimary()
            #expect(performer.effects.last == .open(fixture.appURL(explicit ? "TextEdit" : "Terminal")))
            try usage.reset()
            launcher.query = ""
        }
    }

    @Test func onlySuccessfulPrimaryRootActionsLearn() async throws {
        let store = LauncherPreferencesStore(fileURL: fixture.base.appendingPathComponent("launcher.json"))
        try store.saveAlias("al", for: "app:\(fixture.appURL("Alpha").path)")
        let root = RootScreenModel(indexer: .init(roots: [fixture.appsRoot]), catalog: CommandCatalog.all,
                                   files: StubFiles(), usage: usage, preferences: store)
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in nil }
        await root.refreshApps()
        launcher.query = "al"
        launcher.performPrimary()
        #expect(usage.history.queryChoices.isEmpty && usage.history.records.count == 1)
        launcher.query = "Ask"
        launcher.performPrimary()
        #expect(usage.history.records.count == 1)
        launcher.query = "zzqx"
        launcher.performPrimary()
        #expect(usage.history.records.count == 1)
        launcher.query = "Alpha"
        let row = try #require(root.selectedResult)
        launcher.perform(row.actions[2], on: row)
        #expect(usage.history.queryChoices.isEmpty && usage.history.records[row.id]?.count == 1)
        for query in ["a", "ab1", "a b", "abcdefghijklm", "/tmp", "token@example.com"] {
            usage.record(id: row.id, query: query)
        }
        #expect(usage.history.queryChoices.isEmpty)
    }

    @Test func secondaryActionByKeyboardLeavesScreenSelection() async throws {
        await selectAlpha()
        let result = try #require(model.top.selectedResult)
        #expect(result.id == "app:\(fixture.appURL("Alpha").path)")
        #expect(result.actions.count == 4)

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
        #expect(model.actionSelection == 3)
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

    @Test(arguments: [("2^40 - 1", "1099511627775"), ("15% of 240", "36"), ("8 km in miles", "4.97097 mi")])
    func copiesDisplayedAnswer(expression: String, answer: String) {
        model.query = "  " + expression + " "
        #expect(model.top.selectedResult?.title == answer)
        #expect(model.top.selectedResult?.subtitle == expression)
        #expect(root.fileLookup == nil)
        model.performPrimary()
        #expect(performer.effects == [.copyText(answer)])
        #expect(usage.history.records.isEmpty)
        #expect(dismissals == 1)
    }

    @Test func systemCommandConfigurationAndExecution() throws {
        let root = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all,
                                   files: StubFiles(), usage: usage)
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in nil }
        launcher.onDismiss = model.onDismiss
        launcher.query = "Lock Screen"
        let row = try #require(root.selectedResult)
        #expect(performer.effects.isEmpty)
        launcher.perform(try #require(row.actions.last), on: row)
        #expect(performer.effects == [.configureHotKey("macey.system.lock-screen")])
        #expect(usage.history.records.isEmpty)
        #expect(dismissals == 1)
        launcher.performPrimary()
        #expect(performer.effects == [.configureHotKey(row.id), .system(.lockScreen)])
        #expect(usage.history.records[row.id]?.count == 1)
        #expect(dismissals == 2)
    }

    @Test func successfulCommandPushLearnsOnlyThePrimaryRootQuery() {
        model.query = "Files"
        for _ in 0..<2 {
            model.performPrimary()
            #expect(model.topScreenID == .fileSearch)
            model.pop()
        }
        #expect(usage.preferredID(for: "Files") == "macey.file-search")
        let learned = usage.history

        model.query = "zzqx"
        model.performPrimary()
        #expect(model.topScreenID == .fileSearch && model.top.query == "zzqx")
        #expect(usage.history == learned)
        model.pop()

        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            guard screen == .askAI else { return nil }
            let fake = ChangingScreen()
            fake.query = query
            return fake
        }
        launcher.query = "Files"
        launcher.handleTab()
        #expect(launcher.topScreenID == .askAI && launcher.top.query == "Files")
        #expect(usage.history == learned)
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
        let root = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all,
                                   files: StubFiles(), usage: usage)
        let model = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in nil }
        model.onDismiss = self.model.onDismiss
        model.query = "ai"
        let result = try #require(root.selectedResult)
        #expect(result.id == CommandCatalog.askAI.id)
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

extension LauncherModelTests {
    @Test func tabStaysInActionFilterOnRootAndPushedScreen() {
        let store = SnippetStore(fileURL: fixture.base.appendingPathComponent("snippets.json"))
        let editor = SnippetEditorModel(snippetID: nil, store: store) { _ in }
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { screen, _ in
            screen == .snippetEditor ? editor : nil
        }
        let url = "https://example.com/private"
        launcher.query = url
        launcher.actionsVisible = true
        launcher.inputText = "copy"
        launcher.handleTab()
        #expect(launcher.top === root && launcher.actionsVisible)
        #expect(launcher.query == url && launcher.inputText == "copy")

        launcher.push(.snippetEditor, query: "")
        launcher.query = "Draft"
        launcher.actionsVisible = true
        launcher.inputText = "save"
        launcher.handleTab()
        #expect(launcher.top === editor && launcher.actionsVisible)
        #expect(editor.focus == .name && editor.query == "Draft" && launcher.inputText == "save")
    }

    @Test func staleWebFallbackCannotOpenPreviousQuery() throws {
        model.query = "zzqx"
        root.select(1)
        let old = try #require(root.selectedResult)
        model.query = "zzqy"
        root.select(1)
        #expect(root.selectedResult?.id == old.id)
        model.perform(old.actions[0], on: old)
        #expect(performer.effects.isEmpty && dismissals == 0)
        #expect(usage.history.records.isEmpty)
    }

    @MainActor @Observable
    final class ChangingScreen: ScreenModel {
        let title = "Test"
        let placeholder = ""
        var query = "Original"
        var selectedResult: SearchResult? = .command(CommandCatalog.askAI)
        func moveSelection(by delta: Int) {}
    }

    @Test func changedActionsAndMissingSelectionCloseFilter() async {
        let screen = ChangingScreen()
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in screen }
        launcher.push(.askAI, query: screen.query)
        for next in [SearchResult.fallback(CommandCatalog.askAI, query: "new"), nil] {
            screen.selectedResult = .command(CommandCatalog.askAI)
            launcher.actionsVisible = true
            launcher.inputText = "e"
            launcher.moveSelection(by: 1)
            #expect(launcher.actionSelection == 1)
            screen.selectedResult = next
            #expect(!launcher.actionsVisible && launcher.inputText == screen.query)
            launcher.performPrimary()
            #expect(performer.effects.isEmpty)
            await drainMainQueue()
            #expect(launcher.actionQuery.isEmpty && launcher.actionSelection == 0)
            #expect(launcher.filteredActions.isEmpty && launcher.top === screen)
        }
    }

    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    @Test func pendingEditorFocusYieldsToActionFilter() async {
        let field = NSTextField()
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView?.addSubview(field)
        model.query = "https://example.com"
        model.focusAuxiliaryEditor(field)
        model.actionsVisible = true
        await drainMainQueue()
        #expect(field.currentEditor() == nil)
        model.escape()
        model.focusAuxiliaryEditor(field)
        await drainMainQueue()
        #expect(field.currentEditor() != nil)
    }

    @Test func filterActionsAndRestoreInput() async {
        await selectAlpha()
        model.actionsVisible = true
        model.inputText = "nothing"
        model.performPrimary()
        #expect(model.actionsVisible && model.filteredActions.isEmpty)
        #expect(performer.effects.isEmpty)
        model.escape()
        #expect(model.inputText == "Alpha" && model.actionQuery.isEmpty)
        model.actionsVisible = true
        model.inputText = "ReVeAl"
        #expect(model.filteredActions.map(\.title) == ["Reveal in Finder"])
        #expect(model.query == "Alpha")
        model.performPrimary()
        #expect(performer.effects == [.revealInFinder(fixture.appURL("Alpha"))])
        #expect(model.actionQuery.isEmpty)
    }

    @Test func staleMenuCannotActOnAnotherRow() async throws {
        await root.refreshApps()
        model.actionsVisible = true
        let initial = try #require(root.selectedResult)
        root.select(1)
        model.perform(initial.actions[0], on: initial)
        model.performPrimary()
        #expect(performer.effects.isEmpty)
    }

    @Test func quitRequiresLiveAppAtOpenAndDispatch() async {
        await selectAlpha()
        let running = Counter()
        let launcher = LauncherModel(root: root, performer: performer, usage: usage,
                                     canQuit: { _ in running.count == 1 }) { _, _ in nil }
        launcher.actionsVisible = true
        #expect(!launcher.filteredActions.contains { $0.id == "quit" })
        running.count = 1
        launcher.actionsVisible = true
        launcher.inputText = "quit"
        #expect(launcher.filteredActions.count == 1)
        running.count = 0
        launcher.performPrimary()
        #expect(performer.effects.isEmpty)
        running.count = 1
        launcher.actionsVisible = true
        launcher.inputText = "quit"
        launcher.performPrimary()
        #expect(performer.effects == [.quitApplication(fixture.appURL("Alpha"))])
        #expect(usage.history.records.isEmpty)
    }

    @Test func previewReturnsToTwentiethFile() async throws {
        let files = StubFiles(entries: (0..<25).map { index in
            FileEntry(name: "file \(index)", url: fixture.base.appendingPathComponent("file \(index)"))
        })
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, query in
            FileSearchScreenModel(query: query, files: files)
        }
        launcher.push(.fileSearch, query: "file")
        let screen = try #require(launcher.top as? FileSearchScreenModel)
        await screen.lookup?.value
        screen.select(19)
        for _ in 0..<2 {
            launcher.actionsVisible = true
            launcher.inputText = "preview"
            launcher.performPrimary()
            #expect(launcher.previewURL == files.entries[19].url)
            launcher.escape()
            #expect(launcher.previewURL == nil && launcher.query == "file" && screen.selection == 19)
        }
        launcher.perform(try #require(screen.results[19].actions.last), on: screen.results[19])
        launcher.panelDidHide()
        #expect(launcher.previewURL == nil && launcher.top === root)
        #expect(usage.history.records.isEmpty && performer.effects.isEmpty)
    }

    @Test func quicklinkUsesStableIDAndDirectURLsDoNotRecordUsage() throws {
        let store = LauncherPreferencesStore(fileURL: fixture.base.appendingPathComponent("launcher.json"))
        let link = Quicklink(name: "Documentation", destination: "https://example.com/?q={query}", alias: "docs")
        try store.saveQuicklink(link)
        let root = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all, files: StubFiles(),
                                   usage: usage, preferences: store)
        let launcher = LauncherModel(root: root, performer: performer, usage: usage) { _, _ in nil }
        launcher.query = "Documentation"
        launcher.performPrimary()
        #expect(launcher.query == "docs " && performer.effects.isEmpty)
        launcher.inputText += "A&B"
        launcher.performPrimary()
        #expect(performer.effects == [.open(URL(string: "https://example.com/?q=A%26B")!)])
        launcher.query = "https://example.org/private"
        launcher.performPrimary()
        #expect(Array(usage.history.records.keys) == [link.resultID])
    }
}
