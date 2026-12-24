import AppKit
import MaceyCore
import SwiftUI

/// Shows a hotkey; a click starts recording the next one typed.
struct HotKeyRecorder: NSViewRepresentable {
    let label: String?
    let isRecording: Bool
    let onBegin: @MainActor () -> Void
    let onRecord: @MainActor (HotKey) -> Void
    let onCancel: @MainActor () -> Void
    let onClear: @MainActor () -> Void

    func makeNSView(context: Context) -> HotKeyRecorderButton {
        let button = HotKeyRecorderButton()
        button.bezelStyle = .rounded
        button.setButtonType(.momentaryPushIn)
        button.target = button
        button.action = #selector(HotKeyRecorderButton.begin(_:))
        update(button)
        return button
    }

    func updateNSView(_ button: HotKeyRecorderButton, context: Context) {
        update(button)
        button.focusIfRecording()
    }

    private func update(_ button: HotKeyRecorderButton) {
        button.isRecording = isRecording
        button.onBegin = onBegin
        button.onRecord = onRecord
        button.onCancel = onCancel
        button.onClear = onClear
        let title = isRecording ? "Type a hotkey" : label ?? "Record Hotkey"
        if button.title != title {
            button.title = title
        }
    }
}

/// The control behind `HotKeyRecorder`. Takes every key press in its window while recording.
final class HotKeyRecorderButton: NSButton {
    private static let escapeKeyCode: UInt16 = 53
    private static let deleteKeyCodes: Set<UInt16> = [51, 117]

    var isRecording = false
    var onBegin: (@MainActor () -> Void)?
    var onRecord: (@MainActor (HotKey) -> Void)?
    var onCancel: (@MainActor () -> Void)?
    var onClear: (@MainActor () -> Void)?

    override var acceptsFirstResponder: Bool { true }

    @objc func begin(_ sender: Any?) {
        onBegin?()
        window?.makeFirstResponder(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        focusIfRecording()
    }

    /// Takes the keyboard when recording was started by the model rather than by a click.
    func focusIfRecording() {
        guard isRecording, let window, window.firstResponder !== self else { return }
        window.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else {
            super.keyDown(with: event)
            return
        }
        capture(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        capture(event)
        return true
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            onCancel?()
        }
        return resigned
    }

    private func capture(_ event: NSEvent) {
        let modifiers = Self.modifiers(event.modifierFlags)
        if modifiers.isEmpty, event.keyCode == Self.escapeKeyCode {
            onCancel?()
        } else if modifiers.isEmpty, Self.deleteKeyCodes.contains(event.keyCode) {
            onClear?()
        } else if let hotKey = HotKey.recorded(
            keyCode: event.keyCode,
            characters: event.characters(byApplyingModifiers: []),
            modifiers: modifiers
        ) {
            onRecord?(hotKey)
        }
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> HotKey.Modifiers {
        var modifiers: HotKey.Modifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        return modifiers
    }
}
