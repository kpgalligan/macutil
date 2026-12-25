import AppKit
import MaceyCore
import SwiftUI

/// Body of the snippet editor: keyword and folder fields, the problem row, the body editor and a hint.
/// The name is typed in the search field.
struct SnippetEditorView: View {
    let model: LauncherModel
    let editor: SnippetEditorModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                field(
                    label: "Keyword",
                    text: editor.keyword,
                    placeholder: ";sig",
                    focus: .keyword,
                    onChange: { editor.keyword = $0 }
                )
                field(
                    label: "Folder",
                    text: editor.folder,
                    placeholder: Snippet.defaultFolder,
                    focus: .folder,
                    onChange: { editor.folder = $0 }
                )
            }
            .padding(.horizontal, 18)
            .frame(height: Theme.snippetEditorFieldRowHeight)
            Rectangle().fill(Theme.divider).frame(height: 1)
            if let problem = editor.problem {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.system(size: 12))
                    Text(problem)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
                .font(.system(size: Theme.aiNoticeFontSize))
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 18)
                .frame(height: Theme.clipNoticeHeight)
            }
            let warnings = SnippetTemplate.unresolvedPlaceholders(in: editor.body)
            if !warnings.isEmpty {
                ScrollView {
                    Text("These placeholders stay as literal text.\n" + warnings.joined(separator: "\n"))
                        .font(.system(size: Theme.snippetCaptionFontSize))
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(height: 58)
                .padding(.horizontal, 18)
            }
            SnippetBodyEditor(
                model: model,
                text: editor.body,
                wantsFocus: !model.actionsVisible && editor.focus == .body,
                onChange: { editor.body = $0 }
            )
            .padding(.vertical, Theme.snippetBoxPaddingVertical)
            .padding(.horizontal, Theme.snippetBoxPaddingHorizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.snippetBoxRadius).fill(Theme.raisedSurface))
            .clipShape(RoundedRectangle(cornerRadius: Theme.snippetBoxRadius))
            .padding(.top, editor.problem == nil ? Theme.snippetPreviewPadding : 0)
            .padding(.horizontal, Theme.snippetPreviewPadding)
            Text("{date}, {clipboard} and {cursor} are filled in when the snippet expands. Return adds a line, Cmd S saves.")
                .font(.system(size: Theme.snippetCaptionFontSize))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Theme.snippetCaptionHeight)
                .padding(.top, 8)
                .padding(.horizontal, Theme.snippetPreviewPadding)
                .padding(.bottom, 12)
        }
        .frame(height: Theme.snippetBodyHeight)
    }

    private func field(
        label: String,
        text: String,
        placeholder: String,
        focus: SnippetEditorFocus,
        onChange: @escaping @MainActor (String) -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: Theme.snippetDetailFontSize))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
            AuxTextField(
                model: model,
                text: text,
                placeholder: placeholder,
                fontSize: Theme.snippetDetailFontSize,
                wantsFocus: !model.actionsVisible && editor.focus == focus,
                onChange: onChange,
                onSubmit: { model.performPrimary() }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 28)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A plain-text, multi-line editor for the snippet body. Return and arrow keys are the text view's
/// own unless the action list is open; Tab, Shift-Tab and Esc go to `LauncherModel`.
struct SnippetBodyEditor: NSViewRepresentable {
    let model: LauncherModel
    let text: String
    let wantsFocus: Bool
    let onChange: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        if let textView = scrollView.documentView as? NSTextView {
            let font = NSFont.monospacedSystemFont(ofSize: Theme.snippetMonoFontSize, weight: .regular)
            let color = NSColor(hex: "#f2f2f3")
            textView.isRichText = false
            textView.importsGraphics = false
            textView.usesFontPanel = false
            textView.font = font
            textView.textColor = color
            textView.insertionPointColor = color
            textView.typingAttributes = [.font: font, .foregroundColor: color]
            textView.drawsBackground = false
            textView.allowsUndo = true
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isContinuousSpellCheckingEnabled = false
            textView.isGrammarCheckingEnabled = false
            textView.textContainerInset = .zero
            textView.textContainer?.lineFragmentPadding = 0
            textView.string = text
            textView.delegate = context.coordinator
        }
        context.coordinator.wantsFocus = wantsFocus
        if wantsFocus {
            if let editor = scrollView.documentView { model.focusAuxiliaryEditor(editor) }
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.model = model
        context.coordinator.onChange = onChange
        if let textView = scrollView.documentView as? NSTextView, textView.string != text {
            textView.string = text
        }
        if wantsFocus, !context.coordinator.wantsFocus {
            if let editor = scrollView.documentView { model.focusAuxiliaryEditor(editor) }
        }
        context.coordinator.wantsFocus = wantsFocus
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var model: LauncherModel
        var onChange: @MainActor (String) -> Void
        var wantsFocus = false

        init(model: LauncherModel, onChange: @escaping @MainActor (String) -> Void) {
            self.model = model
            self.onChange = onChange
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            onChange(textView.string)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
                model.handleTab()
            case #selector(NSResponder.cancelOperation(_:)):
                model.escape()
            case #selector(NSResponder.moveUp(_:)) where model.actionsVisible:
                model.moveSelection(by: -1)
            case #selector(NSResponder.moveDown(_:)) where model.actionsVisible:
                model.moveSelection(by: 1)
            case #selector(NSResponder.insertNewline(_:)) where model.actionsVisible:
                model.performPrimary()
            default:
                return false
            }
            return true
        }
    }
}
