import AppKit
import Foundation
import MaceyCore
import Observation

/// Reports keys typed in other apps, reduced to `Keystroke`s.
@MainActor
public protocol KeystrokeMonitoring: AnyObject {
    func start(_ handler: @escaping @MainActor (Keystroke) -> Void)
    func stop()
}

/// A global `NSEvent` monitor for key-down and mouse-down events. Needs Accessibility trust and
/// sees nothing while secure input is on.
@MainActor
public final class SystemKeystrokeMonitor: KeystrokeMonitoring {
    private nonisolated static let deleteKeyCode: UInt16 = 51

    private var monitor: Any?

    public init() {}

    public func start(_ handler: @escaping @MainActor (Keystroke) -> Void) {
        stop()
        monitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { event in
            let stroke: Keystroke
            if event.type != .keyDown {
                stroke = .boundary
            } else if event.cgEvent?.getIntegerValueField(.eventSourceUserData) == SystemPaster.syntheticEventTag {
                stroke = .boundary
            } else {
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                stroke = Self.keystroke(
                    keyCode: event.keyCode,
                    characters: event.characters,
                    command: flags.contains(.command),
                    control: flags.contains(.control),
                    option: flags.contains(.option)
                )
            }
            MainActor.assumeIsolated {
                handler(stroke)
            }
        }
    }

    public func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    /// Command or Control, Option-Delete, and control or function characters end the word run;
    /// Delete is `.backspace`; anything else is typed text.
    public nonisolated static func keystroke(
        keyCode: UInt16,
        characters: String?,
        command: Bool,
        control: Bool,
        option: Bool
    ) -> Keystroke {
        if command || control {
            return .boundary
        }
        if keyCode == deleteKeyCode {
            return option ? .boundary : .backspace
        }
        guard let characters, !characters.isEmpty else {
            return .boundary
        }
        let unprintable = characters.unicodeScalars.contains { scalar in
            scalar.value < 0x20 || scalar.value == 0x7F || (0xF700...0xF8FF).contains(scalar.value)
        }
        return unprintable ? .boundary : .text(characters)
    }
}

/// Replaces a typed keyword with its snippet in any app, once it is turned on and Accessibility
/// is granted. Never asks for the permission itself.
@MainActor
@Observable
public final class SnippetExpander {
    public static let enabledDefaultsKey = "snippets.expansionEnabled"

    @ObservationIgnored private let store: SnippetStore
    @ObservationIgnored private let inserter: SnippetInserter
    @ObservationIgnored private let monitor: any KeystrokeMonitoring
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let retryInterval: TimeInterval
    @ObservationIgnored private var matcher = KeywordMatcher()
    @ObservationIgnored private var retryTimer: Timer?

    private var storedEnabled: Bool
    public private(set) var isRunning = false

    public init(
        store: SnippetStore,
        inserter: SnippetInserter,
        monitor: any KeystrokeMonitoring,
        permission: any AccessibilityPermission,
        defaults: UserDefaults = .standard,
        retryInterval: TimeInterval = 2
    ) {
        self.store = store
        self.inserter = inserter
        self.monitor = monitor
        self.permission = permission
        self.defaults = defaults
        self.retryInterval = retryInterval
        self.storedEnabled = defaults.bool(forKey: Self.enabledDefaultsKey)
    }

    /// Off by default.
    public var isEnabled: Bool {
        get { storedEnabled }
        set {
            storedEnabled = newValue
            defaults.set(newValue, forKey: Self.enabledDefaultsKey)
            refresh()
        }
    }

    /// Starts the monitor once expansion is on and permitted, stops it when expansion is off, and
    /// retries on a timer while it is on but not yet running.
    public func refresh() {
        if storedEnabled, permission.isGranted, !isRunning {
            monitor.start { [weak self] stroke in
                self?.handle(stroke)
            }
            isRunning = true
        } else if !storedEnabled, isRunning {
            monitor.stop()
            isRunning = false
            matcher = KeywordMatcher()
        }
        updateRetryTimer()
    }

    public func handle(_ stroke: Keystroke) {
        guard let keyword = matcher.handle(stroke, keywords: store.library.keywords),
              let snippet = store.library.snippet(keyword: keyword)
        else { return }
        inserter.insert(snippet, into: nil, deleting: keyword.count)
    }

    private func updateRetryTimer() {
        let wantsTimer = storedEnabled && !isRunning && retryInterval > 0
        if wantsTimer, retryTimer == nil {
            let timer = Timer(timeInterval: retryInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refresh()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            retryTimer = timer
        } else if !wantsTimer {
            retryTimer?.invalidate()
            retryTimer = nil
        }
    }
}
