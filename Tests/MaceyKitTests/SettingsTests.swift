import AppKit
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

/// Counts loads; can refuse to save.
@MainActor
private final class CountingKeys: APIKeyStoring {
    struct SaveError: Error {}

    var key: String?
    var failsToSave = false
    private(set) var loads = 0

    func load() -> String? {
        loads += 1
        return key
    }

    func save(_ key: String) throws {
        if failsToSave { throw SaveError() }
        self.key = key
    }

    func delete() throws {
        key = nil
    }
}

private func binding(_ hotKey: HotKey) -> WindowHotKeyBinding {
    WindowHotKeyBinding(keyCode: hotKey.keyCode, modifiers: hotKey.modifiers.rawValue)
}

private let commandShiftV = HotKey(keyCode: 9, modifiers: [.command, .shift], keyLabel: "V")
private let maximizeKey = HotKey(keyCode: 36, modifiers: [.control, .option], keyLabel: "Return")
private let nextDisplayKey = HotKey(keyCode: 124, modifiers: [.control, .option, .command], keyLabel: "Right")

@MainActor
struct HotKeySettingsTests {
    let defaults = UserDefaults(suiteName: "MaceyHotKeyTests-\(UUID().uuidString)")!
    let registrar = FakeRegistrar()
    let settings: HotKeySettings

    let launcherDefault = HotKeyAction.launcher.defaultHotKey
    let clipboardDefault = HotKeyAction.clipboardHistory.defaultHotKey

    init() {
        settings = Self.make(registrar, defaults)
    }

    private static func make(_ registrar: FakeRegistrar, _ defaults: UserDefaults) -> HotKeySettings {
        HotKeySettings(defaults: defaults) { registrar.register($0, $1) }
    }

    @Test func refreshRegistersBothDefaults() {
        #expect(registrar.bindings.isEmpty)
        settings.refresh()
        #expect(registrar.bindings == [binding(launcherDefault), binding(clipboardDefault)])
        #expect(registrar.liveCount == 2)
        #expect(settings.isDefault(.launcher))
        #expect(settings.isDefault(.clipboardHistory))
        #expect(settings.unavailable.isEmpty)

        settings.refresh()
        #expect(registrar.bindings.count == 2)
    }

    @Test func defaultsAvoidLayoutHotkeys() {
        let layouts = Set(WindowLayout.allCases.map { WindowHotKeys.binding(for: $0) })
        for action in HotKeyAction.allCases {
            #expect(!layouts.contains(binding(action.defaultHotKey)))
        }
    }

    @Test func firingReportsTheAction() throws {
        var fired: [HotKeyAction] = []
        settings.onFire = { fired.append($0) }
        settings.refresh()
        let clipboardHandler = try #require(registrar.handlers[binding(clipboardDefault)])
        let launcherHandler = try #require(registrar.handlers[binding(launcherDefault)])
        clipboardHandler()
        launcherHandler()
        #expect(fired == [.clipboardHistory, .launcher])
    }

    @Test func assignReplacesAndPersists() {
        settings.refresh()
        #expect(settings.assign(commandShiftV, to: .clipboardHistory) == .assigned)
        #expect(settings.hotKey(for: .clipboardHistory) == commandShiftV)
        #expect(!settings.isDefault(.clipboardHistory))
        #expect(registrar.bindings.last == binding(commandShiftV))
        #expect(registrar.liveCount == 2)

        let reloaded = Self.make(FakeRegistrar(), defaults)
        #expect(reloaded.hotKey(for: .clipboardHistory)?.label == "Shift Cmd V")
        #expect(reloaded.isDefault(.launcher))
    }

    @Test func assigningTheDefaultRemovesTheStoredValue() {
        settings.refresh()
        settings.assign(commandShiftV, to: .clipboardHistory)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") != nil)
        #expect(settings.assign(clipboardDefault, to: .clipboardHistory) == .assigned)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
        #expect(settings.isDefault(.clipboardHistory))
    }

    @Test func removalPersists() {
        settings.refresh()
        #expect(settings.assign(nil, to: .clipboardHistory) == .assigned)
        #expect(settings.hotKey(for: .clipboardHistory) == nil)
        #expect(!settings.isDefault(.clipboardHistory))
        #expect(registrar.liveCount == 1)

        let second = FakeRegistrar()
        let reloaded = Self.make(second, defaults)
        reloaded.refresh()
        #expect(reloaded.hotKey(for: .clipboardHistory) == nil)
        #expect(second.bindings == [binding(launcherDefault)])
    }

    @Test func conflictChangesNothing() {
        settings.refresh()
        #expect(settings.assign(launcherDefault, to: .clipboardHistory) == .conflict(.launcher))
        #expect(settings.hotKey(for: .clipboardHistory) == clipboardDefault)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
        #expect(registrar.bindings.count == 2)
        #expect(registrar.liveCount == 2)
    }

    @Test func layoutConflictChangesNothing() {
        settings.refresh()
        #expect(settings.assign(maximizeKey, to: .clipboardHistory) == .layoutConflict(.maximize))
        #expect(settings.assign(nextDisplayKey, to: .clipboardHistory) == .layoutConflict(.nextDisplay))
        #expect(settings.hotKey(for: .clipboardHistory) == clipboardDefault)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
        #expect(registrar.bindings.count == 2)
        #expect(registrar.liveCount == 2)
    }

    @Test func refusalKeepsThePreviousKey() {
        registrar.refused = [binding(commandShiftV)]
        settings.refresh()
        #expect(settings.assign(commandShiftV, to: .clipboardHistory) == .refused)
        #expect(settings.hotKey(for: .clipboardHistory) == clipboardDefault)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
        #expect(registrar.bindings.suffix(2) == [binding(commandShiftV), binding(clipboardDefault)])
        #expect(registrar.liveCount == 2)
        #expect(settings.unavailable.isEmpty)
    }

    @Test func suspendReleasesAndResumeRestores() {
        settings.refresh()
        settings.isSuspended = true
        #expect(registrar.liveCount == 0)
        settings.refresh()
        #expect(registrar.liveCount == 0)

        #expect(settings.assign(launcherDefault, to: .clipboardHistory) == .conflict(.launcher))
        #expect(settings.assign(maximizeKey, to: .clipboardHistory) == .layoutConflict(.maximize))
        #expect(settings.assign(commandShiftV, to: .clipboardHistory) == .assigned)
        #expect(registrar.liveCount == 0)

        settings.isSuspended = false
        #expect(registrar.liveCount == 2)
        #expect(registrar.bindings.suffix(2) == [binding(launcherDefault), binding(commandShiftV)])
    }

    @Test func refusedDefaultIsUnavailable() {
        registrar.refused = [binding(clipboardDefault)]
        settings.refresh()
        #expect(settings.unavailable == [.clipboardHistory])
        #expect(registrar.liveCount == 1)

        settings.assign(commandShiftV, to: .clipboardHistory)
        #expect(settings.unavailable.isEmpty)
    }

    @Test func removingAnUnavailableHotkeyClearsIt() {
        registrar.refused = [binding(clipboardDefault)]
        settings.refresh()
        settings.assign(nil, to: .clipboardHistory)
        #expect(settings.unavailable.isEmpty)
    }

    @Test func malformedDefaultsGiveTheDefault() {
        defaults.set(["keyCode": "nine"], forKey: "hotkeys.launcher")
        defaults.set("Ctrl Opt V", forKey: "hotkeys.clipboard-history")
        let reloaded = Self.make(FakeRegistrar(), defaults)
        #expect(reloaded.isDefault(.launcher))
        #expect(reloaded.isDefault(.clipboardHistory))
    }
}

@MainActor
struct SettingsModelTests {
    let clips = ClipFixture()
    let snippets = SnippetFixture()
    let defaults: UserDefaults
    let registrar = FakeRegistrar()
    let layoutRegistrar = FakeRegistrar()
    let permission = FakePermission(granted: true)
    private let keys = CountingKeys()
    let hotKeys: HotKeySettings
    let model: SettingsModel

    init() {
        let defaults = UserDefaults(suiteName: "MaceySettingsTests-\(UUID().uuidString)")!
        self.defaults = defaults
        let registrar = self.registrar
        let layoutRegistrar = self.layoutRegistrar
        hotKeys = HotKeySettings(defaults: defaults) { registrar.register($0, $1) }
        let expander = SnippetExpander(
            store: SnippetStore(fileURL: snippets.fileURL),
            inserter: SnippetInserter(
                clipboard: FakeClipboard(),
                typer: FakeTyper(),
                calendar: SnippetFixture.calendar,
                now: { SnippetFixture.now }
            ),
            monitor: FakeMonitor(),
            permission: permission,
            defaults: snippets.defaults,
            retryInterval: 0
        )
        let windowHotKeys = WindowHotKeys(
            manager: WindowManager(access: FakeWindowAccess(), permission: permission) {},
            frontApps: FakeFrontApps(),
            defaults: defaults
        ) { layoutRegistrar.register($0, $1) }
        model = SettingsModel(
            hotKeys: hotKeys,
            clipboardStore: ClipboardStore(directory: clips.directory, defaults: clips.defaults),
            expander: expander,
            windowHotKeys: windowHotKeys,
            permission: permission,
            keys: keys,
            defaults: defaults
        )
        hotKeys.refresh()
    }

    private func isLive(_ action: HotKeyAction) -> Bool {
        var fired: [HotKeyAction] = []
        hotKeys.onFire = { fired.append($0) }
        defer { hotKeys.onFire = nil }
        guard let hotKey = hotKeys.hotKey(for: action) else { return false }
        registrar.handlers[binding(hotKey)]?()
        return fired == [action] && !hotKeys.isSuspended && !hotKeys.unavailable.contains(action)
    }

    @Test func initTouchesNeitherPermissionNorKeys() {
        permission.isGranted = false
        #expect(keys.loads == 0)
        #expect(permission.requests == 0)
        #expect(!model.hasAPIKey)
        #expect(!model.accessibilityGranted)
    }

    @Test func reloadReadsKeyPermissionAndModel() {
        keys.key = "sk"
        defaults.set("claude-haiku-5-5", forKey: "ai.model")
        model.reload()
        #expect(model.hasAPIKey)
        #expect(model.accessibilityGranted)
        #expect(model.selectedModelID == "claude-haiku-5-5")
        #expect(permission.requests == 0)
    }

    // MARK: Hotkeys

    @Test func recordingSuspendsAndResumes() {
        model.beginRecording(.clipboardHistory)
        #expect(model.recording == .clipboardHistory)
        #expect(hotKeys.isSuspended)
        #expect(registrar.liveCount == 0)

        model.finishRecording(commandShiftV)
        #expect(model.recording == nil)
        #expect(!hotKeys.isSuspended)
        #expect(registrar.liveCount == 2)
        #expect(hotKeys.hotKey(for: .clipboardHistory) == commandShiftV)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)

        model.beginRecording(.launcher)
        model.cancelRecording()
        #expect(model.recording == nil)
        #expect(registrar.liveCount == 2)
        #expect(hotKeys.isDefault(.launcher))
    }

    @Test func finishWithoutRecordingDoesNothing() {
        model.finishRecording(commandShiftV)
        #expect(hotKeys.isDefault(.launcher))
        #expect(hotKeys.isDefault(.clipboardHistory))
    }

    @Test func noticesExplainWhyAHotkeyWasNotSet() {
        model.beginRecording(.clipboardHistory)
        model.finishRecording(HotKeyAction.launcher.defaultHotKey)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Already used by Show Macey.")
        #expect(model.hotKeyNotice(for: .launcher) == nil)

        model.beginRecording(.clipboardHistory)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)
        model.finishRecording(maximizeKey)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Used by the Maximize layout hotkey.")

        registrar.refused = [binding(commandShiftV)]
        model.beginRecording(.clipboardHistory)
        model.finishRecording(commandShiftV)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Not available. Another app may be using it.")
        #expect(hotKeys.isDefault(.clipboardHistory))
        #expect(registrar.liveCount == 2)
    }

    @Test func unavailableHotkeyHasANotice() {
        registrar.refused = [binding(HotKeyAction.launcher.defaultHotKey)]
        hotKeys.isSuspended = true
        hotKeys.isSuspended = false
        #expect(model.hotKeyNotice(for: .launcher) == "Not available. Another app may be using it.")
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)
    }

    @Test func clearDuringRecordingEndsIt() {
        model.beginRecording(.clipboardHistory)
        model.clearHotKey(.clipboardHistory)
        #expect(model.recording == nil)
        #expect(!hotKeys.isSuspended)
        #expect(hotKeys.hotKey(for: .clipboardHistory) == nil)
        #expect(registrar.liveCount == 1)
        #expect(isLive(.launcher))
        #expect(!isLive(.clipboardHistory))
    }

    @Test func restoreDuringRecordingEndsIt() {
        model.clearHotKey(.clipboardHistory)
        model.beginRecording(.clipboardHistory)
        model.restoreDefault(.clipboardHistory)
        #expect(model.recording == nil)
        #expect(!hotKeys.isSuspended)
        #expect(hotKeys.isDefault(.clipboardHistory))
        #expect(registrar.liveCount == 2)
        #expect(isLive(.clipboardHistory))
    }

    @Test func cancelIsScopedToItsAction() {
        model.beginRecording(.launcher)
        model.beginRecording(.clipboardHistory)
        model.cancelRecording(.launcher)
        #expect(model.recording == .clipboardHistory)
        #expect(hotKeys.isSuspended)
        model.cancelRecording()
        #expect(model.recording == nil)
        #expect(!hotKeys.isSuspended)
    }

    @Test func clearAndRestoreDefault() {
        model.clearHotKey(.launcher)
        #expect(hotKeys.hotKey(for: .launcher) == nil)
        #expect(registrar.liveCount == 1)
        model.restoreDefault(.launcher)
        #expect(hotKeys.isDefault(.launcher))
        #expect(registrar.liveCount == 2)
    }

    @Test func restoreDefaultReportsAConflict() {
        model.clearHotKey(.clipboardHistory)
        model.beginRecording(.launcher)
        model.finishRecording(HotKeyAction.clipboardHistory.defaultHotKey)
        model.restoreDefault(.clipboardHistory)
        #expect(hotKeys.hotKey(for: .clipboardHistory) == nil)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Already used by Show Macey.")
    }

    // MARK: Features

    @Test func togglesWriteTheirDefaults() {
        model.clipboardEnabled = true
        #expect(clips.defaults.bool(forKey: "clipboard.enabled"))
        model.snippetExpansionEnabled = true
        #expect(snippets.defaults.bool(forKey: "snippets.expansionEnabled"))
        model.windowHotKeysEnabled = true
        #expect(defaults.bool(forKey: "windows.hotkeysEnabled"))
        #expect(layoutRegistrar.liveCount == 17)
        #expect(permission.requests == 0)

        model.clipboardEnabled = false
        model.snippetExpansionEnabled = false
        model.windowHotKeysEnabled = false
        #expect(!clips.defaults.bool(forKey: "clipboard.enabled"))
        #expect(!snippets.defaults.bool(forKey: "snippets.expansionEnabled"))
        #expect(!defaults.bool(forKey: "windows.hotkeysEnabled"))
    }

    @Test func turningOnExpansionWithoutPermissionRequestsOnce() {
        permission.isGranted = false
        model.clipboardEnabled = true
        #expect(permission.requests == 0)
        model.snippetExpansionEnabled = true
        #expect(permission.requests == 1)
        model.snippetExpansionEnabled = false
        #expect(permission.requests == 1)
    }

    @Test func turningOnLayoutHotkeysWithoutPermissionRequestsOnce() {
        permission.isGranted = false
        model.windowHotKeysEnabled = true
        #expect(permission.requests == 1)
        model.windowHotKeysEnabled = false
        #expect(permission.requests == 1)
    }

    @Test func accessibilityNoticeNeedsAFeatureAndNoPermission() {
        permission.isGranted = false
        model.reload()
        #expect(model.accessibilityNotice == nil)
        model.windowHotKeysEnabled = true
        #expect(model.accessibilityNotice != nil)
        permission.isGranted = true
        model.reload()
        #expect(model.accessibilityNotice == nil)
    }

    // MARK: Ask AI

    @Test func modelPersists() {
        #expect(model.selectedModelID == AIModelCatalog.defaultID)
        model.selectedModelID = "claude-sonnet-5-5"
        #expect(defaults.string(forKey: "ai.model") == "claude-sonnet-5-5")
        model.selectedModelID = "unknown"
        #expect(model.selectedModelID == AIModelCatalog.defaultID)
        #expect(defaults.string(forKey: "ai.model") == AIModelCatalog.defaultID)
    }

    @Test func savesAndRemovesTheKey() {
        model.saveAPIKey("   ")
        #expect(keys.key == nil)
        #expect(!model.hasAPIKey)

        model.saveAPIKey("  sk-test\n")
        #expect(keys.key == "sk-test")
        #expect(model.hasAPIKey)
        #expect(model.keyNotice == nil)

        model.removeAPIKey()
        #expect(keys.key == nil)
        #expect(!model.hasAPIKey)
    }

    @Test func failedSaveShowsANotice() {
        keys.failsToSave = true
        model.saveAPIKey("sk-test")
        #expect(!model.hasAPIKey)
        #expect(model.keyNotice == AskAIScreenModel.saveFailedNotice)
        model.reload()
        #expect(model.keyNotice == nil)
    }

    // MARK: Performer

    @Test func performerOpensSettings() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var opened = 0
        let performer = SystemActionPerformer(pasteboard: pasteboard, openSettings: { opened += 1 })
        performer.perform(.openSettings)
        #expect(opened == 1)
    }
}
