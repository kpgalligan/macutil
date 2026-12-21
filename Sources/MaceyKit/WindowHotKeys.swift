import Carbon.HIToolbox
import Foundation
import MaceyCore
import Observation

/// A Carbon key code and modifier mask.
public struct WindowHotKeyBinding: Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// The global Ctrl Opt layout hotkeys. Off by default; registered only once turned on. Never asks for
/// the Accessibility permission itself.
@MainActor
@Observable
public final class WindowHotKeys {
    public static let enabledDefaultsKey = "windows.hotkeysEnabled"

    @ObservationIgnored private let manager: WindowManager
    @ObservationIgnored private let frontApps: any FrontAppProviding
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let register: @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject?
    @ObservationIgnored private var registrations: [WindowLayout: AnyObject] = [:]

    private var storedEnabled: Bool
    public private(set) var unavailable: Set<WindowLayout> = []

    public init(
        manager: WindowManager,
        frontApps: any FrontAppProviding,
        defaults: UserDefaults = .standard,
        register: @escaping @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject? = {
            GlobalHotKey(keyCode: $0.keyCode, modifiers: $0.modifiers, handler: $1)
        }
    ) {
        self.manager = manager
        self.frontApps = frontApps
        self.defaults = defaults
        self.register = register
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

    public var isRegistered: Bool {
        !registrations.isEmpty
    }

    /// Registers every layout's hotkey once they are on; releases them all when they are off.
    public func refresh() {
        if storedEnabled, registrations.isEmpty {
            var refused: Set<WindowLayout> = []
            for layout in WindowLayout.allCases {
                let registration = register(Self.binding(for: layout)) { [weak self] in
                    guard let self else { return }
                    self.manager.perform(layout, on: self.frontApps.current)
                }
                if let registration {
                    registrations[layout] = registration
                } else {
                    refused.insert(layout)
                }
            }
            unavailable = refused
        } else if !storedEnabled {
            registrations.removeAll()
            if !unavailable.isEmpty {
                unavailable = []
            }
        }
    }

    public nonisolated static func binding(for layout: WindowLayout) -> WindowHotKeyBinding {
        let controlOption = UInt32(controlKey | optionKey)
        let keyCode: Int
        switch layout {
        case .leftHalf: keyCode = kVK_LeftArrow
        case .rightHalf: keyCode = kVK_RightArrow
        case .topHalf: keyCode = kVK_UpArrow
        case .bottomHalf: keyCode = kVK_DownArrow
        case .maximize: keyCode = kVK_Return
        case .center: keyCode = kVK_ANSI_C
        case .topLeft: keyCode = kVK_ANSI_U
        case .topRight: keyCode = kVK_ANSI_I
        case .bottomLeft: keyCode = kVK_ANSI_J
        case .bottomRight: keyCode = kVK_ANSI_K
        case .firstThird: keyCode = kVK_ANSI_D
        case .centerThird: keyCode = kVK_ANSI_F
        case .lastThird: keyCode = kVK_ANSI_G
        case .firstTwoThirds: keyCode = kVK_ANSI_E
        case .lastTwoThirds: keyCode = kVK_ANSI_T
        case .nextDisplay: keyCode = kVK_RightArrow
        case .restore: keyCode = kVK_Delete
        }
        let modifiers = layout == .nextDisplay ? controlOption | UInt32(cmdKey) : controlOption
        return WindowHotKeyBinding(keyCode: UInt32(keyCode), modifiers: modifiers)
    }
}
