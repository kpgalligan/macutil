import Foundation
import MaceyCore
import Observation

/// State behind the Settings window. Reads the Keychain and the Accessibility state only from
/// `reload()` and user actions.
@MainActor
@Observable
public final class SettingsModel {
    static let unavailableNotice = "Not available. Another app may be using it."

    public let hotKeys: HotKeySettings
    @ObservationIgnored private let clipboardStore: ClipboardStore
    @ObservationIgnored private let expander: SnippetExpander
    @ObservationIgnored private let windowHotKeys: WindowHotKeys
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let keys: any APIKeyStoring
    @ObservationIgnored private let defaults: UserDefaults

    /// The action whose recorder is capturing; every hotkey is suspended meanwhile.
    public private(set) var recording: HotKeyAction?
    public private(set) var accessibilityGranted = false
    public private(set) var hasAPIKey = false
    public private(set) var keyNotice: String?
    private var notices: [HotKeyAction: String] = [:]
    private var storedModelID: String

    public init(
        hotKeys: HotKeySettings,
        clipboardStore: ClipboardStore,
        expander: SnippetExpander,
        windowHotKeys: WindowHotKeys,
        permission: any AccessibilityPermission,
        keys: any APIKeyStoring,
        defaults: UserDefaults = .standard
    ) {
        self.hotKeys = hotKeys
        self.clipboardStore = clipboardStore
        self.expander = expander
        self.windowHotKeys = windowHotKeys
        self.permission = permission
        self.keys = keys
        self.defaults = defaults
        self.storedModelID = Self.modelID(in: defaults)
    }

    // MARK: Hotkeys

    public func beginRecording(_ action: HotKeyAction) {
        notices[action] = nil
        recording = action
        hotKeys.isSuspended = true
    }

    public func finishRecording(_ hotKey: HotKey) {
        guard let action = recording else { return }
        endRecording()
        assign(hotKey, to: action)
    }

    /// Ends the recording of `action`, or whatever is recording when nil.
    public func cancelRecording(_ action: HotKeyAction? = nil) {
        if let action, action != recording { return }
        endRecording()
    }

    public func clearHotKey(_ action: HotKeyAction) {
        endRecording()
        assign(nil, to: action)
    }

    public func restoreDefault(_ action: HotKeyAction) {
        endRecording()
        assign(action.defaultHotKey, to: action)
    }

    public func hotKeyNotice(for action: HotKeyAction) -> String? {
        if let notice = notices[action] { return notice }
        return hotKeys.unavailable.contains(action) ? Self.unavailableNotice : nil
    }

    // MARK: Features

    public var clipboardEnabled: Bool {
        get { clipboardStore.isEnabled }
        set { clipboardStore.isEnabled = newValue }
    }

    public var snippetExpansionEnabled: Bool {
        get { expander.isEnabled }
        set {
            expander.isEnabled = newValue
            if newValue { requestAccessibilityIfNeeded() }
        }
    }

    public var windowHotKeysEnabled: Bool {
        get { windowHotKeys.isEnabled }
        set {
            windowHotKeys.isEnabled = newValue
            if newValue { requestAccessibilityIfNeeded() }
        }
    }

    public var accessibilityNotice: String? {
        guard snippetExpansionEnabled || windowHotKeysEnabled, !accessibilityGranted else { return nil }
        return "Snippet expansion and layout hotkeys need Accessibility. "
            + "Allow Macey in System Settings > Privacy & Security."
    }

    public func requestAccessibility() {
        permission.request()
    }

    // MARK: Ask AI

    public var selectedModelID: String {
        get { storedModelID }
        set {
            storedModelID = AIModelCatalog.model(id: newValue).id
            defaults.set(storedModelID, forKey: AskAIScreenModel.modelDefaultsKey)
        }
    }

    public func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try keys.save(trimmed)
        } catch {
            keyNotice = AskAIScreenModel.saveFailedNotice
            return
        }
        hasAPIKey = true
        keyNotice = nil
    }

    public func removeAPIKey() {
        try? keys.delete()
        hasAPIKey = false
    }

    /// Rereads what can change outside the window: the key, the permission and the model.
    public func reload() {
        hasAPIKey = keys.load() != nil
        accessibilityGranted = permission.isGranted
        storedModelID = Self.modelID(in: defaults)
        keyNotice = nil
    }

    // MARK: - Private

    private func endRecording() {
        guard recording != nil else { return }
        recording = nil
        hotKeys.isSuspended = false
    }

    private func assign(_ hotKey: HotKey?, to action: HotKeyAction) {
        switch hotKeys.assign(hotKey, to: action) {
        case .assigned:
            notices[action] = nil
        case .conflict(let other):
            notices[action] = "Already used by \(other.title)."
        case .layoutConflict(let layout):
            notices[action] = "Used by the \(layout.title) layout hotkey."
        case .refused:
            notices[action] = Self.unavailableNotice
        }
    }

    private func requestAccessibilityIfNeeded() {
        if !permission.isGranted {
            permission.request()
        }
    }

    private static func modelID(in defaults: UserDefaults) -> String {
        AIModelCatalog.model(
            id: defaults.string(forKey: AskAIScreenModel.modelDefaultsKey) ?? AIModelCatalog.defaultID
        ).id
    }
}
