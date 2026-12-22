import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

/// Scripted `AIStreaming`: records requests and keys; a held script stays open until `finishHeld`.
final class StubAI: AIStreaming, @unchecked Sendable {
    struct Script {
        var events: [AIStreamEvent]
        var error: AIError?
        var hold = false
    }

    private let lock = NSLock()
    private var scripts: [Script] = []
    private var recordedRequests: [AIRequest] = []
    private var recordedKeys: [String] = []
    private var held: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation?
    private var heldWasTerminated = false

    var requests: [AIRequest] { lock.withLock { recordedRequests } }
    var keys: [String] { lock.withLock { recordedKeys } }
    var heldTerminated: Bool { lock.withLock { heldWasTerminated } }

    func enqueue(_ events: [AIStreamEvent], error: AIError? = nil, hold: Bool = false) {
        lock.withLock { scripts.append(Script(events: events, error: error, hold: hold)) }
    }

    func stream(_ request: AIRequest, apiKey: String) -> AsyncThrowingStream<AIStreamEvent, any Error> {
        let script = lock.withLock { () -> Script in
            recordedRequests.append(request)
            recordedKeys.append(apiKey)
            return scripts.isEmpty ? Script(events: [.text("Answer"), .finished(.endTurn)]) : scripts.removeFirst()
        }
        let (stream, continuation) = AsyncThrowingStream<AIStreamEvent, any Error>.makeStream()
        for event in script.events {
            continuation.yield(event)
        }
        if script.hold {
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.heldWasTerminated = true }
            }
            lock.withLock { held = continuation }
        } else if let error = script.error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
        return stream
    }

    func finishHeld(with events: [AIStreamEvent]) {
        let continuation = lock.withLock { () -> AsyncThrowingStream<AIStreamEvent, any Error>.Continuation? in
            let held = self.held
            self.held = nil
            return held
        }
        for event in events {
            continuation?.yield(event)
        }
        continuation?.finish()
    }
}

@MainActor
final class StubKeys: APIKeyStoring {
    var key: String?

    init(key: String?) {
        self.key = key
    }

    func load() -> String? { key }
    func save(_ key: String) throws { self.key = key }
    func delete() throws { key = nil }
}

@MainActor
func waitUntil(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<2000 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(1))
    }
    Issue.record("condition was not met in time")
}

@MainActor
struct AskAIScreenModelTests {
    let ai = StubAI()
    let performer = StubPerformer()
    let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: "AskAIScreenModelTests-\(UUID().uuidString)")!
    }

    private func makeScreen(query: String = "hi", key: String? = "k") -> (AskAIScreenModel, StubKeys) {
        let keys = StubKeys(key: key)
        let screen = AskAIScreenModel(query: query, service: ai, keys: keys, performer: performer, defaults: defaults)
        return (screen, keys)
    }

    private func actionIDs(_ screen: AskAIScreenModel) -> [String] {
        screen.selectedResult?.actions.map(\.id) ?? []
    }

    @Test func initWithQueryAndKeyAsksOnce() async {
        ai.enqueue([.text("Hel"), .text("lo"), .finished(.endTurn)])
        let (screen, _) = makeScreen()
        await screen.streamTask?.value

        #expect(ai.requests.count == 1)
        #expect(ai.requests.first?.model == AIModelCatalog.defaultID)
        #expect(ai.requests.first?.messages == [AIMessage(role: .user, text: "hi")])
        #expect(ai.requests.first?.system == AskAI.systemPrompt)
        #expect(ai.requests.first?.maxTokens == AskAI.maxTokens)
        #expect(ai.keys == ["k"])
        #expect(screen.turns.map(\.state) == [.complete])
        #expect(screen.turns.first?.answer == "Hello")
        #expect(screen.focus == .followUp)
        #expect(screen.selectedResult?.actions.first?.title == "Copy Answer")
        #expect(screen.streamTask == nil)
    }

    @Test func copyAnswerCopiesAndRetitles() async {
        ai.enqueue([.text("Hello"), .finished(.endTurn)])
        let (screen, _) = makeScreen()
        await screen.streamTask?.value

        screen.perform(command: AskAICommand.copyAnswer)
        #expect(performer.effects == [.copyText("Hello")])
        #expect(screen.selectedResult?.actions.first?.title == "Answer Copied")

        screen.followUp = "x"
        #expect(screen.selectedResult?.actions.first?.title == "Copy Answer")
    }

    @Test func followUpSendsHistory() async {
        ai.enqueue([.text("Hello"), .finished(.endTurn)])
        let (screen, _) = makeScreen()
        await screen.streamTask?.value

        screen.followUp = "more"
        screen.submitFollowUp()
        #expect(screen.followUp == "")
        await screen.streamTask?.value

        #expect(ai.requests.count == 2)
        #expect(ai.requests.last?.messages == [
            AIMessage(role: .user, text: "hi"),
            AIMessage(role: .assistant, text: "Hello"),
            AIMessage(role: .user, text: "more"),
        ])
        #expect(screen.turns.count == 2)
        #expect(screen.turns.last?.state == .complete)
    }

    @Test func noKeyWaitsForSavedKey() async {
        let (screen, keys) = makeScreen(key: nil)
        #expect(ai.requests.isEmpty)
        #expect(screen.needsAPIKey)
        #expect(screen.focus == .apiKey)
        #expect(screen.selectedResult == nil)

        screen.saveAPIKey(" k ")
        #expect(keys.key == "k")
        #expect(!screen.needsAPIKey)
        await screen.streamTask?.value
        #expect(ai.requests.count == 1)
        #expect(ai.keys == ["k"])
        #expect(screen.turns.first?.state == .complete)
    }

    @Test func invalidKeyAsksForANewKey() async {
        ai.enqueue([], error: .invalidKey)
        let (screen, keys) = makeScreen()
        await screen.streamTask?.value

        #expect(screen.needsAPIKey)
        #expect(screen.keyNotice == "The saved key was rejected. Paste a new one.")
        #expect(screen.turns.first?.state == .failed("The API key was rejected."))
        #expect(keys.key == "k")
    }

    @Test func stopKeepsPartialTextAndLeavesHistory() async {
        ai.enqueue([.text("Part")], hold: true)
        let (screen, _) = makeScreen()
        await waitUntil { screen.turns.first?.state == .streaming }
        #expect(screen.selectedResult?.actions.first?.id == AskAICommand.stop)

        screen.perform(command: AskAICommand.stop)
        #expect(screen.turns.first?.state == .stopped)
        #expect(screen.turns.first?.answer == "Part")
        #expect(screen.selectedResult?.actions.first?.id == AskAICommand.retry)

        screen.followUp = "next"
        screen.submitFollowUp()
        await screen.streamTask?.value
        #expect(ai.requests.last?.messages == [AIMessage(role: .user, text: "next")])
    }

    @Test func modelChoiceIsUsedAndRemembered() async {
        let (screen, _) = makeScreen()
        await screen.streamTask?.value

        screen.perform(command: AskAICommand.modelPrefix + "claude-haiku-5-5")
        #expect(screen.selectedModel.id == "claude-haiku-5-5")
        screen.query = "another"
        screen.perform(command: AskAICommand.ask)
        await screen.streamTask?.value
        #expect(ai.requests.last?.model == "claude-haiku-5-5")

        let (second, _) = makeScreen(query: "")
        #expect(second.selectedModel.id == "claude-haiku-5-5")
    }

    @Test func actionOrderIsStableWhenStreamEnds() async {
        ai.enqueue([.text("Run:\n```bash\nls\n```\n")], hold: true)
        let (screen, _) = makeScreen()
        await waitUntil { screen.turns.first?.state == .streaming }

        let middle = [
            "continue-in-chat", "new-chat",
            "model:claude-fable-5-2", "model:claude-sonnet-5-6", "model:claude-haiku-5-5",
            "model:claude-opus-5-5", "model:claude-sonnet-5-5",
            "remove-key",
        ]
        #expect(actionIDs(screen) == ["stop"] + middle)

        let task = screen.streamTask
        ai.finishHeld(with: [.finished(.endTurn)])
        await task?.value

        let finished = actionIDs(screen)
        #expect(finished.first == "copy-answer")
        #expect(Array(finished.dropFirst().prefix(middle.count)) == middle)
        #expect(finished.count == middle.count + 2)
        #expect(finished.last == "copy-code")

        screen.perform(command: AskAICommand.copyCode)
        #expect(performer.effects == [.copyText("ls")])
    }
}

/// `LauncherModel` with Ask AI wired in.
@MainActor
struct AskAILauncherTests {
    let fixture: Fixture
    let ai = StubAI()
    let keys = StubKeys(key: "k")
    let performer = StubPerformer()
    let defaults: UserDefaults
    let root: RootScreenModel
    let model: LauncherModel
    let dismissCounter = LauncherModelTests.Counter()

    init() throws {
        fixture = try Fixture(apps: ["Alpha"])
        defaults = UserDefaults(suiteName: "AskAILauncherTests-\(UUID().uuidString)")!
        let usage = UsageStore(fileURL: fixture.usageURL)
        let files = StubFiles()
        root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.all,
            files: files,
            usage: usage
        )
        let ai = self.ai
        let keys = self.keys
        let performer = self.performer
        let defaults = self.defaults
        model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            switch screen {
            case .fileSearch:
                return FileSearchScreenModel(query: query, files: files)
            case .askAI:
                return AskAIScreenModel(query: query, service: ai, keys: keys, performer: performer, defaults: defaults)
            default:
                return nil
            }
        }
        let counter = dismissCounter
        model.onDismiss = { counter.count += 1 }
    }

    private func askHi() async throws -> AskAIScreenModel {
        model.query = "hi"
        model.handleTab()
        let screen = try #require(model.top as? AskAIScreenModel)
        await screen.streamTask?.value
        return screen
    }

    @Test func tabOnRootAsksTheRootQuery() async throws {
        let screen = try await askHi()
        #expect(model.stack.count == 2)
        #expect(screen.query == "hi")
        #expect(ai.requests.map(\.messages) == [[AIMessage(role: .user, text: "hi")]])
        #expect(screen.turns.first?.state == .complete)
    }

    @Test func newChatActionStaysOnScreen() async throws {
        let screen = try await askHi()
        let result = try #require(model.top.selectedResult)
        let newChat = try #require(result.actions.first { $0.id == AskAICommand.newChat })

        model.perform(newChat, on: result)

        #expect(screen.turns.isEmpty)
        #expect(screen.query == "")
        #expect(screen.focus == .question)
        #expect(performer.effects.isEmpty)
        #expect(dismissCounter.count == 0)
        #expect(model.top === screen)
    }

    @Test func alternateOpensChatAndDismisses() async throws {
        let screen = try await askHi()
        let url = try #require(AskAI.chatURL(turns: screen.turns))

        model.performAlternate()

        #expect(performer.effects == [.open(url)])
        #expect(dismissCounter.count == 1)
    }

    @Test func panelDidHidePopsAndEndsTheStream() async throws {
        ai.enqueue([.text("Par")], hold: true)
        model.query = "hi"
        model.handleTab()
        let screen = try #require(model.top as? AskAIScreenModel)
        await waitUntil { screen.turns.first?.state == .streaming }

        model.panelDidHide()

        #expect(model.stack.count == 1)
        #expect(model.top === root)
        await waitUntil { ai.heldTerminated }
        #expect(ai.heldTerminated)
    }
}
