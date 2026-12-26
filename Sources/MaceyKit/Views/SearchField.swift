import AppKit
import MaceyCore
import SwiftUI

/// The text field the launcher types into. Cmd K toggles the action list and Cmd Return performs the
/// alternate action from anywhere in the panel.
final class LauncherTextField: NSTextField {
    var onToggleActions: (() -> Void)?
    var onAlternate: (() -> Void)?
    /// Gets a single letter pressed with exactly Command; returns whether it was handled.
    var onShortcut: ((String) -> Bool)?
    var wantsFocus = true

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "k" {
            onToggleActions?()
            return true
        }
        if modifiers == .command, event.keyCode == 36 || event.keyCode == 76 {
            onAlternate?()
            return true
        }
        if modifiers == .command,
           let key = event.charactersIgnoringModifiers?.lowercased(),
           key.count == 1,
           key.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) }),
           onShortcut?(key) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsFocus {
            window?.makeFirstResponder(self)
        }
    }
}

/// Wraps `LauncherTextField`. Key commands go to `LauncherModel` only, never to a screen model.
struct SearchTextField: NSViewRepresentable {
    let model: LauncherModel
    let text: String
    let placeholder: String
    let wantsFocus: Bool
    let screenDepth: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> LauncherTextField {
        let field = LauncherTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isBezeled = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.cell?.allowsUndo = true
        field.font = .systemFont(ofSize: Theme.searchFontSize)
        field.textColor = NSColor(hex: "#f2f2f3")
        field.delegate = context.coordinator
        field.stringValue = text
        field.placeholderAttributedString = placeholderString(placeholder)
        field.onToggleActions = { [weak coordinator = context.coordinator] in
            coordinator?.toggleActions()
        }
        field.onAlternate = { [weak coordinator = context.coordinator] in
            coordinator?.model.performAlternate()
        }
        field.onShortcut = { [weak coordinator = context.coordinator] key in
            coordinator?.model.performShortcut(key) ?? false
        }
        field.wantsFocus = wantsFocus
        context.coordinator.wantsFocus = wantsFocus
        context.coordinator.screenDepth = screenDepth
        return field
    }

    func updateNSView(_ field: LauncherTextField, context: Context) {
        context.coordinator.model = model
        if field.stringValue != text {
            field.stringValue = text
            field.currentEditor()?.selectedRange = NSRange(location: text.utf16.count, length: 0)
        }
        if field.placeholderAttributedString?.string != placeholder {
            field.placeholderAttributedString = placeholderString(placeholder)
        }
        field.wantsFocus = wantsFocus
        if wantsFocus, !context.coordinator.wantsFocus || screenDepth != context.coordinator.screenDepth {
            DispatchQueue.main.async { [weak field] in
                guard let field, field.wantsFocus, field.currentEditor() == nil else { return }
                field.window?.makeFirstResponder(field)
            }
        }
        context.coordinator.wantsFocus = wantsFocus
        context.coordinator.screenDepth = screenDepth
    }

    private func placeholderString(_ text: String) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .foregroundColor: NSColor(hex: Theme.placeholderHex),
                .font: NSFont.systemFont(ofSize: Theme.searchFontSize),
            ]
        )
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var model: LauncherModel
        var wantsFocus = false
        var screenDepth = 0

        init(model: LauncherModel) {
            self.model = model
        }

        func toggleActions() {
            model.actionsVisible.toggle()
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            model.inputText = field.stringValue
        }

        func handleNewline(event: NSEvent?) -> Bool {
            if model.topScreenID == .scriptInput, let event, event.type == .keyDown, event.isARepeat {
                return true
            }
            model.performPrimary()
            return true
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)):
                model.moveSelection(by: -1)
            case #selector(NSResponder.moveDown(_:)):
                model.moveSelection(by: 1)
            case #selector(NSResponder.insertNewline(_:)):
                return handleNewline(event: NSApp.currentEvent)
            case #selector(NSResponder.cancelOperation(_:)):
                model.escape()
            case #selector(NSResponder.insertTab(_:)):
                model.handleTab()
            case #selector(NSResponder.insertBacktab(_:)) where model.topScreenID == .directoryBrowser:
                model.handleBackTab()
            default:
                return false
            }
            return true
        }
    }
}

/// The 56pt bar: search glyph, pushed-screen chip (or the Ask AI chip), field and back hint
/// (or the `Tab for AI` hint on the root).
struct SearchBar: View {
    let model: LauncherModel

    var body: some View {
        let pushed = model.stack.count > 1
        let askScreen = model.top as? AskAIScreenModel
        HStack(spacing: 12) {
            if askScreen != nil {
                HStack(spacing: 6) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 14, weight: .semibold))
                    Text(model.top.title)
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.leading, 8)
                .padding(.trailing, 10)
                .frame(height: Theme.aiChipHeight)
                .background(RoundedRectangle(cornerRadius: Theme.aiChipRadius).fill(Theme.aiTint))
                .fixedSize()
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.secondaryText)
            }
            if pushed, askScreen == nil {
                Text(model.top.title)
                    .font(.system(size: Theme.chipFontSize, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Theme.chipBorder, lineWidth: 1)
                    )
                    .fixedSize()
            }
            SearchTextField(
                model: model,
                text: model.inputText,
                placeholder: model.actionsVisible ? "Search Actions" : model.top.placeholder,
                wantsFocus: searchFieldWantsFocus,
                screenDepth: model.stack.count
            )
                .frame(maxWidth: .infinity)
                .frame(height: 44)
            if pushed || model.actionsVisible || model.previewURL != nil {
                Text("Esc to go back")
                    .font(.system(size: Theme.chipFontSize))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize()
            } else {
                Text("Tab for AI")
                    .font(.system(size: Theme.chipFontSize))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Theme.chipBorder, lineWidth: 1)
                    )
                    .fixedSize()
            }
        }
        .padding(.horizontal, Theme.searchBarPadding)
        .frame(height: Theme.searchBarHeight)
    }

    private var searchFieldWantsFocus: Bool {
        if model.actionsVisible { return true }
        if let askScreen = model.top as? AskAIScreenModel {
            return askScreen.focus == .question
        }
        if let editor = model.top as? SnippetEditorModel {
            return editor.focus == .name
        }
        return true
    }
}
