import Anthropic
import Foundation
import MaceyCore

/// Streams answers from the Messages API through Slaude. One client per request; the key is
/// passed in and never read from the environment or a profile.
public struct SlaudeAIService: AIStreaming {
    private let transport: (any HTTPTransport)?

    /// `transport` nil means Slaude's `URLSessionTransport`.
    public init(transport: (any HTTPTransport)? = nil) {
        self.transport = transport
    }

    public func stream(_ request: AIRequest, apiKey: String) -> AsyncThrowingStream<AIStreamEvent, any Error> {
        let transport = self.transport
        return AsyncThrowingStream { continuation in
            let task = Task {
                await Self.run(request, apiKey: apiKey, transport: transport, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func run(
        _ request: AIRequest,
        apiKey: String,
        transport: (any HTTPTransport)?,
        continuation: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation
    ) async {
        let client: Anthropic
        do {
            client = try Anthropic(apiKey: apiKey, transport: transport, environment: [:])
        } catch {
            finish(continuation, error: error)
            return
        }

        do {
            let params: [MessageParam] = request.messages.map { message in
                switch message.role {
                case .user:
                    return .user(UserMessageParam(content: .string(message.text)))
                case .assistant:
                    return .assistant(AssistantMessageParam(content: .string(message.text)))
                }
            }
            let stream = try await client.messages.stream(
                maxTokens: request.maxTokens,
                messages: params,
                model: ModelParam(rawValue: request.model),
                outputConfig: OutputConfigParam(effort: OutputConfigParam.Effort.low),
                system: .string(request.system)
            )
            for try await event in stream {
                if case .text(let textEvent) = event {
                    continuation.yield(.text(textEvent.text))
                }
            }
            let reason = stream.currentMessageSnapshot?.message.stopReason
            await client.close()
            continuation.yield(.finished(stopReason(reason)))
            continuation.finish()
        } catch {
            await client.close()
            finish(continuation, error: error)
        }
    }

    private static func finish(_ continuation: AsyncThrowingStream<AIStreamEvent, any Error>.Continuation, error: any Error) {
        if let mapped = aiError(error) {
            continuation.finish(throwing: mapped)
        } else {
            continuation.finish()
        }
    }

    static func stopReason(_ reason: StopReason?) -> AIStopReason {
        switch reason {
        case nil, .endTurn?:
            return .endTurn
        case .maxTokens?:
            return .maxTokens
        case .refusal?:
            return .refusal
        case let other?:
            return .other(other.rawValue)
        }
    }

    /// The `AIError` for a Slaude error; nil for cancellation, which finishes quietly.
    static func aiError(_ error: any Error) -> AIError? {
        switch error {
        case is CancellationError:
            return nil
        case is AuthenticationError:
            return .invalidKey
        case is RateLimitError:
            return .rateLimited
        case is OverloadedError:
            return .overloaded
        case let status as APIStatusError:
            return .api(status: status.statusCode, message: status.errorMessage ?? "")
        case is StreamEndedEarlyError:
            return .cutShort
        case is APIConnectionError:
            return .network
        default:
            return .other(String(describing: error))
        }
    }
}
