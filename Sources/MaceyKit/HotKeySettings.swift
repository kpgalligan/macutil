import Foundation
import MaceyCore
import Observation

public enum HotKeyAssignment: Equatable, Sendable {
    case assigned
    case conflict(HotKeyAction)
    case layoutConflict(WindowLayout)
    /// The system did not accept the registration.
    case refused
}

/// Stores, registers and reassigns the global hotkey of each `HotKeyAction`. Registers nothing
/// before the first `refresh()`.
@MainActor
@Observable
public final class HotKeySettings {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let register: @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject?
    @ObservationIgnored private var registrations: [HotKeyAction: AnyObject] = [:]
    @ObservationIgnored public var onFire: (@MainActor (HotKeyAction) -> Void)?

    private var hotKeys: [HotKeyAction: HotKey] = [:]
    private var storedSuspended = false
    /// Actions whose registration was refused.
    public private(set) var unavailable: Set<HotKeyAction> = []

    public init(
        defaults: UserDefaults = .standard,
        register: @escaping @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject? = {
            GlobalHotKey(keyCode: $0.keyCode, modifiers: $0.modifiers, handler: $1)
        }
    ) {
        self.defaults = defaults
        self.register = register
        for action in HotKeyAction.allCases {
            hotKeys[action] = Self.storedHotKey(for: action, in: defaults)
        }
    }

    /// nil when the hotkey was removed.
    public func hotKey(for action: HotKeyAction) -> HotKey? {
        hotKeys[action]
    }

    public func isDefault(_ action: HotKeyAction) -> Bool {
        hotKeys[action] == action.defaultHotKey
    }

    /// True releases every registration; false registers them again.
    public var isSuspended: Bool {
        get { storedSuspended }
        set {
            storedSuspended = newValue
            if newValue {
                registrations.removeAll()
            } else {
                refresh()
            }
        }
    }

    /// Registers each action that has a hotkey and no live registration, unless suspended.
    public func refresh() {
        guard !storedSuspended else { return }
        for action in HotKeyAction.allCases where registrations[action] == nil {
            if let hotKey = hotKeys[action] {
                activate(hotKey, for: action)
            }
        }
    }

    /// Gives `action` a new hotkey, or removes it with nil. Only `.assigned` changes what is stored.
    @discardableResult
    public func assign(_ hotKey: HotKey?, to action: HotKeyAction) -> HotKeyAssignment {
        guard let hotKey else {
            registrations[action] = nil
            hotKeys[action] = nil
            defaults.set([String: Any](), forKey: action.defaultsKey)
            unavailable.remove(action)
            return .assigned
        }
        if let other = HotKeyAction.allCases.first(where: { $0 != action && hotKeys[$0] == hotKey }) {
            return .conflict(other)
        }
        let binding = Self.binding(for: hotKey)
        if let layout = WindowLayout.allCases.first(where: { WindowHotKeys.binding(for: $0) == binding }) {
            return .layoutConflict(layout)
        }
        if !storedSuspended {
            registrations[action] = nil
            guard activate(hotKey, for: action) else {
                if let previous = hotKeys[action] {
                    activate(previous, for: action)
                } else {
                    unavailable.remove(action)
                }
                return .refused
            }
        }
        store(hotKey, for: action)
        return .assigned
    }

    // MARK: - Private

    @discardableResult
    private func activate(_ hotKey: HotKey, for action: HotKeyAction) -> Bool {
        let registration = register(Self.binding(for: hotKey)) { [weak self] in
            self?.onFire?(action)
        }
        registrations[action] = registration
        if registration == nil {
            unavailable.insert(action)
        } else {
            unavailable.remove(action)
        }
        return registration != nil
    }

    private func store(_ hotKey: HotKey, for action: HotKeyAction) {
        if hotKey == action.defaultHotKey {
            hotKeys[action] = action.defaultHotKey
            defaults.removeObject(forKey: action.defaultsKey)
        } else {
            hotKeys[action] = hotKey
            defaults.set(hotKey.defaultsValue, forKey: action.defaultsKey)
        }
    }

    /// An absent or malformed value is the default hotkey; an empty dictionary means it was removed.
    private static func storedHotKey(for action: HotKeyAction, in defaults: UserDefaults) -> HotKey? {
        guard let value = defaults.dictionary(forKey: action.defaultsKey) else { return action.defaultHotKey }
        if value.isEmpty { return nil }
        return HotKey(defaultsValue: value) ?? action.defaultHotKey
    }

    private static func binding(for hotKey: HotKey) -> WindowHotKeyBinding {
        WindowHotKeyBinding(keyCode: hotKey.keyCode, modifiers: hotKey.modifiers.rawValue)
    }
}
