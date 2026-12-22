import AppKit
import MaceyCore
import SwiftUI

/// Borderless, non-activating floating panel that can take key focus and hides when it loses it.
final class LauncherPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        appearance = NSAppearance(named: .darkAqua)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}

/// Owns the panel and its SwiftUI content; places it on the screen under the pointer.
@MainActor
public final class PanelController {
    private let model: LauncherModel
    private let panel: LauncherPanel
    private var contentHeight: CGFloat = Theme.searchBarHeight + Theme.footerHeight + 2
    /// The visible frame of the screen the panel was last shown on.
    private var visibleFrame: NSRect?

    public init(model: LauncherModel) {
        self.model = model
        panel = LauncherPanel(
            contentRect: NSRect(x: 0, y: 0, width: Theme.panelWidth, height: Theme.searchBarHeight + Theme.footerHeight + 2)
        )

        let hostingView = NSHostingView(
            rootView: LauncherRootView(model: model, onHeightChange: { [weak self] height in
                self?.applyHeight(height)
            })
        )
        hostingView.sizingOptions = []
        panel.contentView = hostingView

        panel.onResignKey = { [weak self] in self?.hide() }
        model.onDismiss = { [weak self] in self?.hide() }
    }

    public func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Hides the panel when it already shows `screen`, else shows it there.
    public func toggle(screen: ScreenID) {
        if panel.isVisible, model.topScreenID == screen {
            hide()
        } else {
            show(screen: screen)
        }
    }

    /// Shows the panel on the root, or on `screen`; also moves an already visible panel there.
    public func show(screen: ScreenID? = nil) {
        model.prepareForShow(opening: screen)

        let mouse = NSEvent.mouseLocation
        let display = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let visible = display?.visibleFrame {
            visibleFrame = visible
            panel.setFrame(Self.frame(in: visible, height: contentHeight), display: true)
        }
        panel.makeKeyAndOrderFront(nil)
        focusSearchField()
    }

    public func hide() {
        guard panel.isVisible else { return }
        model.actionsVisible = false
        panel.orderOut(nil)
        model.panelDidHide()
    }

    private func applyHeight(_ height: CGFloat) {
        guard height > 0 else { return }
        contentHeight = height
        if let visibleFrame {
            let target = Self.frame(in: visibleFrame, height: height)
            guard target != panel.frame else { return }
            panel.setFrame(target, display: true)
            panel.invalidateShadow()
            return
        }
        var frame = panel.frame
        guard abs(frame.height - height) > 0.5 else { return }
        let top = frame.maxY
        frame.size.height = height
        frame.origin.y = top - height
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Panel frame for `height`: centred, its top a quarter down `visible`, kept inside `visible`
    /// (the top wins when the panel is taller than `visible`).
    nonisolated static func frame(in visible: NSRect, height: CGFloat) -> NSRect {
        var y = visible.maxY - visible.height / 4 - height
        if y < visible.minY {
            y = visible.minY
        }
        if y + height > visible.maxY {
            y = visible.maxY - height
        }
        return NSRect(x: visible.midX - Theme.panelWidth / 2, y: y, width: Theme.panelWidth, height: height)
    }

    private func focusSearchField() {
        guard let field = findField(in: panel.contentView) else { return }
        panel.makeFirstResponder(field)
    }

    private func findField(in view: NSView?) -> LauncherTextField? {
        guard let view else { return nil }
        if let field = view as? LauncherTextField { return field }
        for subview in view.subviews {
            if let field = findField(in: subview) { return field }
        }
        return nil
    }
}
