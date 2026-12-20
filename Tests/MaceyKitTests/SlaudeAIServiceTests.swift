import Anthropic
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

/// Keeps the last request a `MockTransport` saw.
final class RequestRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: HTTPRequest?

    var request: HTTPRequest? { lock.withLock { stored } }

    func record(_ request: HTTPRequest) {
        lock.withLock { stored = request }
    }
}

struct SlaudeAIServiceTests {
    private let request = AIRequest(
        model: "claude-opus-5-5",
        system: AskAI.systemPrompt,
        messages: [AIMessage(role: .user, text: "hi")],
        maxTokens: AskAI.maxTokens
    )

    private static func sse(_ events: [(String, String)]) -> String {
        events.map { "event: \($0.0)\ndata: \($0.1)\n\n" }.joined()
    }

    private static let body = sse([
        ("message_start", #"{"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant","model":"claude-opus-5-5","content":[],"stop_reason":null,"stop_sequence":null,"usage":{"input_tokens":5,"output_tokens":1}}}"#),
        ("content_block_start", #"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#),
        ("content_block_delta", #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel"}}"#),
        ("content_block_delta", #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lo"}}"#),
        ("content_block_stop", #"{"type":"content_block_stop","index":0}"#),
        ("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":3}}"#),
        ("message_stop", #"{"type":"message_stop"}"#),
    ])

    @Test func streamsTextAndStopReason() async throws {
        let recorder = RequestRecorder()
        let service = SlaudeAIService(transport: MockTransport { request in
            recorder.record(request)
            return HTTPResponse(
                statusCode: 200,
                headers: ["content-type": "text/event-stream"],
                body: Data(Self.body.utf8),
                request: request
            )
        })

        var events: [AIStreamEvent] = []
        for try await event in service.stream(request, apiKey: "test-key") {
            events.append(event)
        }

        #expect(events == [.text("Hel"), .text("lo"), .finished(.endTurn)])
        let sent = try #require(recorder.request)
        #expect(sent.url.path.hasSuffix("/v1/messages"))
        #expect(sent.headers["Authorization"] == "Bearer test-key")
        let json = try #require(sent.jsonBody)
        #expect(json["model"]?.stringValue == "claude-opus-5-5")
        #expect(json["max_tokens"] != nil)
        #expect(json["stream"] == .bool(true))
        #expect(json["system"] != nil)
        #expect(json["messages"] != nil)
        #expect(json["output_config"]?["effort"]?.stringValue == "low")
        #expect(json["thinking"] == nil)
        #expect(json["temperature"] == nil)
    }

    @Test func rejectedKeyIsInvalidKey() async {
        let service = SlaudeAIService(transport: MockTransport { request in
            HTTPResponse.json(
                ["type": "error", "error": ["type": "authentication_error", "message": "invalid x-api-key"]],
                status: 401,
                for: request
            )
        })

        await #expect(throws: AIError.invalidKey) {
            for try await _ in service.stream(request, apiKey: "bad-key") {}
        }
    }
}
