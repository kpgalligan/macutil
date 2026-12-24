import Foundation
import MaceyCore

/// Fills in a snippet, puts it on the clipboard and has it typed into an app.
@MainActor
public final class SnippetInserter {
    private let clipboard: any ClipboardAccess
    private let typer: any SnippetTyping
    private let calendar: Calendar
    private let now: @MainActor () -> Date
    /// The clipboard's change count after Cut and Run's last snippet write, and the user's text before it.
    private var lastWrite: (changeCount: Int, userText: String)?

    public init(
        clipboard: any ClipboardAccess,
        typer: any SnippetTyping,
        calendar: Calendar = .current,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.clipboard = clipboard
        self.typer = typer
        self.calendar = calendar
        self.now = now
    }

    /// The filled-in text; reads the clipboard only when the body uses `{clipboard}`.
    public func expansion(of snippet: Snippet) -> SnippetExpansion {
        let userText = SnippetTemplate.uses(.clipboard, in: snippet.body) ? currentUserText() : ""
        return expand(snippet, userText: userText)
    }

    public func copy(_ snippet: Snippet) {
        _ = write(snippet)
    }

    public func insert(_ snippet: Snippet, into app: FrontApp?, deleting: Int) {
        let expansion = write(snippet)
        typer.insert(into: app, deleting: deleting, leftMoves: expansion.leftMoves)
    }

    // MARK: - Private

    private var rememberedUserText: String? {
        guard let lastWrite, lastWrite.changeCount == clipboard.changeCount else { return nil }
        return lastWrite.userText
    }

    private func currentUserText() -> String {
        rememberedUserText ?? clipboard.currentText() ?? ""
    }

    private func write(_ snippet: Snippet) -> SnippetExpansion {
        let userText: String
        if let remembered = rememberedUserText {
            userText = remembered
        } else if SnippetTemplate.uses(.clipboard, in: snippet.body) || clipboard.accessState == .allowed {
            userText = clipboard.currentText() ?? ""
        } else {
            userText = ""
        }
        let expansion = expand(snippet, userText: userText)
        clipboard.write(.text(expansion.text))
        lastWrite = (clipboard.changeCount, userText)
        return expansion
    }

    private func expand(_ snippet: Snippet, userText: String) -> SnippetExpansion {
        SnippetTemplate.expand(
            snippet.body,
            date: SnippetTemplate.dateString(now(), calendar: calendar),
            clipboard: userText
        )
    }
}
