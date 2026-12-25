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

/// An open window as listed by `WindowListing`.
public struct OpenWindow: Hashable {
    public let handle: WindowHandle
    /// May be empty.
    public let title: String
    public let appName: String
    /// The app's bundle, for its icon.
    public let appURL: URL?
    public var isMinimized: Bool
    public let bundleID: String?

    public init(
        handle: WindowHandle,
        title: String,
        appName: String,
        appURL: URL?,
        isMinimized: Bool,
        bundleID: String? = nil
    ) {
        self.handle = handle
        self.title = title
        self.appName = appName
        self.appURL = appURL
        self.isMinimized = isMinimized
        self.bundleID = bundleID
    }
}

public enum WindowCloseOutcome: Hashable, Sendable {
    /// The window is gone.
    case closed
    /// The close button was pressed but the window is still listed, for example behind a save sheet.
    case stillOpen
    /// The window has no close button or the press failed.
    case failed
}

/// Lists, activates, minimizes and closes other apps' windows. Needs Accessibility trust.
@MainActor
public protocol WindowListing: AnyObject {
    /// Standard windows of every regular running app except Cut and Run: apps in launch order, windows in
    /// system order.
    func openWindows() -> [OpenWindow]
    func focusedWindow(pid: Int32) -> WindowHandle?
    /// Unminimizes, raises and focuses the window and activates its app.
    func activate(_ window: WindowHandle) -> Bool
    func minimize(_ window: WindowHandle) -> Bool
    func close(_ window: WindowHandle) -> WindowCloseOutcome
}

/// A messaging timeout applies only to the exact element object it is set on, so every element gets one
/// before its first message.
extension SystemWindowAccess: WindowListing {
    private static let listingTimeout: Float = 0.25
    private static let actionTimeout: Float = 1

    public func openWindows() -> [OpenWindow] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != ownPID }
            .flatMap(Self.windows(of:))
    }

    public func activate(_ window: WindowHandle) -> Bool {
        guard let element = Self.element(window) else { return false }
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        guard AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            != .cannotComplete
        else { return false }
        let raised = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        guard raised != .cannotComplete,
              AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue) != .cannotComplete
        else { return false }
        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, Self.actionTimeout)
        guard AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .cannotComplete
        else { return false }
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        return raised == .success
    }

    public func minimize(_ window: WindowHandle) -> Bool {
        guard let element = Self.element(window) else { return false }
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        return AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
    }

    public func close(_ window: WindowHandle) -> WindowCloseOutcome {
        guard let element = Self.element(window) else { return .failed }
        AXUIElementSetMessagingTimeout(element, Self.actionTimeout)
        guard let value = Self.copy(kAXCloseButtonAttribute, of: element).value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return .failed }
        let button = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(button, Self.actionTimeout)
        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return .failed }

        let app = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(app, Self.actionTimeout)
        if let remaining = Self.copy(kAXWindowsAttribute, of: app).value as? [AXUIElement] {
            let isListed = remaining.contains { WindowHandle(pid: window.pid, token: AnyHashable($0)) == window }
            if !isListed { return .closed }
        }
        let running = NSRunningApplication(processIdentifier: window.pid)
        return running == nil || running?.isTerminated == true ? .closed : .stillOpen
    }

    /// Stops at the first message the app does not answer and keeps the windows read before it.
    private static func windows(of app: NSRunningApplication) -> [OpenWindow] {
        let pid = app.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, listingTimeout)
        guard let elements = copy(kAXWindowsAttribute, of: appElement).value as? [AXUIElement] else { return [] }

        var windows: [OpenWindow] = []
        for element in elements {
            AXUIElementSetMessagingTimeout(element, listingTimeout)
            let subrole = copy(kAXSubroleAttribute, of: element)
            if subrole.error == .cannotComplete { break }
            guard subrole.value as? String == kAXStandardWindowSubrole else { continue }
            let title = copy(kAXTitleAttribute, of: element)
            if title.error == .cannotComplete { break }
            let minimized = copy(kAXMinimizedAttribute, of: element)
            if minimized.error == .cannotComplete { break }
            // Callers read and move the window through this element.
            AXUIElementSetMessagingTimeout(element, actionTimeout)
            windows.append(OpenWindow(
                handle: WindowHandle(pid: pid, token: AnyHashable(element)),
                title: title.value as? String ?? "",
                appName: app.localizedName ?? "",
                appURL: app.bundleURL,
                isMinimized: minimized.value as? Bool ?? false,
                bundleID: app.bundleIdentifier
            ))
        }
        return windows
    }

    private static func copy(_ attribute: String, of element: AXUIElement) -> (error: AXError, value: CFTypeRef?) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (error, error == .success ? value : nil)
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
    private let tiling: @MainActor () -> WindowTiling
    /// Oldest first; at most one entry per window.
    private var saved: [(window: WindowHandle, frame: CGRect)] = []
    /// The last layout applied to a window, to tell whether the next press continues its cycle.
    private struct AppliedLayout {
        let window: WindowHandle
        let layout: WindowLayout
        let step: Int
        let target: CGRect
        /// The frame read back after the layout; an app can refuse the exact target.
        let result: CGRect?
    }
    /// Oldest first; at most one entry per window.
    private var applied: [AppliedLayout] = []

    public init(
        access: any WindowAccessing,
        permission: any AccessibilityPermission,
        alert: @escaping @MainActor () -> Void = { NSSound.beep() },
        tiling: @escaping @MainActor () -> WindowTiling = { WindowTiling() }
    ) {
        self.access = access
        self.permission = permission
        self.alert = alert
        self.tiling = tiling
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
            applied.removeAll { $0.window == window }
            return .applied
        }

        let tiling = self.tiling()
        let step = nextStep(for: layout, window: window, frame: frame, tiling: tiling)
        guard let target = WindowGeometry.target(
            for: layout, window: frame, displays: access.displays(), tiling: tiling, step: step
        ) else {
            alert()
            return .noTargetDisplay
        }
        guard access.setFrame(target, of: window) else {
            alert()
            return .failed
        }
        applied.removeAll { $0.window == window }
        applied.append(AppliedLayout(
            window: window, layout: layout, step: step, target: target, result: access.frame(of: window)
        ))
        if applied.count > Self.restoreLimit {
            applied.removeFirst(applied.count - Self.restoreLimit)
        }
        let existing = saved.firstIndex { $0.window == window }
        if frame == target || step > 0, existing != nil {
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

    /// One past the window's last step when the press repeats its last layout on an unmoved window, otherwise 0.
    private func nextStep(for layout: WindowLayout, window: WindowHandle, frame: CGRect, tiling: WindowTiling) -> Int {
        guard tiling.cyclesSizes, layout.cycleRegions.count > 1,
              let last = applied.first(where: { $0.window == window }),
              last.layout == layout, frame == last.target || frame == last.result
        else { return 0 }
        return last.step + 1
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
