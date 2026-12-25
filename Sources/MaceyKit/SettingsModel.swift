import Foundation
import MaceyCore
import Observation

public enum SettingsTab: Hashable, Sendable {
    case general
    case shortcuts
    case launcher
    case quicklinks
    case snippets
}

/// Who has Cmd Space.
public enum CommandSpaceStatus: Equatable, Sendable {
    /// Cut and Run opens with it.
    case active
    /// A macOS shortcut uses it.
    case heldBySystem
    case available
}

/// `hotKey` was recorded for `action` while `holder` has it.
public struct HotKeyConflict: Equatable, Sendable {
    public let action: HotKeyAction
    public let hotKey: HotKey
    public let holder: HotKeyAction
}

/// State behind the Settings window. Reads the Keychain, the Accessibility state and macOS's shortcuts
/// only from `reload()` and user actions.
@MainActor
@Observable
public final class SettingsModel {
    private static let allowAccessibility = "Allow Cut and Run in System Settings > Privacy & Security."
    static let unavailableNotice = "Not available. Another app may be using it."
    public static let keyboardSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
    )!

    private let loginItem: (any LoginItemControlling)?
    let usage: UsageStore?
    let scripts: ScriptStore?
    let windowSettings: WindowSettings?
    public let preferences: LauncherPreferencesStore?
    public let hotKeys: HotKeySettings
    @ObservationIgnored private let clipboardStore: ClipboardStore
    @ObservationIgnored private let snippetStore: SnippetStore
    @ObservationIgnored private let expander: SnippetExpander
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let keys: any APIKeyStoring
    @ObservationIgnored private let systemShortcuts: any SystemShortcutReading
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let openKeyboardSettingsPane: @MainActor () -> Void

    public var tab: SettingsTab = .general {
        didSet {
            if tab != .shortcuts { cancelRecording() }
        }
    }
    /// The action whose recorder is capturing; every hotkey is suspended meanwhile.
    public private(set) var recording: HotKeyAction?
    private var pendingConflict: HotKeyConflict?
    public private(set) var accessibilityGranted = false
    public private(set) var hasAPIKey = false
    public private(set) var keyNotice: String?
    private var notices: [HotKeyAction: String] = [:]
    /// macOS's enabled shortcuts at the last `reload()`.
    private var systemBindings: Set<WindowHotKeyBinding> = []
    private var storedModelID: String

    public init(
        hotKeys: HotKeySettings,
        clipboardStore: ClipboardStore,
        snippetStore: SnippetStore,
        expander: SnippetExpander,
        permission: any AccessibilityPermission,
        keys: any APIKeyStoring,
        systemShortcuts: any SystemShortcutReading,
        defaults: UserDefaults = .standard,
        preferences: LauncherPreferencesStore? = nil,
        scripts: ScriptStore? = nil,
        loginItem: (any LoginItemControlling)? = nil,
        usage: UsageStore? = nil,
        windowSettings: WindowSettings? = nil,
        openKeyboardSettings: @escaping @MainActor () -> Void = {}
    ) {
        self.loginItem = loginItem
        self.usage = usage
        self.windowSettings = windowSettings
        self.preferences = preferences
        self.scripts = scripts
        self.hotKeys = hotKeys
        self.clipboardStore = clipboardStore
        self.snippetStore = snippetStore
        self.expander = expander
        self.permission = permission
        self.keys = keys
        self.systemShortcuts = systemShortcuts
        self.defaults = defaults
        self.openKeyboardSettingsPane = openKeyboardSettings
        self.storedModelID = Self.modelID(in: defaults)
        hotKeys.onAppsChanged = { [weak self] in
            guard let self, let recording = self.recording, self.hotKeys.action(id: recording.id) == nil else { return }
            self.cancelRecording()
        }
    }

    // MARK: Login

    public private(set) var loginStatus: LoginItemStatus = .unknown
    public private(set) var changingLogin = false
    public private(set) var loginNotice: String?

    public func setLoginEnabled(_ enabled: Bool) async {
        guard let loginItem, !changingLogin else { return }
        loginStatus = loginItem.status
        guard enabled ? loginStatus == .notRegistered : (loginStatus == .enabled || loginStatus == .requiresApproval)
        else { return }
        changingLogin = true
        loginNotice = nil
        defer { changingLogin = false }
        do {
            try await loginItem.setEnabled(enabled)
            loginStatus = loginItem.status
            let expected = enabled ? loginStatus == .enabled || loginStatus == .requiresApproval : loginStatus == .notRegistered
            if !expected { loginNotice = "Check the current status in System Settings > Login Items." }
        } catch {
            loginStatus = loginItem.status
            loginNotice = "Could not update login items. Check System Settings and try again."
        }
    }

    public func openLoginSettings() {
        guard !changingLogin else { return }
        loginItem?.openSettings()
    }

    // MARK: Configuration transfer

    private(set) var pendingBackup: ConfigurationBackup?
    public private(set) var backupNotice: String?
    private(set) var restoreGeneration = 0

    var pendingFallbacks: [CommandDescriptor] {
        pendingBackup?.preferences.effectiveFallbacks(in: CommandCatalog.all) ?? []
    }

    var pendingWebSearchFirst: Bool { pendingFallbacks.first?.target == .webSearch }

    func exportBackup(to url: URL) {
        do {
            guard let preferences else { throw ConfigurationBackup.Failure.store }
            let backup = try ConfigurationBackup.snapshot(store: preferences, keys: hotKeys)
            try backup.write(to: url, protecting: preferences.fileURL)
            backupNotice = "Exported launcher settings."
        } catch {
            backupNotice = (error as? ConfigurationBackup.Failure)?.rawValue ?? "Check the destination and try again."
        }
    }

    func previewBackup(from url: URL) {
        cancelBackupRestore()
        do {
            guard let preferences, preferences.loadError == nil else { throw ConfigurationBackup.Failure.store }
            pendingBackup = try ConfigurationBackup.read(from: url).validated(keys: hotKeys)
        } catch {
            backupNotice = (error as? ConfigurationBackup.Failure)?.rawValue ?? "Check the file and choose a valid JSON backup."
        }
    }

    func cancelBackupRestore() {
        pendingBackup = nil
        backupNotice = nil
    }

    func confirmBackupRestore() {
        guard let pendingBackup, let preferences else { return }
        self.pendingBackup = nil
        do {
            try pendingBackup.restore(store: preferences, keys: hotKeys)
            notices = [:]
            pendingConflict = nil
            restoreGeneration += 1
            backupNotice = "Restored launcher settings and shortcuts."
        } catch {
            backupNotice = (error as? ConfigurationBackup.Failure)?.rawValue ?? "Could not save launcher settings. Check disk space and permissions."
        }
    }

    public private(set) var rankingNotice: String?

    public func resetRanking() {
        do {
            guard let usage else { throw ConfigurationBackup.Failure.store }
            try usage.reset()
            rankingNotice = "Cleared learned choices and recent use."
        } catch {
            rankingNotice = "Could not reset ranking. Check disk space and permissions."
        }
    }

    // MARK: Hotkeys

    /// A replaceable conflict waiting for an answer; nil once the holder no longer has the hotkey.
    public var conflict: HotKeyConflict? {
        guard let pendingConflict,
              hotKeys.action(holding: pendingConflict.hotKey) == pendingConflict.holder
        else { return nil }
        return pendingConflict
    }

    public func beginRecording(_ action: HotKeyAction) {
        guard hotKeys.action(id: action.id) != nil else { return }
        notices[action] = nil
        pendingConflict = nil
        recording = action
        hotKeys.isSuspended = true
    }

    /// Shows `action` in the Shortcuts tab, recording.
    public func configure(_ action: HotKeyAction) {
        tab = .shortcuts
        beginRecording(action)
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
        assign(hotKeys.defaultHotKey(for: action), to: action)
    }

    /// Takes the hotkey of `conflict` from its holder.
    public func replaceConflict() {
        guard let conflict else { return }
        endRecording()
        assign(conflict.hotKey, to: conflict.action, replacing: true)
    }

    public func hotKeyNotice(for action: HotKeyAction) -> String? {
        if let conflict, conflict.action == action {
            return Self.usedNotice(conflict.hotKey, by: conflict.holder)
        }
        if let notice = notices[action] { return notice }
        if hotKeys.unavailable.contains(action) { return Self.unavailableNotice }
        if let hotKey = hotKeys.hotKey(for: action) {
            guard systemBindings.contains(WindowHotKeyBinding(hotKey)) else { return nil }
            return "macOS is using \(hotKey.label). Turn that shortcut off in "
                + "System Settings > Keyboard > Keyboard Shortcuts."
        }
        if hotKeys.isDefault(action), let hotKey = hotKeys.defaultHotKey(for: action),
           let holder = hotKeys.action(holding: hotKey) {
            return Self.usedNotice(hotKey, by: holder)
        }
        return nil
    }

    // MARK: Cmd Space

    public var commandSpaceStatus: CommandSpaceStatus {
        if systemBindings.contains(WindowHotKeyBinding(.commandSpace)) { return .heldBySystem }
        return hotKeys.hotKey(for: .launcher) == .commandSpace ? .active : .available
    }

    /// Opens Cut and Run with Cmd Space. Does nothing while macOS holds it.
    public func useCommandSpace() {
        guard commandSpaceStatus != .heldBySystem else { return }
        endRecording()
        assign(.commandSpace, to: .launcher)
    }

    public func openKeyboardSettings() {
        openKeyboardSettingsPane()
    }

    // MARK: Features

    public var clipboardEnabled: Bool {
        get { clipboardStore.isEnabled }
        set { clipboardStore.isEnabled = newValue }
    }

    public var clipboardRetention: ClipboardRetention {
        get { clipboardStore.retention }
        set { clipboardStore.retention = newValue }
    }

    public var excludedBundleIDs: [String] {
        clipboardStore.excludedBundleIDs.sorted()
    }

    public func setExcluded(_ excluded: Bool, bundleID: String) {
        clipboardStore.setExcluded(excluded, bundleID: bundleID)
    }

    public var snippetExpansionEnabled: Bool {
        get { expander.isEnabled }
        set {
            expander.isEnabled = newValue
            if newValue { requestAccessibilityIfNeeded() }
        }
    }

    public var windowHotKeysEnabled: Bool {
        get { hotKeys.layoutDefaultsEnabled }
        set {
            hotKeys.layoutDefaultsEnabled = newValue
            if newValue { requestAccessibilityIfNeeded() }
        }
    }

    public var accessibilityNotice: String? {
        guard snippetExpansionEnabled || hasLayoutHotKey, !accessibilityGranted else { return nil }
        return "Snippet expansion and layout hotkeys need Accessibility. " + Self.allowAccessibility
    }

    /// Shown beside the layout hotkeys.
    public var layoutAccessibilityNotice: String? {
        guard hasLayoutHotKey, !accessibilityGranted else { return nil }
        return "Layout hotkeys need Accessibility. " + Self.allowAccessibility
    }

    public func requestAccessibility() {
        permission.request()
    }

    // MARK: Snippet transfer

    public var snippetRows: [SnippetImportRow] = []
    public private(set) var snippetNotice: String?

    public var snippetReview: SnippetImportReview {
        SnippetTransfer.review(snippetRows, against: snippetStore.library)
    }

    public func previewSnippets(from url: URL) {
        do {
            snippetRows = try snippetStore.previewImport(from: url)
            snippetNotice = snippetRows.isEmpty ? "This file contains no snippets." : nil
        } catch {
            snippetRows = []
            snippetNotice = "Could not read the file. Choose a JSON array with a name and text for each snippet."
        }
    }

    public func cancelSnippetImport() {
        snippetRows = []
        snippetNotice = nil
    }

    public func confirmSnippetImport() {
        do {
            let count = try snippetStore.importRows(snippetRows)
            snippetRows = []
            snippetNotice = "Imported \(count) snippets."
        } catch SnippetStore.TransferError.invalidSelection {
            snippetNotice = "Select at least one snippet and resolve the highlighted problems."
        } catch {
            snippetNotice = "Could not save the snippets. Check the library and try again."
        }
    }

    public func exportSnippets(to url: URL) {
        do {
            try snippetStore.exportSnippets(to: url)
            snippetNotice = "Exported \(snippetStore.library.snippets.count) snippets."
        } catch SnippetStore.TransferError.internalDestination {
            snippetNotice = "Choose a destination outside the saved snippet library."
        } catch {
            snippetNotice = "Could not export snippets. Check the library and destination."
        }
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

    /// Rereads what can change outside the window: the key, the permission, macOS's shortcuts and the model.
    public func reload() {
        loginStatus = loginItem?.status ?? .unknown
        loginNotice = nil
        hasAPIKey = keys.load() != nil
        accessibilityGranted = permission.isGranted
        systemBindings = systemShortcuts.enabledShortcuts()
        storedModelID = Self.modelID(in: defaults)
        keyNotice = nil
    }

    // MARK: - Private

    /// Whether any layout has a hotkey in effect, its own or a default.
    private var hasLayoutHotKey: Bool {
        HotKeyAction.allCases.contains { $0.layout != nil && hotKeys.hotKey(for: $0) != nil }
    }

    private func endRecording() {
        guard recording != nil else { return }
        recording = nil
        hotKeys.isSuspended = false
    }

    private func assign(_ hotKey: HotKey?, to action: HotKeyAction, replacing: Bool = false) {
        pendingConflict = nil
        switch hotKeys.assign(hotKey, to: action, replacing: replacing) {
        case .assigned:
            notices = [:]
            if hotKey != nil, action.layout != nil { requestAccessibilityIfNeeded() }
        case .conflict(.launcher):
            notices[action] = "Already used by \(HotKeyAction.launcher.title)."
        case .conflict(let holder):
            if let hotKey {
                pendingConflict = HotKeyConflict(action: action, hotKey: hotKey, holder: holder)
            }
        case .refused:
            notices[action] = Self.unavailableNotice
        }
    }

    private static func usedNotice(_ hotKey: HotKey, by holder: HotKeyAction) -> String {
        "\(hotKey.label) is used by \(holder.title)."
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
