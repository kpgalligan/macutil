import AppKit
import ApplicationServices
import Foundation

/// An app Cut and Run can paste into.
public struct FrontApp: Hashable, Sendable {
    public let name: String
    public let bundleID: String?
    public let pid: Int32

    public init(name: String, bundleID: String?, pid: Int32) {
        self.name = name
        self.bundleID = bundleID
        self.pid = pid
    }
}

/// The last active app that is not Cut and Run.
@MainActor
public protocol FrontAppProviding: AnyObject {
    var current: FrontApp? { get }
}

/// Remembers the last app other than Cut and Run that became active.
@MainActor
public final class FrontAppTracker: FrontAppProviding {
    private let ownPID: Int32
    private var resolveCurrent: (@MainActor () -> FrontApp?)?
    private var observer: NSObjectProtocol?
    var onWillChange: (@MainActor (FrontApp?, FrontApp?) -> Void)?

    init(ownPID: Int32) {
        self.ownPID = ownPID
    }

    public convenience init() {
        self.init(ownPID: ProcessInfo.processInfo.processIdentifier)
        remember(NSWorkspace.shared.frontmostApplication?.processIdentifier)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let pid = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .processIdentifier
            MainActor.assumeIsolated {
                self?.remember(pid)
            }
        }
    }

    public var current: FrontApp? {
        resolveCurrent?()
    }

    func didActivate(pid: Int32?, resolve: @escaping @MainActor () -> FrontApp?) {
        guard pid != ownPID else { return }
        let next = pid == nil ? nil : resolve()
        onWillChange?(current, next)
        resolveCurrent = next == nil ? nil : resolve
    }

    private func remember(_ pid: Int32?) {
        let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
        didActivate(pid: pid) {
            guard let app, !app.isTerminated else { return nil }
            return FrontApp(
                name: app.localizedName ?? app.bundleIdentifier ?? "App",
                bundleID: app.bundleIdentifier,
                pid: app.processIdentifier
            )
        }
    }
}

/// Whether Cut and Run may post key events to other apps.
@MainActor
public protocol AccessibilityPermission: AnyObject {
    /// Never prompts.
    var isGranted: Bool { get }
    func request()
}

@MainActor
public final class SystemAccessibilityPermission: AccessibilityPermission {
    public init() {}

    public var isGranted: Bool {
        AXIsProcessTrusted()
    }

    public func request() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

/// Sends Cmd V to an app after the panel has hidden.
@MainActor
public protocol Pasting: AnyObject {
    func paste(into app: FrontApp)
}

/// Replaces a typed keyword with the clipboard's contents: Delete presses, Cmd V, then Left Arrow
/// presses to put the caret at `{cursor}`.
@MainActor
public protocol SnippetTyping: AnyObject {
    /// A nil `app` types into whatever is frontmost.
    func insert(into app: FrontApp?, deleting: Int, leftMoves: Int)
}

@MainActor
public final class SystemPaster: Pasting, SnippetTyping {
    /// Set as `.eventSourceUserData` on every event Cut and Run posts, so its own monitor can tell them apart.
    public nonisolated static let syntheticEventTag: Int64 = 0x4D43_4559
    private static let vKeyCode: CGKeyCode = 9
    private static let deleteKeyCode: CGKeyCode = 51
    private static let leftArrowKeyCode: CGKeyCode = 123
    private static let maxLeftMoves = 1_000

    public init() {}

    public func paste(into app: FrontApp) {
        Task { @MainActor in
            Self.activate(app)
            try? await Task.sleep(for: .milliseconds(120))
            Self.press(Self.vKeyCode, flags: .maskCommand)
        }
    }

    public func insert(into app: FrontApp?, deleting: Int, leftMoves: Int) {
        Task { @MainActor in
            if let app, NSWorkspace.shared.frontmostApplication?.processIdentifier != app.pid {
                Self.activate(app)
                try? await Task.sleep(for: .milliseconds(120))
            }
            for _ in 0..<max(deleting, 0) {
                Self.press(Self.deleteKeyCode, flags: [])
            }
            Self.press(Self.vKeyCode, flags: .maskCommand)
            if (1...Self.maxLeftMoves).contains(leftMoves) {
                try? await Task.sleep(for: .milliseconds(150))
                for _ in 0..<leftMoves {
                    Self.press(Self.leftArrowKeyCode, flags: [])
                }
            }
        }
    }

    private static func activate(_ app: FrontApp) {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != app.pid,
           let running = NSRunningApplication(processIdentifier: app.pid) {
            running.activate()
        }
    }

    private static func press(_ key: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: keyDown) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: syntheticEventTag)
            event.post(tap: .cghidEventTap)
        }
    }
}
