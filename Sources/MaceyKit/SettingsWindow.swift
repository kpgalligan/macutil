import AppKit
import MaceyCore
import SwiftUI

/// Owns the Settings window, created on first `show(configuring:)` and kept when closed.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private var window: NSWindow?

    public init(model: SettingsModel) {
        self.model = model
        super.init()
    }

    /// Shows the window; with `action`, on that action's row, recording.
    public func show(configuring action: HotKeyAction? = nil) {
        model.reload()
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if let action {
            model.configure(action)
        }
    }

    public func windowDidBecomeKey(_ notification: Notification) {
        model.reload()
    }

    public func windowDidResignKey(_ notification: Notification) {
        model.cancelRecording()
    }

    public func windowWillClose(_ notification: Notification) {
        model.cancelRecording()
        model.cancelSnippetImport()
        model.cancelBackupRestore()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Cut and Run Settings"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.delegate = self
        window.center()
        return window
    }
}
