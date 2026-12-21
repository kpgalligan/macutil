import AppKit
import ApplicationServices
import Foundation
import MaceyCore

/// One window of one app. `token` is the system's window reference.
public struct WindowHandle: Hashable {
    public let pid: Int32
    public let token: AnyHashable

    public init(pid: Int32, token: AnyHashable) {
        self.pid = pid
        self.token = token
    }
}

/// Reads and moves other apps' windows. Rects are in Accessibility coordinates.
@MainActor
public protocol WindowAccessing: AnyObject {
    func focusedWindow(pid: Int32) -> WindowHandle?
    func frame(of window: WindowHandle) -> CGRect?
    func setFrame(_ frame: CGRect, of window: WindowHandle) -> Bool
    /// In `NSScreen.screens` order.
    func displays() -> [WindowDisplay]
}

/// Window access through the Accessibility API. Needs Accessibility trust.
@MainActor
public final class SystemWindowAccess: WindowAccessing {
    private static let enhancedUserInterface = "AXEnhancedUserInterface" as CFString

    public init() {}

    public func focusedWindow(pid: Int32) -> WindowHandle? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, attribute as CFString, &value) == .success,
                  let value,
                  CFGetTypeID(value) == AXUIElementGetTypeID()
            else { continue }
            let window = unsafeDowncast(value, to: AXUIElement.self)
            return WindowHandle(pid: pid, token: AnyHashable(window))
        }
        return nil
    }

    public func frame(of window: WindowHandle) -> CGRect? {
        guard let element = Self.element(window) else { return nil }
        guard let position = Self.point(of: element, attribute: kAXPositionAttribute),
              let size = Self.size(of: element, attribute: kAXSizeAttribute)
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    public func setFrame(_ frame: CGRect, of window: WindowHandle) -> Bool {
        guard let element = Self.element(window) else { return false }
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, 1)

        var enhanced: CFTypeRef?
        let wasEnhanced = AXUIElementCopyAttributeValue(app, Self.enhancedUserInterface, &enhanced) == .success
            && (enhanced as? Bool) == true
        if wasEnhanced {
            AXUIElementSetAttributeValue(app, Self.enhancedUserInterface, kCFBooleanFalse)
        }
        defer {
            if wasEnhanced {
                AXUIElementSetAttributeValue(app, Self.enhancedUserInterface, kCFBooleanTrue)
            }
        }

        var origin = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin),
              let dimensions = AXValueCreate(.cgSize, &size)
        else { return false }
        _ = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        let sizeStatus = AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
        let positionStatus = AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
        return sizeStatus == .success && positionStatus == .success
    }

    public func displays() -> [WindowDisplay] {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return [] }
        return screens.map { screen in
            WindowDisplay(
                name: screen.localizedName,
                frame: WindowGeometry.flipped(screen.frame, primaryHeight: primaryHeight),
                visibleFrame: WindowGeometry.flipped(screen.visibleFrame, primaryHeight: primaryHeight)
            )
        }
    }

    private static func element(_ window: WindowHandle) -> AXUIElement? {
        let base = window.token.base as AnyObject
        guard CFGetTypeID(base) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(base, to: AXUIElement.self)
    }

    private static func axValue(of element: AXUIElement, attribute: String) -> AXValue? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success,
              let raw,
              CFGetTypeID(raw) == AXValueGetTypeID()
        else { return nil }
        return unsafeDowncast(raw, to: AXValue.self)
    }

    private static func point(of element: AXUIElement, attribute: String) -> CGPoint? {
        guard let value = axValue(of: element, attribute: attribute) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }

    private static func size(of element: AXUIElement, attribute: String) -> CGSize? {
        guard let value = axValue(of: element, attribute: attribute) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value, .cgSize, &size) ? size : nil
    }
}

public enum WindowLayoutOutcome: Hashable, Sendable {
    case applied
    case needsPermission
    case noApp
    case noWindow
    case noTargetDisplay
    case nothingToRestore
    case failed
}

/// Applies layouts to an app's focused window and remembers each window's frame before its last layout.
@MainActor
public final class WindowManager {
    public static let restoreLimit = 50

    private let access: any WindowAccessing
    private let permission: any AccessibilityPermission
    private let alert: @MainActor () -> Void
    /// Oldest first; at most one entry per window.
    private var saved: [(window: WindowHandle, frame: CGRect)] = []

    public init(
        access: any WindowAccessing,
        permission: any AccessibilityPermission,
        alert: @escaping @MainActor () -> Void = { NSSound.beep() }
    ) {
        self.access = access
        self.permission = permission
        self.alert = alert
    }

    @discardableResult
    public func perform(_ layout: WindowLayout, on app: FrontApp?) -> WindowLayoutOutcome {
        guard let app else {
            alert()
            return .noApp
        }
        guard permission.isGranted else {
            permission.request()
            return .needsPermission
        }
        guard let window = access.focusedWindow(pid: app.pid), let frame = access.frame(of: window) else {
            alert()
            return .noWindow
        }

        if layout == .restore {
            guard let index = saved.firstIndex(where: { $0.window == window }) else {
                alert()
                return .nothingToRestore
            }
            guard access.setFrame(saved[index].frame, of: window) else {
                alert()
                return .failed
            }
            saved.remove(at: index)
            return .applied
        }

        guard let target = WindowGeometry.target(for: layout, window: frame, displays: access.displays()) else {
            alert()
            return .noTargetDisplay
        }
        guard access.setFrame(target, of: window) else {
            alert()
            return .failed
        }
        let existing = saved.firstIndex { $0.window == window }
        if frame == target, existing != nil {
            return .applied
        }
        if let existing {
            saved.remove(at: existing)
        }
        saved.append((window, frame))
        if saved.count > Self.restoreLimit {
            saved.removeFirst(saved.count - Self.restoreLimit)
        }
        return .applied
    }

    /// The displays and the one holding the app's window. Never prompts.
    public func displayContext(for app: FrontApp?) -> WindowDisplayContext? {
        guard permission.isGranted,
              let app,
              let window = access.focusedWindow(pid: app.pid),
              let frame = access.frame(of: window)
        else { return nil }
        let displays = access.displays()
        guard let index = WindowGeometry.displayIndex(of: frame, in: displays) else { return nil }
        return WindowDisplayContext(displays: displays, currentIndex: index)
    }
}
