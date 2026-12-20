import MaceyCore
import SwiftUI

/// One answer as text paragraphs and code blocks. While streaming, an accent cursor follows the last text.
struct AnswerView: View {
    let screen: AskAIScreenModel
    let answer: String
    let streaming: Bool

    var body: some View {
        let segments = AskAI.segments(answer)
        VStack(alignment: .leading, spacing: Theme.aiAnswerGap) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                let isLast = index == segments.count - 1
                switch segment {
                case .text(let text):
                    textView(text, cursor: streaming && isLast)
                case .code(let language, let code):
                    CodeBlockView(screen: screen, language: language, code: code)
                    if streaming && isLast {
                        cursor
                    }
                }
            }
            if streaming && segments.isEmpty {
                cursor
            }
        }
    }

    private var cursor: Text {
        Text("\u{258D}").foregroundColor(Theme.accent)
    }

    private func textView(_ text: String, cursor showCursor: Bool) -> some View {
        var body = Text(Self.attributed(text))
        if showCursor {
            body = body + Text(" ") + cursor
        }
        return body
            .font(.system(size: Theme.aiAnswerFontSize))
            .lineSpacing(Theme.aiAnswerLineHeight - 17)
            .foregroundStyle(Theme.primaryText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// The design's code block: language header with a Copy button over monospaced code.
private struct CodeBlockView: View {
    let screen: AskAIScreenModel
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(language ?? "Code")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
                Button {
                    screen.copy(code)
                    copied = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .semibold))
                        Text(copied ? "Copied" : "Copy")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(Theme.primaryText)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Theme.panelFill))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Theme.chipBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(height: Theme.aiCodeHeaderHeight)
            .background(Theme.aiCodeHeaderFill)
            Rectangle().fill(Theme.aiCodeBorder).frame(height: 1)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: Theme.aiCodeFontSize, design: .monospaced))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.primaryText)
                    .fixedSize()
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.aiCodeFill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.aiCodeRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.aiCodeRadius)
                .strokeBorder(Theme.aiCodeBorder, lineWidth: 1)
        )
    }
}
