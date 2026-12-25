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

    public init(_ hotKey: HotKey) {
        self.init(keyCode: hotKey.keyCode, modifiers: hotKey.modifiers.rawValue)
    }
}

public enum HotKeyAssignment: Equatable, Sendable {
    case assigned
    case conflict(HotKeyAction)
    /// The system did not accept the registration.
    case refused
}

/// Stores, registers and reassigns the global hotkey of each `HotKeyAction`. Registers nothing
/// before the first `refresh()`.
@MainActor
@Observable
public final class HotKeySettings {
    public static let layoutDefaultsKey = "windows.hotkeysEnabled"

    /// What the defaults hold for an action; nothing, or something malformed, has no entry.
    private enum Stored {
        case removed
        case custom(HotKey)
    }

    private struct Registration {
        let hotKey: HotKey
        let identity: UUID
        let token: AnyObject
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let register: @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject?
    @ObservationIgnored private let character: @MainActor (UInt32) -> String?
    @ObservationIgnored private var registrations: [HotKeyAction: Registration] = [:]
    @ObservationIgnored public var onFire: (@MainActor (HotKeyAction) -> Void)?

    public private(set) var appActions: [HotKeyAction] = []
    @ObservationIgnored public var onAppsChanged: (@MainActor () -> Void)?
    private var stored: [HotKeyAction: Stored] = [:]
    /// The keys in effect.
    private var hotKeys: [HotKeyAction: HotKey] = [:]
    private var storedLayoutDefaults: Bool
    private var storedSuspended = false
    /// Actions whose registration was refused. Each has a key in effect.
    public private(set) var unavailable: Set<HotKeyAction> = []

    /// `character` gives what a key code types on the user's keyboard layout, for labels.
    public init(
        defaults: UserDefaults = .standard,
        register: @escaping @MainActor (WindowHotKeyBinding, @escaping @MainActor () -> Void) -> AnyObject? = {
            GlobalHotKey(keyCode: $0.keyCode, modifiers: $0.modifiers, handler: $1)
        },
        character: @escaping @MainActor (UInt32) -> String? = { _ in nil }
    ) {
        self.defaults = defaults
        self.character = character
        self.register = register
        self.storedLayoutDefaults = defaults.bool(forKey: Self.layoutDefaultsKey)
        for action in HotKeyAction.allCases {
            stored[action] = Self.storedValue(for: action, in: defaults)
        }
        // Reserve custom app keys before the first scan, including apps on unmounted volumes.
        let prefix = "hotkeys.app:"
        for key in defaults.dictionaryRepresentation().keys.sorted() where key.hasPrefix(prefix + "/") {
            let path = String(key.dropFirst(prefix.count))
            let url = URL(fileURLWithPath: path, isDirectory: true)
            let action = HotKeyAction.app(AppEntry(name: url.deletingPathExtension().lastPathComponent, url: url))
            guard action.defaultsKey == key else { continue }
            stored[action] = Self.storedValue(for: action, in: defaults)
        }
        resolve()
    }

    public func action(id: String) -> HotKeyAction? {
        HotKeyAction.command(id: id) ?? appActions.first { $0.id == id }
    }

    public func updateApps(_ apps: [AppEntry]) {
        let previous = Set(appActions)
        appActions = apps.map(HotKeyAction.app)
        for action in appActions where !previous.contains(action) {
            stored[action] = Self.storedValue(for: action, in: defaults)
        }
        resolve()
        refresh()
        onAppsChanged?()
    }

    /// The key in effect; nil when there is none, it was removed, or another action holds it.
    public func hotKey(for action: HotKeyAction) -> HotKey? {
        hotKeys[action].map(labeled)
    }

    /// nil for a layout while `layoutDefaultsEnabled` is false.
    public func defaultHotKey(for action: HotKeyAction) -> HotKey? {
        if action.layout != nil, !storedLayoutDefaults { return nil }
        return action.defaultHotKey.map(labeled)
    }

    /// Whether nothing is stored for `action`.
    public func isDefault(_ action: HotKeyAction) -> Bool {
        stored[action] == nil
    }

    /// The action `hotKey` is in effect for.
    public func action(holding hotKey: HotKey) -> HotKeyAction? {
        hotKeys.first { $0.value == hotKey }?.key
    }

    /// Whether layouts with nothing stored use their default hotkey. Off by default.
    public var layoutDefaultsEnabled: Bool {
        get { storedLayoutDefaults }
        set {
            storedLayoutDefaults = newValue
            defaults.set(newValue, forKey: Self.layoutDefaultsKey)
            resolve()
            refresh()
        }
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

    /// Releases registrations whose key is no longer in effect, then registers each action that has a
    /// key and no live registration, unless suspended.
    public func refresh() {
        guard !storedSuspended else { return }
        let live = HotKeyAction.allCases + appActions
        let active = Set(live)
        registrations = registrations.filter { active.contains($0.key) && hotKeys[$0.key] == $0.value.hotKey }
        for action in live where registrations[action] == nil {
            if let hotKey = hotKeys[action] {
                activate(hotKey, for: action)
            }
        }
    }

    /// Gives `action` a new hotkey, or removes it with nil. `replacing` takes the key from the command
    /// that holds it, never from the launcher. Only `.assigned` changes what is stored.
    @discardableResult
    public func assign(_ hotKey: HotKey?, to action: HotKeyAction, replacing: Bool = false) -> HotKeyAssignment {
        guard self.action(id: action.id) != nil else { return .refused }
        guard let hotKey else {
            registrations[action] = nil
            store(nil, for: action)
            resolve()
            refresh()
            return .assigned
        }
        let holder = self.action(holding: hotKey).flatMap { $0 == action ? nil : $0 }
        if let holder, holder == .launcher || !replacing {
            return .conflict(holder)
        }
        if !storedSuspended {
            registrations[action] = nil
            if let holder {
                registrations[holder] = nil
            }
            guard activate(hotKey, for: action) else {
                if let previous = hotKeys[action] {
                    activate(previous, for: action)
                } else {
                    unavailable.remove(action)
                }
                if let holder, self.action(id: holder.id) != nil {
                    activate(hotKey, for: holder)
                }
                return .refused
            }
        }
        store(hotKey, for: action)
        if let holder {
            store(nil, for: holder)
        }
        resolve()
        refresh()
        return .assigned
    }

    // MARK: - Configuration transfer

    func backupKeys() -> (custom: [ConfigurationBackup.Binding], removed: [String]) {
        var custom: [ConfigurationBackup.Binding] = []
        var removed: [String] = []
        for action in stored.keys.sorted(by: { $0.id < $1.id }) {
            switch stored[action] {
            case .custom(let key):
                custom.append(.init(id: action.id, keyLabel: key.keyLabel,
                                    keyCode: key.keyCode, modifiers: key.modifiers.rawValue))
            case .removed: removed.append(action.id)
            case nil: break
            }
        }
        return (custom, removed)
    }

    func restoreKey(for binding: ConfigurationBackup.Binding) throws -> HotKey {
        let modifiers = HotKey.Modifiers(rawValue: binding.modifiers)
        let allowed: HotKey.Modifiers = [.shift, .command, .option, .control]
        let label = binding.keyLabel
        guard binding.keyCode <= 127, modifiers.isSubset(of: allowed),
              !modifiers.isDisjoint(with: [.command, .option, .control]),
              label.count <= 64, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              label.unicodeScalars.allSatisfy({ scalar in
                  switch scalar.properties.generalCategory {
                  case .control, .format, .unassigned, .privateUse, .surrogate, .lineSeparator, .paragraphSeparator:
                      return false
                  default: return true
                  }
              })
        else { throw ConfigurationBackup.Failure.shortcuts }
        return HotKey.recorded(keyCode: UInt16(binding.keyCode), characters: character(binding.keyCode),
                               modifiers: modifiers)
            ?? HotKey(keyCode: binding.keyCode, modifiers: modifiers, keyLabel: "Key code \(binding.keyCode)")
    }

    private func replacement(_ backup: ConfigurationBackup) throws -> [HotKeyAction: Stored] {
        var updated: [HotKeyAction: Stored] = [:]
        var physical = Set<HotKey>()
        for binding in backup.hotKeys {
            let key = try restoreKey(for: binding)
            guard let action = ConfigurationBackup.action(binding.id), updated[action] == nil,
                  physical.insert(key).inserted else { throw ConfigurationBackup.Failure.shortcuts }
            updated[action] = .custom(key)
        }
        for id in backup.removedHotKeys {
            guard let action = ConfigurationBackup.action(id), updated[action] == nil else {
                throw ConfigurationBackup.Failure.shortcuts
            }
            updated[action] = .removed
        }
        if updated[.launcher] == nil, let key = defaultHotKey(for: .launcher), physical.contains(key) {
            throw ConfigurationBackup.Failure.shortcuts
        }
        return updated
    }

    func validateRestore(_ backup: ConfigurationBackup) throws {
        _ = try replacement(backup)
    }

    func prepareRestore(_ backup: ConfigurationBackup) throws -> @MainActor () -> Void {
        guard !isSuspended else { throw ConfigurationBackup.Failure.recording }
        let updated = try replacement(backup)
        let resolved = resolve(updated)
        let retainedUnavailable = unavailable.filter { resolved[$0] == hotKeys[$0] }
        var staged: [HotKeyAction: Registration] = [:]
        for action in HotKeyAction.allCases + appActions where !retainedUnavailable.contains(action) {
            guard let key = resolved[action] else { continue }
            guard let registration = registrations.values.first(where: { $0.hotKey == key }) ?? registerKey(key)
            else { throw ConfigurationBackup.Failure.refused }
            staged[action] = registration
        }
        return {
            for action in self.stored.keys where updated[action] == nil {
                self.defaults.removeObject(forKey: action.defaultsKey)
            }
            for (action, value) in updated {
                switch value {
                case .custom(let key): self.defaults.set(key.defaultsValue, forKey: action.defaultsKey)
                case .removed: self.defaults.set([String: Any](), forKey: action.defaultsKey)
                }
            }
            self.stored = updated
            self.registrations = staged
            self.hotKeys = resolved
            self.unavailable = retainedUnavailable
        }
    }

    // MARK: - Private

    private func labeled(_ hotKey: HotKey) -> HotKey {
        hotKey.relabeled(character: character(hotKey.keyCode))
    }

    @discardableResult
    private func activate(_ hotKey: HotKey, for action: HotKeyAction) -> Bool {
        guard let registration = registerKey(hotKey) else {
            registrations[action] = nil
            unavailable.insert(action)
            return false
        }
        registrations[action] = registration
        unavailable.remove(action)
        return true
    }

    private func registerKey(_ hotKey: HotKey) -> Registration? {
        let identity = UUID()
        let token = register(WindowHotKeyBinding(hotKey)) { [weak self] in
            guard let self,
                  let action = self.registrations.first(where: { $0.value.identity == identity })?.key,
                  self.hotKeys[action] == hotKey, let current = self.action(id: action.id) else { return }
            self.onFire?(current)
        }
        return token.map { Registration(hotKey: hotKey, identity: identity, token: $0) }
    }

    /// Stores only a difference from the default.
    private func store(_ hotKey: HotKey?, for action: HotKeyAction) {
        let defaultHotKey = defaultHotKey(for: action)
        if hotKey == defaultHotKey {
            stored[action] = nil
            defaults.removeObject(forKey: action.defaultsKey)
        } else if let hotKey {
            stored[action] = .custom(hotKey)
            defaults.set(hotKey.defaultsValue, forKey: action.defaultsKey)
        } else {
            stored[action] = .removed
            defaults.set([String: Any](), forKey: action.defaultsKey)
        }
    }

    /// Works out the keys in effect: the launcher's, then recorded keys, then defaults. An action whose
    /// key is already taken gets none.
    private func resolve() {
        let resolved = resolve(stored)
        let active = Set(appActions)
        unavailable = unavailable.filter {
            ($0.appURL == nil || active.contains($0)) && resolved[$0] != nil && resolved[$0] == hotKeys[$0]
        }
        hotKeys = resolved
    }

    private func resolve(_ stored: [HotKeyAction: Stored]) -> [HotKeyAction: HotKey] {
        var resolved: [HotKeyAction: HotKey] = [:]
        var taken: Set<HotKey> = []
        func give(_ hotKey: HotKey?, to action: HotKeyAction) {
            guard let hotKey, taken.insert(hotKey).inserted else { return }
            resolved[action] = hotKey
        }

        let active = Set(appActions)
        let absent = stored.keys.filter { $0.appURL != nil && !active.contains($0) }.sorted { $0.id < $1.id }
        let commands = HotKeyAction.allCases.filter { $0 != .launcher } + appActions + absent
        for action in [.launcher] + commands {
            if case .custom(let hotKey) = stored[action] {
                give(hotKey, to: action)
            } else if action == .launcher, stored[action] == nil {
                give(defaultHotKey(for: action), to: action)
            }
        }
        for action in commands where stored[action] == nil {
            give(defaultHotKey(for: action), to: action)
        }

        return resolved
    }

    /// nil when the value is absent or malformed; an empty dictionary means the hotkey was removed.
    private static func storedValue(for action: HotKeyAction, in defaults: UserDefaults) -> Stored? {
        guard let value = defaults.dictionary(forKey: action.defaultsKey) else { return nil }
        if value.isEmpty { return .removed }
        return HotKey(defaultsValue: value).map(Stored.custom)
    }
}
