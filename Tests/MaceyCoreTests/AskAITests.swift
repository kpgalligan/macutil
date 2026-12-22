import Foundation
import MaceyCore
import Testing

struct AskAITests {
    // MARK: Segments

    @Test func plainTextIsOneSegment() {
        #expect(AskAI.segments("Hello **there**.\nSecond line.") == [.text("Hello **there**.\nSecond line.")])
    }

    @Test func textCodeText() {
        let answer = "Use this:\n```swift\nlet a = 1\nlet b = 2\n```\nThat is all."
        #expect(AskAI.segments(answer) == [
            .text("Use this:"),
            .code(language: "swift", code: "let a = 1\nlet b = 2"),
            .text("That is all."),
        ])
    }

    @Test func unterminatedFenceRunsToEnd() {
        let answer = "Start\n```bash\necho hi\nls"
        #expect(AskAI.segments(answer) == [
            .text("Start"),
            .code(language: "bash", code: "echo hi\nls"),
        ])
    }

    @Test func fenceWithoutLanguage() {
        let answer = "```\n^([01]\\d|2[0-3])$\n```"
        #expect(AskAI.segments(answer) == [.code(language: nil, code: "^([01]\\d|2[0-3])$")])
    }

    @Test func indentedFenceUnderListItem() {
        let answer = "1. Install it:\n   ```bash\n   brew install ripgrep\n   ```\n2. Run it"
        let segments = AskAI.segments(answer)
        #expect(segments.count == 3)
        #expect(segments[1] == .code(language: "bash", code: "brew install ripgrep"))
    }

    @Test func indentedFenceKeepsExtraIndent() {
        let answer = "   ```python\n   if x:\n     y()\n   ```"
        #expect(AskAI.segments(answer) == [.code(language: "python", code: "if x:\n  y()")])
    }

    // MARK: Messages

    @Test func messagesSkipStoppedFailedAndEmptyTurns() {
        let history = [
            AITurn(id: 0, question: "one", answer: "first", state: .complete),
            AITurn(id: 1, question: "two", answer: "partial", state: .stopped),
            AITurn(id: 2, question: "three", answer: "", state: .failed("nope")),
            AITurn(id: 3, question: "four", answer: "", state: .complete),
            AITurn(id: 4, question: "five", answer: "fifth", state: .complete),
        ]
        #expect(AskAI.messages(history: history, question: "six") == [
            AIMessage(role: .user, text: "one"),
            AIMessage(role: .assistant, text: "first"),
            AIMessage(role: .user, text: "five"),
            AIMessage(role: .assistant, text: "fifth"),
            AIMessage(role: .user, text: "six"),
        ])
    }

    // MARK: Chat URL

    @Test func chatURLIsNilWithoutTurns() {
        #expect(AskAI.chatURL(turns: []) == nil)
    }

    @Test func chatURLUsesFirstQuestionWhenNothingIsComplete() {
        let turns = [AITurn(id: 0, question: "a b&c", answer: "par", state: .streaming)]
        #expect(AskAI.chatURL(turns: turns)?.absoluteString == "https://claude.ai/new?q=a%20b%26c")
    }

    @Test func chatURLJoinsCompleteTurnsAndTruncates() throws {
        let short = [
            AITurn(id: 0, question: "q1", answer: "a1", state: .complete),
            AITurn(id: 1, question: "q2", answer: "x", state: .stopped),
        ]
        let url = try #require(AskAI.chatURL(turns: short))
        let text = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        #expect(text == "You: q1\n\nClaude: a1")

        let long = [AITurn(id: 0, question: "q", answer: String(repeating: "z", count: 5000), state: .complete)]
        let longURL = try #require(AskAI.chatURL(turns: long))
        let longText = try #require(URLComponents(url: longURL, resolvingAgainstBaseURL: false)?.queryItems?.first?.value)
        #expect(longText.count == 4000)
        #expect(longText.hasPrefix("You: q\n\nClaude: zzz"))
    }

    // MARK: Models

    @Test func unknownModelGivesDefault() {
        #expect(AIModelCatalog.model(id: "nope").id == AIModelCatalog.defaultID)
        #expect(AIModelCatalog.model(id: "claude-haiku-5-5").name == "Claude Haiku 5.5")
        #expect(AIModelCatalog.defaultID == "claude-opus-5-6")
        #expect(AIModelCatalog.all.map(\.id) == [
            "claude-opus-5-6", "claude-fable-5-2", "claude-sonnet-5-6", "claude-haiku-5-5",
            "claude-opus-5-5", "claude-sonnet-5-5",
        ])
    }

    // MARK: Root search with the full catalog

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let apps = [
        AppEntry(name: "Mail", url: URL(fileURLWithPath: "/System/Applications/Mail.app")),
        AppEntry(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app")),
    ]

    private func sections(_ content: RootContent) -> [ResultSection] {
        if case .sections(let sections) = content { return sections }
        Issue.record("expected sections, got \(content)")
        return []
    }

    private var search: RootSearch {
        RootSearch(apps: apps, commands: CommandCatalog.all, usage: UsageHistory())
    }

    @Test func aliasAIPutsAskAIFirst() {
        let result = sections(search.content(for: "ai", files: [], now: now))
        #expect(result.first?.results.first?.id == "macey.ask-ai")
    }

    @Test func commandsListAskAIBeforeSearchFiles() {
        let result = sections(search.content(for: "", files: [], now: now))
        let commands = result.first { $0.title == "Commands" }
        #expect(commands?.results.map(\.id) == ["macey.clipboard-history", "macey.snippets", "macey.ask-ai", "macey.window-management", "macey.file-search"])
    }

    @Test func fallbacksStartWithAskAI() {
        let result = sections(search.content(for: "zzqx", files: [], now: now))
        let fallbacks = result.last
        #expect(fallbacks?.results.map(\.id) == ["macey.ask-ai", "macey.file-search", "macey.web-search"])
        #expect(fallbacks?.results.first?.actions.first?.effect == .pushScreen(.askAI, query: "zzqx"))
    }
}
