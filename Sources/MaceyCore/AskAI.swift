import Foundation

public struct AIModel: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public enum AIModelCatalog {
    public static let all: [AIModel] = [
        AIModel(id: "claude-opus-5-6", name: "Claude Opus 5.6"),
        AIModel(id: "claude-fable-5-2", name: "Claude Fable 5.2"),
        AIModel(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6"),
        AIModel(id: "claude-haiku-5-5", name: "Claude Haiku 5.5"),
        AIModel(id: "claude-opus-5-5", name: "Claude Opus 5.5"),
        AIModel(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5"),
    ]

    public static let defaultID = "claude-opus-5-6"

    /// The model with `id`; an unknown id gives the default model.
    public static func model(id: String) -> AIModel {
        all.first { $0.id == id } ?? all.first { $0.id == defaultID }!
    }
}

public enum AITurnState: Hashable, Sendable {
    case waiting
    case streaming
    case complete
    case stopped
    case failed(String)
}

public struct AITurn: Hashable, Sendable, Identifiable {
    public let id: Int
    public let question: String
    public var answer: String
    public var state: AITurnState

    public init(id: Int, question: String, answer: String, state: AITurnState) {
        self.id = id
        self.question = question
        self.answer = answer
        self.state = state
    }
}

public enum AIRole: String, Sendable {
    case user
    case assistant
}

public struct AIMessage: Hashable, Sendable {
    public let role: AIRole
    public let text: String

    public init(role: AIRole, text: String) {
        self.role = role
        self.text = text
    }
}

public struct AIRequest: Hashable, Sendable {
    public let model: String
    public let system: String
    public let messages: [AIMessage]
    public let maxTokens: Int

    public init(model: String, system: String, messages: [AIMessage], maxTokens: Int) {
        self.model = model
        self.system = system
        self.messages = messages
        self.maxTokens = maxTokens
    }
}

public enum AIStopReason: Hashable, Sendable {
    case endTurn
    case maxTokens
    case refusal
    case other(String)
}

public enum AIStreamEvent: Hashable, Sendable {
    case text(String)
    case finished(AIStopReason)
}

public enum AIError: Error, Hashable, Sendable {
    case invalidKey
    case rateLimited
    case overloaded
    case network
    case cutShort
    case api(status: Int, message: String)
    case other(String)

    public var userMessage: String {
        switch self {
        case .invalidKey:
            return "The API key was rejected."
        case .rateLimited:
            return "Rate limit reached. Try again in a moment."
        case .overloaded:
            return "Claude is overloaded right now. Try again in a moment."
        case .network:
            return "Could not reach api.anthropic.com. Check your connection."
        case .cutShort:
            return "The answer was cut short."
        case .api(let status, let message):
            return message.isEmpty ? "Request failed (\(status))." : message
        case .other(let message):
            return message
        }
    }
}

/// Streams one answer. Implementations finish the stream with `.finished` or throw an `AIError`.
public protocol AIStreaming: Sendable {
    func stream(_ request: AIRequest, apiKey: String) -> AsyncThrowingStream<AIStreamEvent, any Error>
}

public enum AnswerSegment: Hashable, Sendable {
    case text(String)
    case code(language: String?, code: String)
}

public enum AskAI {
    public static let systemPrompt = "You are the quick-answer assistant inside Cut and Run, a macOS launcher. Answer directly and briefly, in a few short paragraphs at most. Put code, commands and regular expressions in fenced code blocks with a language tag. Do not use headings or tables."

    public static let maxTokens = 8192

    private static let chatTextLimit = 4000

    /// Earlier complete turns with a non-empty answer as user and assistant messages, then `question`.
    public static func messages(history: [AITurn], question: String) -> [AIMessage] {
        var messages: [AIMessage] = []
        for turn in history where turn.state == .complete && !turn.answer.isEmpty {
            messages.append(AIMessage(role: .user, text: turn.question))
            messages.append(AIMessage(role: .assistant, text: turn.answer))
        }
        messages.append(AIMessage(role: .user, text: question))
        return messages
    }

    /// Splits an answer into text and fenced code. A fence is any line whose first non-whitespace
    /// characters are three backticks; an unterminated fence runs to the end as code.
    public static func segments(_ answer: String) -> [AnswerSegment] {
        var segments: [AnswerSegment] = []
        var textLines: [Substring] = []
        var codeLines: [Substring] = []
        var inCode = false
        var indent = 0
        var language: String?

        func flushText() {
            let text = textLines.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments.append(.text(text))
            }
            textLines = []
        }

        func flushCode() {
            segments.append(.code(language: language, code: codeLines.joined(separator: "\n")))
            codeLines = []
        }

        for line in answer.split(separator: "\n", omittingEmptySubsequences: false) {
            let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
            let rest = line.dropFirst(leading.count)
            let isFence = rest.hasPrefix("```")
            if inCode {
                if isFence {
                    flushCode()
                    inCode = false
                } else {
                    var stripped = line[...]
                    var removed = 0
                    while removed < indent, let first = stripped.first, first == " " || first == "\t" {
                        stripped = stripped.dropFirst()
                        removed += 1
                    }
                    codeLines.append(stripped)
                }
            } else if isFence {
                flushText()
                inCode = true
                indent = leading.count
                let info = rest.drop(while: { $0 == "`" }).trimmingCharacters(in: .whitespaces)
                language = info.isEmpty ? nil : info
            } else {
                textLines.append(line)
            }
        }

        if inCode {
            if codeLines.last?.isEmpty == true {
                codeLines.removeLast()
            }
            flushCode()
        } else {
            flushText()
        }
        return segments
    }

    /// A claude.ai link that starts a chat with this conversation, nil when there are no turns.
    public static func chatURL(turns: [AITurn]) -> URL? {
        guard let first = turns.first else { return nil }
        let complete = turns.filter { $0.state == .complete }
        let text: String
        if complete.isEmpty {
            text = first.question
        } else {
            text = complete
                .flatMap { ["You: \($0.question)", "Claude: \($0.answer)"] }
                .joined(separator: "\n\n")
        }
        let cut = String(text.prefix(chatTextLimit))
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        let encoded = cut.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return URL(string: "https://claude.ai/new?q=\(encoded)")
    }
}
