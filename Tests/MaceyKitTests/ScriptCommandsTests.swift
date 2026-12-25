import AppKit
import MaceyCore
@testable import MaceyKit
import Testing

private actor TestScriptRunner: ScriptRunning {
    var inputs: [String] = []
    var fail = false
    let gate: AsyncStream<Void>?
    private(set) var cancelled = false

    init(gate: AsyncStream<Void>? = nil) {
        self.gate = gate
    }

    func failNext() { fail = true }

    func run(_ entry: ScriptEntry, in directory: URL, input: String) async throws -> ScriptOutput {
        inputs.append(input)
        if fail {
            fail = false
            throw CocoaError(.fileReadNoPermission)
        }
        if let gate {
            for await _ in gate {}
            cancelled = Task.isCancelled
        }
        return ScriptOutput(text: input, truncated: false, end: .exited(0))
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ScriptCommandsTests {
    private let fixture: ScriptFixture
    private let suite = "ScriptCommandsTests.\(UUID())"
    private let defaults: UserDefaults
    private let store: ScriptStore
    private let usage: UsageStore
    private let performer = StubPerformer()

    init() throws {
        fixture = try ScriptFixture()
        defaults = try #require(UserDefaults(suiteName: suite))
        store = ScriptStore(defaults: defaults)
        usage = UsageStore(fileURL: fixture.directory.appendingPathComponent("usage.json"))
    }

    private func cleanUp() {
        defaults.removePersistentDomain(forName: suite)
        fixture.remove()
    }

    private func launcher(_ runner: any ScriptRunning) -> LauncherModel {
        let root = RootScreenModel(
            indexer: AppIndexer(roots: []), catalog: CommandCatalog.all, files: StubFiles(), usage: usage
        )
        store.onChange = { [weak root] in root?.updateScriptResults($0) }
        let model = LauncherModel(root: root, performer: performer, usage: usage) { [store] id, query in
            switch id {
            case .scriptCommands: return ScriptListScreenModel(store: store)
            case .scriptInput: return ScriptInputScreenModel(scriptID: query, store: store, runner: runner)
            default: return nil
            }
        }
        model.onShow = { [store] in store.refresh() }
        return model
    }

    @Test func discoveryAndPreference() async throws {
        defer { cleanUp() }
        let list = ScriptListScreenModel(store: store)
        store.refresh()
        #expect(store.refreshTask == nil)
        #expect(list.status?.contains("Settings") == true)
        for path in ["relative", "/bad\0path"] {
            defaults.set(path, forKey: "scripts.directory")
            #expect(ScriptStore(defaults: defaults).directory == nil)
        }
        let first = try fixture.write("", name: "Alpha.sh")
        let second = try fixture.write("", name: "Beta.sh")
        for name in ["hidden.SH", ".hidden.sh", "other.txt"] {
            _ = try fixture.write("", name: name)
        }
        let sub = fixture.directory.appendingPathComponent("folder.sh")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try "".write(to: sub.appendingPathComponent("nested.sh"), atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: fixture.directory.appendingPathComponent("linked.sh"), withDestinationURL: first.url
        )
        let fifo = fixture.directory.appendingPathComponent("pipe.sh")
        try #require(mkfifo(fifo.path, 0o600) == 0)
        let alias = fixture.directory.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.directory)
        store.setDirectory(alias)
        #expect(store.isLoading)
        await store.refreshTask?.value
        #expect(store.entries == [first, second])
        #expect(ScriptStore(defaults: defaults).directory == fixture.directory)
        #expect(list.selectedResult == first.result)
        list.moveSelection(by: 99)
        #expect(list.selectedResult == second.result)
        list.query = "bt"
        #expect(list.selection == 0)
        #expect(list.results == [second.result])
        list.query = "zz"
        #expect(list.selectedResult == nil)
        #expect(list.status == "No matching scripts.")
        store.setDirectory(sub)
        #expect(store.entries.isEmpty)
        await store.refreshTask?.value
        #expect(store.entries.map(\.result.title) == ["nested"])
        try FileManager.default.removeItem(at: sub)
        store.refresh()
        await store.refreshTask?.value
        #expect(store.entries.isEmpty)
        #expect(store.notice != nil)
        store.setDirectory(nil)
        #expect(defaults.object(forKey: "scripts.directory") == nil)
        #expect(fixture.exists("Alpha.sh"))
    }

    @Test func staleScansAreIgnored() async throws {
        defer { cleanUp() }
        let entry = try fixture.write("")
        let ready = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        let delayed = ScriptStore(defaults: defaults) { _ in
            await withCheckedContinuation { ready.continuation.yield($0) }
            return [entry]
        }
        var iterator = ready.stream.makeAsyncIterator()
        delayed.setDirectory(fixture.directory)
        let stale = try #require(delayed.refreshTask)
        let first = try #require(await iterator.next())
        delayed.refresh()
        let current = try #require(delayed.refreshTask)
        let second = try #require(await iterator.next())
        delayed.setDirectory(nil)
        first.resume()
        second.resume()
        await stale.value
        await current.value
        #expect(delayed.entries.isEmpty)
        #expect(!delayed.isLoading)
        #expect(delayed.notice == nil)
    }

    @Test func searchAndRefresh() async throws {
        defer { cleanUp() }
        let runner = TestScriptRunner()
        let model = launcher(runner)
        let entry = try fixture.write("", name: "Rare Name.sh")
        store.setDirectory(fixture.directory)
        await store.refreshTask?.value
        #expect(!model.root.flatResults.contains(entry.result))
        model.query = "rare name"
        #expect(model.top.selectedResult == entry.result)
        model.query = "1+1"
        #expect(model.top.selectedResult?.id == SearchResult.calculatorID)
        model.query = "Script Commands"
        model.performPrimary()
        #expect(model.topScreenID == .scriptCommands)
        model.prepareForShow(opening: .scriptCommands)
        await store.refreshTask?.value
        #expect(model.top.selectedResult == entry.result)
        model.performPrimary()
        #expect(model.query.isEmpty)
        try FileManager.default.removeItem(at: entry.url)
        store.refresh()
        await store.refreshTask?.value
        #expect(model.top.selectedResult == nil)
        model.performPrimary()
        model.pop()
        #expect(model.top.selectedResult == nil)
        model.push(.scriptInput, query: entry.url.path)
        #expect(model.top.selectedResult == nil)
        #expect(await runner.inputs.isEmpty)
    }

    @Test(arguments: [UInt16(36), UInt16(76)])
    func returnRepeats(key: UInt16) async throws {
        defer { cleanUp() }
        let runner = TestScriptRunner()
        let model = launcher(runner)
        let coordinator = SearchTextField.Coordinator(model: model)
        let text = key == 36 ? "\r" : "\u{3}"
        func event(_ repeated: Bool) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeated, keyCode: key
            ))
        }
        let fresh = try event(false)
        let repeated = try event(true)
        _ = try fixture.write("")
        store.setDirectory(fixture.directory)
        await store.refreshTask?.value
        model.push(.scriptCommands, query: "")
        #expect(coordinator.handleNewline(event: fresh))
        let screen = try #require(model.top as? ScriptInputScreenModel)
        model.handleTab()
        #expect(coordinator.handleNewline(event: repeated))
        model.actionsVisible = true
        #expect(coordinator.handleNewline(event: repeated))
        #expect(model.actionsVisible)
        #expect(screen.runTask == nil)
        #expect(await runner.inputs.isEmpty)
        #expect(coordinator.handleNewline(event: fresh))
        await screen.runTask?.value
        #expect(await runner.inputs == [""])
        #expect(coordinator.handleNewline(event: repeated))
        #expect(screen.runTask == nil)
        model.query = "  argument  "
        #expect(coordinator.handleNewline(event: fresh))
        await screen.runTask?.value
        #expect(await runner.inputs == ["", "  argument  "])
    }

    @Test func retryAndInputValidation() async throws {
        defer { cleanUp() }
        let runner = TestScriptRunner()
        let entry = try fixture.write("")
        store.setDirectory(fixture.directory)
        await store.refreshTask?.value
        let screen = ScriptInputScreenModel(scriptID: entry.id, store: store, runner: runner)
        screen.query = "bad\0input"
        screen.perform(command: "run-script")
        #expect(screen.errorMessage != nil)
        #expect(screen.runTask == nil)
        await runner.failNext()
        screen.query = "first"
        screen.perform(command: "run-script")
        await screen.runTask?.value
        #expect(screen.errorMessage != nil)
        screen.query = "second"
        screen.perform(command: "run-script")
        screen.perform(command: "run-script")
        #expect(screen.selectedResult == nil)
        screen.query = "updated"
        await screen.runTask?.value
        #expect(screen.submittedInput == "second")
        #expect(screen.output?.text == "second")
        #expect(screen.errorMessage == nil)
        #expect(await runner.inputs == ["first", "second"])
    }

    @Test(arguments: ["pop", "hide", "show"])
    func teardown(_ operation: String) async throws {
        defer { cleanUp() }
        let gate = AsyncStream<Void>.makeStream()
        let runner = TestScriptRunner(gate: gate.stream)
        let model = launcher(runner)
        let entry = try fixture.write("")
        store.setDirectory(fixture.directory)
        await store.refreshTask?.value
        model.push(.scriptInput, query: entry.id)
        let screen = try #require(model.top as? ScriptInputScreenModel)
        model.performPrimary()
        let task = try #require(screen.runTask)
        let deadline = ContinuousClock.now + .seconds(2)
        while await runner.inputs.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await runner.inputs == [""])
        switch operation {
        case "pop": model.escape()
        case "hide": model.panelDidHide()
        default: model.prepareForShow()
        }
        gate.continuation.finish()
        await task.value
        #expect(await runner.cancelled)
        #expect(screen.output == nil)
        #expect(screen.errorMessage == nil)
        #expect(!screen.isRunning)
        screen.perform(command: "run-script")
        #expect(screen.runTask == nil)
    }

    @Test func isolatedLauncherRun() async throws {
        defer { cleanUp() }
        let model = launcher(ScriptRunner(timeout: .seconds(5)))
        var dismissed = false
        model.onDismiss = { dismissed = true }
        let entry = try fixture.write(#"touch marker; printf 'Hello, %s!\n' "$1""#, name: "Greet Me.sh")
        store.setDirectory(fixture.directory)
        await store.refreshTask?.value
        model.query = "Greet Me"
        #expect(model.top.selectedResult == entry.result)
        #expect(!fixture.exists("marker"))
        model.performPrimary()
        let screen = try #require(model.top as? ScriptInputScreenModel)
        #expect(screen.query.isEmpty)
        let input = "  $HOME; *  "
        model.query = input
        #expect(!fixture.exists("marker"))
        model.performPrimary()
        let task = try #require(screen.runTask)
        await task.value
        #expect(fixture.exists("marker"))
        #expect(screen.output == ScriptOutput(text: "Hello, \(input)!\n", truncated: false, end: .exited(0)))
        #expect(model.top === screen)
        #expect(!dismissed)
        #expect(usage.history.records.isEmpty)
        #expect(performer.effects.isEmpty)
    }
}
