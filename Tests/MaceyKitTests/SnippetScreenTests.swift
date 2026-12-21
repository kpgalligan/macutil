import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct SnippetScreenTests {
    final class ModelBox {
        weak var model: LauncherModel?
    }

    let now = SnippetFixture.now
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)

    let fixture: Fixture
    let snippets = SnippetFixture()
    let store: SnippetStore
    let clipboard = FakeClipboard()
    let typer = FakeTyper()
    let monitor = FakeMonitor()
    let frontApps: FakeFrontApps
    let permission = FakePermission(granted: true)
    let inserter: SnippetInserter
    let expander: SnippetExpander
    let performer = StubPerformer()
    let usage: UsageStore
    let model: LauncherModel
    let dismissCounter = LauncherModelTests.Counter()
    let showCounter = LauncherModelTests.Counter()

    init() throws {
        fixture = try Fixture(apps: [])
        store = SnippetStore(fileURL: snippets.fileURL)
        frontApps = FakeFrontApps(safari)
        usage = UsageStore(fileURL: fixture.usageURL)
        let now = self.now
        inserter = SnippetInserter(clipboard: clipboard, typer: typer, calendar: SnippetFixture.calendar, now: { now })
        expander = SnippetExpander(
            store: store,
            inserter: inserter,
            monitor: monitor,
            permission: permission,
            defaults: snippets.defaults,
            retryInterval: 0
        )
        let root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.all,
            files: StubFiles(),
            usage: usage
        )
        let store = self.store
        let inserter = self.inserter
        let expander = self.expander
        let frontApps = self.frontApps
        let permission = self.permission
        let defaults = snippets.defaults
        let box = ModelBox()
        model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            switch screen {
            case .snippets:
                return SnippetsScreenModel(
                    query: query,
                    store: store,
                    inserter: inserter,
                    expander: expander,
                    frontApps: frontApps,
                    permission: permission,
                    defaults: defaults,
                    calendar: SnippetFixture.calendar
                )
            case .snippetEditor:
                return SnippetEditorModel(snippetID: UUID(uuidString: query), store: store, now: { now }) { savedID in
                    guard let model = box.model else { return }
                    model.pop()
                    if let savedID, let list = model.top as? SnippetsScreenModel {
                        list.select(id: savedID)
                    }
                }
            default:
                return nil
            }
        }
        box.model = model
        let dismissCounter = self.dismissCounter
        model.onDismiss = { dismissCounter.count += 1 }
        let showCounter = self.showCounter
        model.onShow = { [weak expander] in
            showCounter.count += 1
            expander?.handle(.boundary)
        }
    }

    private var dismissals: Int { dismissCounter.count }

    private func open() throws -> SnippetsScreenModel {
        model.push(.snippets, query: "")
        return try #require(model.top as? SnippetsScreenModel)
    }

    private func editor() throws -> SnippetEditorModel {
        try #require(model.top as? SnippetEditorModel)
    }

    @discardableResult
    private func add(_ name: String, keyword: String = "", folder: String = "General", body: String = "text") -> Snippet {
        let snippet = Snippet(name: name, keyword: keyword, folder: folder, body: body, modifiedAt: now)
        store.save(snippet)
        return snippet
    }

    private func actionIDs(_ screen: SnippetsScreenModel) -> [String] {
        screen.selectedResult?.actions.map(\.id) ?? []
    }

    // MARK: Empty and create

    @Test func emptyStoreOffersNew() throws {
        let screen = try open()
        let result = try #require(screen.selectedResult)
        #expect(result.id == "macey.snippets")
        #expect(result.actions.map(\.id) == ["new", "expansion-on"])
        #expect(screen.shortcuts.map(\.key) == ["n"])

        model.performPrimary()

        #expect(model.stack.count == 3)
        #expect(try editor().title == "New Snippet")
        #expect(try editor().focus == .name)
        #expect(dismissals == 0)
    }

    @Test func newSnippetSavesPopsAndSelects() throws {
        add("Alpha", folder: "Code")
        let screen = try open()
        #expect(model.performShortcut("n"))
        let editor = try editor()
        #expect(editor.folder == "Code")

        model.query = "Signature"
        editor.keyword = ";sig"
        editor.body = "Best,\nRowan"
        #expect(model.performShortcut("s"))

        #expect(model.stack.count == 2)
        #expect(model.top === screen)
        let saved = try #require(store.library.snippet(keyword: ";sig"))
        #expect(saved.name == "Signature")
        #expect(saved.folder == "Code")
        #expect(saved.modifiedAt == now)
        #expect(screen.selectedItem?.id == saved.id)
        #expect(store.draft == nil)
        #expect(dismissals == 0)
    }

    @Test func problemsKeepTheEditor() throws {
        add("Sign-off", keyword: ";sign")
        _ = try open()
        model.performShortcut("n")
        let editor = try editor()

        editor.body = "x"
        model.performShortcut("s")
        #expect(editor.problem == "Give the snippet a name.")
        #expect(model.top === editor)

        model.query = "Sig"
        #expect(editor.problem == nil)
        editor.keyword = ";sig"
        model.performShortcut("s")
        #expect(editor.problem == "This keyword clashes with ;sign (Sign-off).")
        #expect(model.top === editor)
        #expect(store.library.snippets.count == 1)

        editor.body = "  \n"
        editor.keyword = ""
        model.performShortcut("s")
        #expect(editor.problem == "Add the text this snippet inserts.")
    }

    @Test func editKeepsID() throws {
        let sig = add("Sig", keyword: ";sig", folder: "Email", body: "Best")
        _ = try open()
        #expect(model.performShortcut("e"))
        let editor = try editor()
        #expect(editor.title == "Edit Snippet")
        #expect(editor.query == "Sig")
        #expect(editor.keyword == ";sig")
        #expect(editor.folder == "Email")
        #expect(editor.body == "Best")
        #expect(editor.focus == .body)
        #expect(editor.selectedResult?.actions.map(\.id) == ["save", "discard", "delete"])

        editor.body = "Cheers"
        model.performShortcut("s")

        #expect(store.library.snippets.count == 1)
        #expect(store.library.snippet(id: sig.id)?.body == "Cheers")
        #expect(model.top is SnippetsScreenModel)
    }

    @Test func tabCyclesFields() throws {
        _ = try open()
        model.performShortcut("n")
        let editor = try editor()
        var seen: [SnippetEditorFocus] = []
        for _ in 0..<4 {
            model.handleTab()
            seen.append(editor.focus)
        }
        #expect(seen == [.keyword, .folder, .body, .name])
    }

    @Test func escapeKeepsDraftAndDiscardClears() throws {
        _ = try open()
        model.performShortcut("n")
        model.query = "Draft"
        try editor().body = "half done"

        model.escape()
        #expect(model.top is SnippetsScreenModel)

        model.performShortcut("n")
        let reopened = try editor()
        #expect(reopened.query == "Draft")
        #expect(reopened.body == "half done")

        reopened.perform(command: SnippetCommand.discard)
        #expect(model.top is SnippetsScreenModel)
        #expect(store.draft == nil)
        #expect(store.library.snippets.isEmpty)

        model.performShortcut("n")
        #expect(try editor().query == "")
    }

    @Test func editorDeleteRemoves() throws {
        let sig = add("Sig")
        _ = try open()
        model.performShortcut("e")
        try editor().perform(command: SnippetCommand.delete)
        #expect(store.library.snippet(id: sig.id) == nil)
        #expect(model.top is SnippetsScreenModel)
    }

    // MARK: Paste and copy

    @Test func grantedPasteTypesIntoTarget() throws {
        add("Hello", body: "hello")
        let screen = try open()
        let result = try #require(screen.selectedResult)
        #expect(result.actions.first?.title == "Paste to Safari")
        #expect(result.actions.map(\.id) == ["paste", "copy", "edit", "new", "delete", "expansion-on"])
        #expect(screen.shortcuts.map(\.key) == ["e", "n"])

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(typer.calls == [FakeTyper.Call(app: safari, deleting: 0, leftMoves: 0)])
        #expect(dismissals == 1)
        #expect(performer.effects.isEmpty)
        #expect(usage.history.records.isEmpty)
    }

    @Test func firstPasteWithoutPermissionAsks() throws {
        permission.isGranted = false
        add("Hello", body: "hello")
        let screen = try open()
        #expect(screen.selectedResult?.actions.first?.id == "paste")
        #expect(actionIDs(screen).last == "allow-paste")

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(permission.requests == 1)
        #expect(typer.calls.isEmpty)
        #expect(dismissals == 1)

        let next = try open()
        #expect(next.selectedResult?.actions.first?.id == "copy")
    }

    @Test func noTargetCopies() throws {
        frontApps.current = nil
        add("Hello", body: "hello")
        let screen = try open()
        #expect(screen.target == nil)
        #expect(screen.selectedResult?.actions.first?.id == "copy")

        model.performPrimary()

        #expect(clipboard.writes == [.text("hello")])
        #expect(typer.calls.isEmpty)
        #expect(permission.requests == 0)
        #expect(dismissals == 1)
    }

    // MARK: Selection

    @Test func deleteMovesSelection() throws {
        add("a")
        add("b")
        add("c")
        let screen = try open()
        screen.moveSelection(by: 1)
        #expect(screen.selectedItem?.name == "b")

        screen.perform(command: SnippetCommand.delete)
        #expect(store.library.snippets.map(\.name) == ["a", "c"])
        #expect(screen.selectedItem?.name == "c")

        screen.perform(command: SnippetCommand.delete)
        #expect(screen.selectedItem?.name == "a")
    }

    @Test func queryNarrowsAndReselects() throws {
        add("apple pie")
        add("banana")
        add("apple tart")
        let screen = try open()
        screen.moveSelection(by: 2)
        #expect(screen.selectedItem?.name == "banana")

        model.query = "apple"

        #expect(screen.sections.flatMap(\.items).map(\.name) == ["apple pie", "apple tart"])
        #expect(screen.selectedItem?.name == "apple pie")
    }

    // MARK: Expansion

    @Test func expansionOnWithoutPermission() throws {
        permission.isGranted = false
        add("Sig", keyword: ";sig")
        let screen = try open()
        #expect(screen.notice == nil)

        screen.perform(command: SnippetCommand.expansionOn)

        #expect(expander.isEnabled)
        #expect(permission.requests == 1)
        #expect(screen.notice?.hasPrefix("Keyword expansion needs Accessibility.") == true)
        #expect(actionIDs(screen).contains("expansion-off"))
        #expect(monitor.starts == 0)
    }

    @Test func expansionLabelStates() throws {
        add("Plain")
        let sig = add("Sig", keyword: ";sig")
        let screen = try open()
        #expect(screen.expansionLabel == "No keyword")

        screen.select(id: sig.id)
        #expect(screen.expansionLabel == "Off")

        permission.isGranted = false
        screen.perform(command: SnippetCommand.expansionOn)
        #expect(screen.expansionLabel == "Needs Accessibility")

        permission.isGranted = true
        #expect(screen.expansionLabel == "All apps")

        screen.perform(command: SnippetCommand.expansionOff)
        #expect(!expander.isEnabled)
        #expect(screen.expansionLabel == "Off")
    }

    // MARK: Launcher

    @Test func unknownShortcutsAndRootPop() throws {
        #expect(!model.performShortcut("n"))
        model.pop()
        #expect(model.stack.count == 1)

        _ = try open()
        #expect(!model.performShortcut("x"))
        #expect(model.stack.count == 2)
    }

    @Test func prepareForShowCallsOnShow() {
        model.prepareForShow()
        #expect(showCounter.count == 1)
        model.prepareForShow()
        #expect(showCounter.count == 2)
    }

    @Test func showingThePanelBreaksAKeyword() {
        add("Sig", keyword: ";sig", body: "Best")
        expander.handle(.text(";s"))
        model.prepareForShow()
        expander.handle(.text("i"))
        expander.handle(.text("g"))
        #expect(typer.calls.isEmpty)
    }
}
