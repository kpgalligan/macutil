import Foundation
import MaceyCore
import Observation

public enum AskAIFocus: Sendable {
    case question
    case followUp
    case apiKey
}

/// `.screenCommand` ids the Ask AI screen handles.
public enum AskAICommand {
    public static let ask = "ask"
    public static let stop = "stop"
    public static let retry = "retry"
    public static let copyAnswer = "copy-answer"
    public static let copyCode = "copy-code"
    public static let newChat = "new-chat"
    public static let removeKey = "remove-key"
    public static let modelPrefix = "model:"
}

/// State of the pushed Ask AI screen: one unsaved conversation with Claude.
@MainActor
@Observable
public final class AskAIScreenModel: ScreenModel {
    public static let modelDefaultsKey = "ai.model"
    static let resultID = "macey.ask-ai"
    static let tintHex = "#8a3f9c"
    static let refusalMessage = "Claude declined to answer this."
    static let rejectedKeyNotice = "The saved key was rejected. Paste a new one."
    static let saveFailedNotice = "Could not save the key to the Keychain."

    public let title = "Ask AI"
    public let placeholder = "Ask anything"

    @ObservationIgnored private let service: any AIStreaming
    @ObservationIgnored private let keys: any APIKeyStoring
    @ObservationIgnored private let performer: any ActionPerforming
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var nextTurnID = 0
    @ObservationIgnored private var streamGeneration = 0
    /// The running stream, nil when no stream runs.
    @ObservationIgnored public private(set) var streamTask: Task<Void, Never>?

    private var storedQuery: String
    private var storedFollowUp = ""
    private var storedTurns: [AITurn] = []
    private var storedFocus: AskAIFocus = .question

    public private(set) var selectedModel: AIModel
    public private(set) var needsAPIKey: Bool
    public private(set) var keyNotice: String?
    public private(set) var answerCopied = false

    public init(
        query: String,
        service: any AIStreaming,
        keys: any APIKeyStoring,
        performer: any ActionPerforming,
        defaults: UserDefaults = .standard
    ) {
        self.service = service
        self.keys = keys
        self.performer = performer
        self.defaults = defaults
        self.storedQuery = query
        self.selectedModel = AIModelCatalog.model(
            id: defaults.string(forKey: Self.modelDefaultsKey) ?? AIModelCatalog.defaultID
        )
        self.needsAPIKey = keys.load() == nil
        if !needsAPIKey, !Self.trimmed(query).isEmpty {
            ask()
        }
    }

    public var query: String {
        get { storedQuery }
        set {
            guard newValue != storedQuery else { return }
            storedQuery = newValue
            answerCopied = false
        }
    }

    public var followUp: String {
        get { storedFollowUp }
        set {
            guard newValue != storedFollowUp else { return }
            storedFollowUp = newValue
            answerCopied = false
        }
    }

    public private(set) var turns: [AITurn] {
        get { storedTurns }
        set {
            guard newValue != storedTurns else { return }
            storedTurns = newValue
            answerCopied = false
        }
    }

    /// `.apiKey` whenever a key is needed.
    public var focus: AskAIFocus {
        needsAPIKey ? .apiKey : storedFocus
    }

    public var isStreaming: Bool {
        switch turns.last?.state {
        case .waiting?, .streaming?:
            return true
        default:
            return false
        }
    }

    public var selectedResult: SearchResult? {
        guard !needsAPIKey else { return nil }
        var actions = [primaryAction]
        if let chat = alternateAction {
            actions.append(chat)
        }
        if !turns.isEmpty {
            actions.append(ResultAction(id: AskAICommand.newChat, title: "New Chat", effect: .screenCommand(AskAICommand.newChat)))
        }
        for model in AIModelCatalog.all where model.id != selectedModel.id {
            let id = AskAICommand.modelPrefix + model.id
            actions.append(ResultAction(id: id, title: "Use \(model.name)", effect: .screenCommand(id)))
        }
        actions.append(ResultAction(id: AskAICommand.removeKey, title: "Remove API Key", effect: .screenCommand(AskAICommand.removeKey)))
        // Appears without a user action when a stream ends, so it must stay last (see LauncherModel.actionSelection).
        if lastCodeBlock != nil {
            actions.append(ResultAction(id: AskAICommand.copyCode, title: "Copy Last Code Block", effect: .screenCommand(AskAICommand.copyCode)))
        }
        return SearchResult(
            id: Self.resultID,
            title: title,
            subtitle: "",
            kind: .command,
            alias: nil,
            icon: .symbol(name: "sparkle", tintHex: Self.tintHex),
            actions: actions
        )
    }

    /// `Continue in Chat`: opens the conversation on claude.ai.
    public var alternateAction: ResultAction? {
        guard let url = AskAI.chatURL(turns: turns) else { return nil }
        return ResultAction(id: "continue-in-chat", title: "Continue in Chat", effect: .open(url))
    }

    public func moveSelection(by delta: Int) {}

    public func perform(command: String) {
        switch command {
        case AskAICommand.ask:
            ask()
        case AskAICommand.stop:
            stop()
        case AskAICommand.retry:
            retry()
        case AskAICommand.copyAnswer:
            guard let answer = turns.last?.answer else { return }
            copy(answer)
            answerCopied = true
        case AskAICommand.copyCode:
            guard let code = lastCodeBlock else { return }
            copy(code)
        case AskAICommand.newChat:
            cancelStream()
            turns = []
            query = ""
            followUp = ""
            storedFocus = .question
        case AskAICommand.removeKey:
            try? keys.delete()
            cancelStream()
            turns = []
            needsAPIKey = true
        case ScreenCommand.tab:
            guard !turns.isEmpty else { return }
            storedFocus = storedFocus == .question ? .followUp : .question
        default:
            if command.hasPrefix(AskAICommand.modelPrefix) {
                let id = String(command.dropFirst(AskAICommand.modelPrefix.count))
                selectedModel = AIModelCatalog.model(id: id)
                defaults.set(selectedModel.id, forKey: Self.modelDefaultsKey)
            }
        }
    }

    /// Return in the follow-up field.
    public func submitFollowUp() {
        let text = Self.trimmed(followUp)
        guard !text.isEmpty else {
            if let primary = selectedResult?.actions.first, case .screenCommand(let id) = primary.effect {
                perform(command: id)
            }
            return
        }
        guard !isStreaming else { return }
        guard keys.load() != nil else {
            needsAPIKey = true
            return
        }
        let history = turns
        followUp = ""
        startTurn(question: text, history: history)
    }

    public func saveAPIKey(_ key: String) {
        let trimmed = Self.trimmed(key)
        guard !trimmed.isEmpty else { return }
        do {
            try keys.save(trimmed)
        } catch {
            keyNotice = Self.saveFailedNotice
            return
        }
        needsAPIKey = false
        keyNotice = nil
        if let last = turns.last, case .failed = last.state {
            retry()
        } else if turns.isEmpty, !Self.trimmed(query).isEmpty {
            ask()
        }
    }

    /// Copies through the performer; never dismisses.
    public func copy(_ text: String) {
        performer.perform(.copyText(text))
    }

    public func teardown() {
        cancelStream()
    }

    // MARK: - Private

    private var primaryAction: ResultAction {
        if isStreaming {
            return command(AskAICommand.stop, "Stop")
        }
        let question = Self.trimmed(query)
        if turns.isEmpty || (!question.isEmpty && question != turns[0].question) {
            return command(AskAICommand.ask, "Ask AI")
        }
        if let last = turns.last {
            switch last.state {
            case .failed, .stopped:
                return command(AskAICommand.retry, "Try Again")
            default:
                break
            }
        }
        return command(AskAICommand.copyAnswer, answerCopied ? "Answer Copied" : "Copy Answer")
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }

    /// The last code block of the last complete answer.
    private var lastCodeBlock: String? {
        guard let answer = turns.last(where: { $0.state == .complete })?.answer else { return nil }
        for segment in AskAI.segments(answer).reversed() {
            if case .code(_, let code) = segment {
                return code
            }
        }
        return nil
    }

    private func ask() {
        let question = Self.trimmed(query)
        guard !question.isEmpty else { return }
        guard keys.load() != nil else {
            needsAPIKey = true
            return
        }
        cancelStream()
        turns = []
        startTurn(question: question, history: [])
    }

    private func stop() {
        cancelStream()
        guard let index = turns.indices.last else { return }
        switch turns[index].state {
        case .waiting, .streaming:
            turns[index].state = .stopped
        default:
            break
        }
    }

    private func retry() {
        guard let last = turns.last else { return }
        cancelStream()
        let history = Array(turns.dropLast())
        turns = history
        startTurn(question: last.question, history: history)
    }

    private func startTurn(question: String, history: [AITurn]) {
        guard let key = keys.load() else {
            needsAPIKey = true
            return
        }
        let id = nextTurnID
        nextTurnID += 1
        turns.append(AITurn(id: id, question: question, answer: "", state: .waiting))
        storedFocus = .followUp

        let request = AIRequest(
            model: selectedModel.id,
            system: AskAI.systemPrompt,
            messages: AskAI.messages(history: history, question: question),
            maxTokens: AskAI.maxTokens
        )
        let stream = service.stream(request, apiKey: key)
        streamGeneration += 1
        let generation = streamGeneration
        streamTask = Task { [weak self] in
            do {
                for try await event in stream {
                    guard let self, !Task.isCancelled else { return }
                    self.apply(event, turnID: id)
                }
                guard let self, !Task.isCancelled else { return }
                self.endIfOpen(turnID: id)
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.fail(error, turnID: id)
            }
            self?.clearTask(generation)
        }
    }

    private func apply(_ event: AIStreamEvent, turnID: Int) {
        guard let index = openTurnIndex(turnID) else { return }
        switch event {
        case .text(let text):
            turns[index].state = .streaming
            turns[index].answer += text
        case .finished(.refusal):
            turns[index].state = .failed(Self.refusalMessage)
        case .finished:
            turns[index].state = .complete
        }
    }

    /// A stream that ended without `.finished` was cut short.
    private func endIfOpen(turnID: Int) {
        guard let index = openTurnIndex(turnID) else { return }
        turns[index].state = .failed(AIError.cutShort.userMessage)
    }

    private func fail(_ error: any Error, turnID: Int) {
        guard let index = openTurnIndex(turnID) else { return }
        let aiError = error as? AIError ?? .other(String(describing: error))
        turns[index].state = .failed(aiError.userMessage)
        if aiError == .invalidKey {
            needsAPIKey = true
            keyNotice = Self.rejectedKeyNotice
        }
    }

    private func openTurnIndex(_ turnID: Int) -> Int? {
        guard let index = turns.firstIndex(where: { $0.id == turnID }) else { return nil }
        switch turns[index].state {
        case .waiting, .streaming:
            return index
        default:
            return nil
        }
    }

    private func clearTask(_ generation: Int) {
        if generation == streamGeneration {
            streamTask = nil
        }
    }

    private func cancelStream() {
        streamTask?.cancel()
        streamTask = nil
        streamGeneration += 1
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
