import AppKit
import Carbon.HIToolbox
import Foundation
import MaceyCore
@testable import MaceyKit
import SwiftUI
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

/// Holds what a test says macOS holds; counts reads.
@MainActor
private final class FakeSystemShortcuts: SystemShortcutReading {
    var shortcuts: Set<WindowHotKeyBinding> = []
    private(set) var reads = 0

    func enabledShortcuts() -> Set<WindowHotKeyBinding> {
        reads += 1
        return shortcuts
    }
}

private func binding(_ hotKey: HotKey) -> WindowHotKeyBinding {
    WindowHotKeyBinding(hotKey)
}

private let askAI = HotKeyAction.command(CommandCatalog.askAI)
private let snippetSearch = HotKeyAction.command(CommandCatalog.snippets)
private let centerKey = WindowLayout.center.defaultHotKey

private let commandShiftV = HotKey(keyCode: 9, modifiers: [.command, .shift], keyLabel: "V")
private let maximizeKey = HotKey(keyCode: 36, modifiers: [.control, .option], keyLabel: "Return")

@MainActor
struct HotKeySettingsTests {
    let defaults = UserDefaults(suiteName: "MaceyHotKeyTests-\(UUID().uuidString)")!
    let registrar = FakeRegistrar()
    let settings: HotKeySettings

    let launcherDefault = HotKeyAction.launcher.defaultHotKey!
    let clipboardDefault = HotKeyAction.clipboardHistory.defaultHotKey!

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
        #expect(!settings.layoutDefaultsEnabled)
        #expect(settings.hotKey(for: .layout(.leftHalf)) == nil)
        #expect(settings.defaultHotKey(for: .layout(.leftHalf)) == nil)

        settings.refresh()
        #expect(registrar.bindings.count == 2)
    }

    @Test func defaultsAvoidLayoutHotkeys() {
        let layouts = Set(WindowLayout.allCases.map { binding($0.defaultHotKey) })
        #expect(layouts.count == 17)
        #expect(!layouts.contains(binding(launcherDefault)))
        #expect(!layouts.contains(binding(clipboardDefault)))
    }

    @Test func layoutDefaultsRegisterEveryLayout() {
        settings.refresh()
        settings.layoutDefaultsEnabled = true
        #expect(registrar.bindings.count == 19)
        #expect(Set(registrar.bindings).count == 19)
        #expect(registrar.liveCount == 19)
        #expect(settings.unavailable.isEmpty)
        let left = WindowHotKeyBinding(WindowLayout.leftHalf.defaultHotKey)
        #expect(left == WindowHotKeyBinding(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(controlKey | optionKey)))
        #expect(registrar.bindings.contains(left))
        #expect(settings.defaultHotKey(for: .layout(.leftHalf)) == WindowLayout.leftHalf.defaultHotKey)
        #expect(defaults.bool(forKey: "windows.hotkeysEnabled"))

        let second = FakeRegistrar()
        let reloaded = Self.make(second, defaults)
        #expect(reloaded.layoutDefaultsEnabled)
        #expect(second.bindings.isEmpty)
        reloaded.refresh()
        #expect(second.liveCount == 19)

        settings.layoutDefaultsEnabled = false
        #expect(registrar.liveCount == 2)
        #expect(settings.hotKey(for: .layout(.leftHalf)) == nil)
    }

    @Test func layoutHandlerReportsTheLayout() throws {
        var fired: [HotKeyAction] = []
        settings.onFire = { fired.append($0) }
        settings.layoutDefaultsEnabled = true
        let handler = try #require(registrar.handlers[binding(WindowLayout.leftHalf.defaultHotKey)])
        handler()
        #expect(fired == [.layout(.leftHalf)])
    }

    @Test func refusedLayoutIsUnavailableUntilTheDefaultsGoOff() {
        registrar.refused = [binding(centerKey)]
        settings.refresh()
        settings.layoutDefaultsEnabled = true
        #expect(settings.unavailable == [.layout(.center)])
        #expect(registrar.liveCount == 18)

        settings.layoutDefaultsEnabled = false
        #expect(settings.unavailable.isEmpty)
        #expect(settings.hotKey(for: .layout(.center)) == nil)
        #expect(registrar.liveCount == 2)
    }

    @Test func recordedLayoutKeyIgnoresTheToggle() {
        settings.refresh()
        #expect(settings.assign(commandShiftV, to: .layout(.leftHalf)) == .assigned)
        #expect(registrar.liveCount == 3)
        settings.layoutDefaultsEnabled = true
        #expect(settings.hotKey(for: .layout(.leftHalf)) == commandShiftV)
        #expect(registrar.liveCount == 19)
        settings.layoutDefaultsEnabled = false
        #expect(settings.hotKey(for: .layout(.leftHalf)) == commandShiftV)
        #expect(registrar.liveCount == 3)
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
        settings.layoutDefaultsEnabled = true
        #expect(settings.assign(maximizeKey, to: askAI) == .conflict(.layout(.maximize)))
        let nextDisplayKey = WindowLayout.nextDisplay.defaultHotKey
        #expect(settings.assign(nextDisplayKey, to: .clipboardHistory) == .conflict(.layout(.nextDisplay)))
        #expect(settings.hotKey(for: askAI) == nil)
        #expect(settings.hotKey(for: .clipboardHistory) == clipboardDefault)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
        #expect(registrar.bindings.count == 19)
        #expect(registrar.liveCount == 19)
    }

    @Test func layoutDefaultsAreFreeWhileOff() {
        settings.refresh()
        #expect(settings.assign(maximizeKey, to: askAI) == .assigned)
        #expect(settings.hotKey(for: askAI) == maximizeKey)
    }

    // MARK: Replace

    @Test func replaceMovesTheKey() {
        settings.refresh()
        #expect(settings.assign(clipboardDefault, to: askAI) == .conflict(.clipboardHistory))
        #expect(settings.assign(clipboardDefault, to: askAI, replacing: true) == .assigned)
        #expect(settings.hotKey(for: askAI) == clipboardDefault)
        #expect(settings.hotKey(for: .clipboardHistory) == nil)
        #expect(settings.action(holding: clipboardDefault) == askAI)
        #expect(defaults.dictionary(forKey: "hotkeys.clipboard-history")?.isEmpty == true)
        #expect(registrar.liveCount == 2)

        let reloaded = Self.make(FakeRegistrar(), defaults)
        #expect(reloaded.hotKey(for: askAI) == clipboardDefault)
        #expect(reloaded.hotKey(for: .clipboardHistory) == nil)
    }

    @Test func theLauncherIsNeverReplaced() {
        settings.refresh()
        #expect(settings.assign(launcherDefault, to: askAI, replacing: true) == .conflict(.launcher))
        #expect(settings.hotKey(for: .launcher) == launcherDefault)
        #expect(settings.hotKey(for: askAI) == nil)
    }

    @Test func theLauncherCanReplaceACommand() {
        settings.refresh()
        #expect(settings.assign(clipboardDefault, to: .launcher, replacing: true) == .assigned)
        #expect(settings.hotKey(for: .launcher) == clipboardDefault)
        #expect(settings.hotKey(for: .clipboardHistory) == nil)
        #expect(registrar.liveCount == 1)
    }

    @Test func refusedReplaceRestoresBothKeys() {
        settings.refresh()
        settings.assign(commandShiftV, to: askAI)
        settings.isSuspended = true
        // Refuses only the new registration; the holder gets its key back.
        let registrar = self.registrar
        let refusingOnce = HotKeySettings(defaults: defaults) { key, handler in
            let token = registrar.register(key, handler)
            registrar.refused = []
            return token
        }
        refusingOnce.refresh()
        #expect(registrar.liveCount == 3)

        registrar.refused = [binding(clipboardDefault)]
        #expect(refusingOnce.assign(clipboardDefault, to: askAI, replacing: true) == .refused)
        #expect(refusingOnce.hotKey(for: askAI) == commandShiftV)
        #expect(refusingOnce.hotKey(for: .clipboardHistory) == clipboardDefault)
        #expect(refusingOnce.unavailable.isEmpty)
        #expect(registrar.liveCount == 3)
        #expect(defaults.object(forKey: "hotkeys.clipboard-history") == nil)
    }

    @Test func replaceTakesAnUnavailableKey() {
        registrar.refused = [binding(centerKey)]
        settings.refresh()
        settings.layoutDefaultsEnabled = true

        #expect(settings.assign(centerKey, to: askAI, replacing: true) == .refused)
        #expect(settings.unavailable == [.layout(.center)])
        #expect(settings.hotKey(for: askAI) == nil)
        #expect(settings.hotKey(for: .layout(.center)) == centerKey)

        registrar.refused = []
        #expect(settings.assign(centerKey, to: askAI, replacing: true) == .assigned)
        #expect(settings.hotKey(for: askAI) == centerKey)
        #expect(settings.hotKey(for: .layout(.center)) == nil)
        #expect(settings.unavailable.isEmpty)
    }

    // MARK: Keys in effect

    @Test func recordedKeyShadowsALayoutDefault() {
        settings.refresh()
        settings.assign(centerKey, to: askAI)
        settings.layoutDefaultsEnabled = true
        #expect(settings.hotKey(for: askAI) == centerKey)
        #expect(settings.hotKey(for: .layout(.center)) == nil)
        #expect(settings.isDefault(.layout(.center)))
        #expect(registrar.liveCount == 19)

        settings.assign(nil, to: askAI)
        #expect(settings.hotKey(for: .layout(.center)) == centerKey)
        #expect(registrar.liveCount == 19)
    }

    @Test func clearingWithoutADefaultStoresNothing() {
        settings.refresh()
        settings.assign(commandShiftV, to: askAI)
        #expect(defaults.object(forKey: "hotkeys.ask-ai") != nil)
        settings.assign(nil, to: askAI)
        #expect(defaults.object(forKey: "hotkeys.ask-ai") == nil)
        #expect(settings.isDefault(askAI))
        #expect(settings.hotKey(for: askAI) == nil)
    }

    @Test func refusalAfterRemovalLeavesNoKey() {
        settings.refresh()
        settings.assign(nil, to: .clipboardHistory)
        registrar.refused = [binding(commandShiftV)]
        #expect(settings.assign(commandShiftV, to: .clipboardHistory) == .refused)
        #expect(settings.hotKey(for: .clipboardHistory) == nil)
        #expect(settings.unavailable.isEmpty)
    }

    @Test func duplicateStoredKeysGoToTheLauncher() {
        defaults.set(commandShiftV.defaultsValue, forKey: "hotkeys.launcher")
        defaults.set(commandShiftV.defaultsValue, forKey: "hotkeys.clipboard-history")
        let second = FakeRegistrar()
        let reloaded = Self.make(second, defaults)
        reloaded.refresh()
        #expect(reloaded.hotKey(for: .launcher) == commandShiftV)
        #expect(reloaded.hotKey(for: .clipboardHistory) == nil)
        #expect(second.bindings == [binding(commandShiftV)])
    }

    // MARK: Refusal and suspension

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
        settings.layoutDefaultsEnabled = true
        #expect(settings.assign(maximizeKey, to: .clipboardHistory) == .conflict(.layout(.maximize)))
        settings.layoutDefaultsEnabled = false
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

struct SystemShortcutReaderTests {
    @Test func plainEntriesKeepTheirModifiers() {
        #expect(SystemShortcutReader.binding(keyCode: 49, modifiers: 256) == WindowHotKeyBinding(HotKey.commandSpace))
        #expect(SystemShortcutReader.binding(keyCode: 3, modifiers: 4096)
            == WindowHotKeyBinding(keyCode: 3, modifiers: UInt32(controlKey)))
    }

    @Test func functionKeysIgnoreTheExtraBit() {
        #expect(SystemShortcutReader.binding(keyCode: 123, modifiers: 0x21000)
            == WindowHotKeyBinding(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(controlKey)))
        #expect(SystemShortcutReader.binding(keyCode: 122, modifiers: 0x20000)
            == WindowHotKeyBinding(keyCode: UInt32(kVK_F1), modifiers: 0))
    }

    @Test func globeShortcutsAndEmptyEntriesAreSkipped() {
        #expect(SystemShortcutReader.binding(keyCode: 3, modifiers: 0x21000) == nil)
        #expect(SystemShortcutReader.binding(keyCode: 8, modifiers: 0x21000) == nil)
        #expect(SystemShortcutReader.binding(keyCode: 42, modifiers: 0x20100) == nil)
        #expect(SystemShortcutReader.binding(keyCode: -1, modifiers: 0) == nil)
    }
}

@MainActor
struct SettingsModelTests {
    let clips = ClipFixture()
    let snippets: SnippetFixture
    let snippetStore: SnippetStore
    let defaults: UserDefaults
    let registrar = FakeRegistrar()
    let permission = FakePermission(granted: true)
    private let keys = CountingKeys()
    private let login = FakeLoginItem()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let systemShortcuts = FakeSystemShortcuts()
    let keyboardSettingsOpens = LauncherModelTests.Counter()
    let hotKeys: HotKeySettings
    let model: SettingsModel

    init() {
        self.init(snippets: SnippetFixture())
    }

    private init(snippets: SnippetFixture) {
        self.snippets = snippets
        let defaults = UserDefaults(suiteName: "MaceySettingsTests-\(UUID().uuidString)")!
        self.defaults = defaults
        let registrar = self.registrar
        hotKeys = HotKeySettings(defaults: defaults) { registrar.register($0, $1) }
        snippetStore = SnippetStore(fileURL: snippets.fileURL)
        let expander = SnippetExpander(
            store: snippetStore,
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
        let keyboardSettingsOpens = self.keyboardSettingsOpens
        model = SettingsModel(
            hotKeys: hotKeys,
            clipboardStore: ClipboardStore(directory: clips.directory, defaults: clips.defaults),
            snippetStore: snippetStore,
            expander: expander,
            permission: permission,
            keys: keys,
            systemShortcuts: systemShortcuts,
            defaults: defaults,
            preferences: LauncherPreferencesStore(fileURL: directory.appendingPathComponent("support/launcher.json")),
            loginItem: login,
            usage: UsageStore(fileURL: directory.appendingPathComponent("usage.json")),
            openKeyboardSettings: { keyboardSettingsOpens.count += 1 }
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
        #expect(systemShortcuts.reads == 0)
        #expect(model.tab == .general)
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
        #expect(systemShortcuts.reads == 1)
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
        model.finishRecording(HotKeyAction.launcher.defaultHotKey!)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Already used by Show Cut and Run.")
        #expect(model.hotKeyNotice(for: .launcher) == nil)
        #expect(model.conflict == nil)

        model.windowHotKeysEnabled = true
        model.beginRecording(.clipboardHistory)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)
        model.finishRecording(maximizeKey)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Ctrl Opt Return is used by Maximize.")
        model.windowHotKeysEnabled = false

        registrar.refused = [binding(commandShiftV)]
        model.beginRecording(.clipboardHistory)
        model.finishRecording(commandShiftV)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Not available. Another app may be using it.")
        #expect(hotKeys.isDefault(.clipboardHistory))
        #expect(registrar.liveCount == 2)
    }

    @Test func unavailableHotkeyHasANotice() {
        registrar.refused = [binding(HotKeyAction.launcher.defaultHotKey!)]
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
        model.finishRecording(HotKeyAction.clipboardHistory.defaultHotKey!)
        model.restoreDefault(.clipboardHistory)
        #expect(hotKeys.hotKey(for: .clipboardHistory) == nil)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "Already used by Show Cut and Run.")
    }

    @Test func replaceMovesTheConflictingKey() {
        let clipboardDefault = HotKeyAction.clipboardHistory.defaultHotKey!
        model.beginRecording(snippetSearch)
        model.finishRecording(HotKeyAction.launcher.defaultHotKey!)
        model.beginRecording(askAI)
        model.finishRecording(clipboardDefault)
        #expect(model.conflict == HotKeyConflict(action: askAI, hotKey: clipboardDefault, holder: .clipboardHistory))
        #expect(model.hotKeyNotice(for: askAI) == "Ctrl Opt V is used by Clipboard History.")
        #expect(hotKeys.hotKey(for: askAI) == nil)

        model.replaceConflict()
        #expect(model.conflict == nil)
        #expect(hotKeys.hotKey(for: askAI) == clipboardDefault)
        #expect(hotKeys.hotKey(for: .clipboardHistory) == nil)
        #expect(HotKeyAction.allCases.allSatisfy { model.hotKeyNotice(for: $0) == nil })
        #expect(isLive(askAI))
    }

    @Test func recordingAgainDropsTheConflict() {
        model.beginRecording(askAI)
        model.finishRecording(HotKeyAction.clipboardHistory.defaultHotKey!)
        #expect(model.conflict != nil)
        model.beginRecording(.launcher)
        #expect(model.conflict == nil)
        model.cancelRecording()
        model.replaceConflict()
        #expect(hotKeys.hotKey(for: askAI) == nil)
    }

    @Test func anAssignmentClearsOtherNotices() {
        model.beginRecording(askAI)
        model.finishRecording(HotKeyAction.launcher.defaultHotKey!)
        #expect(model.hotKeyNotice(for: askAI) != nil)
        model.beginRecording(.clipboardHistory)
        model.finishRecording(commandShiftV)
        #expect(model.hotKeyNotice(for: askAI) == nil)
    }

    @Test func configureRecordsInTheShortcutsTab() {
        model.configure(.layout(.leftHalf))
        #expect(model.tab == .shortcuts)
        #expect(model.recording == .layout(.leftHalf))
        #expect(hotKeys.isSuspended)
        #expect(registrar.liveCount == 0)
    }

    @Test func shadowedDefaultHasANotice() {
        model.beginRecording(askAI)
        model.finishRecording(centerKey)
        #expect(model.hotKeyNotice(for: .layout(.center)) == nil)
        model.windowHotKeysEnabled = true
        #expect(model.hotKeyNotice(for: .layout(.center)) == "Ctrl Opt C is used by Ask AI.")
    }

    @Test func systemHeldHotkeyHasANotice() {
        systemShortcuts.shortcuts = [binding(HotKeyAction.clipboardHistory.defaultHotKey!)]
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)
        model.reload()
        #expect(model.hotKeyNotice(for: .clipboardHistory) == "macOS is using Ctrl Opt V. "
            + "Turn that shortcut off in System Settings > Keyboard > Keyboard Shortcuts.")
        #expect(model.hotKeyNotice(for: .launcher) == nil)
    }

    // MARK: Cmd Space

    @Test func useCommandSpaceAssignsTheLauncher() {
        model.reload()
        #expect(model.commandSpaceStatus == .available)
        model.beginRecording(askAI)
        model.useCommandSpace()
        #expect(model.recording == nil)
        #expect(hotKeys.hotKey(for: .launcher) == .commandSpace)
        #expect(model.commandSpaceStatus == .active)
        #expect(isLive(.launcher))
    }

    @Test func useCommandSpaceDoesNothingWhileHeld() {
        systemShortcuts.shortcuts = [binding(.commandSpace)]
        model.reload()
        #expect(model.commandSpaceStatus == .heldBySystem)
        model.useCommandSpace()
        #expect(hotKeys.isDefault(.launcher))
        #expect(model.commandSpaceStatus == .heldBySystem)

        systemShortcuts.shortcuts = []
        model.reload()
        #expect(model.commandSpaceStatus == .available)
    }

    @Test func opensKeyboardSettings() {
        model.openKeyboardSettings()
        #expect(keyboardSettingsOpens.count == 1)
        #expect(SettingsModel.keyboardSettingsURL.scheme == "x-apple.systempreferences")
    }

    // MARK: Features

    @Test func togglesWriteTheirDefaults() {
        model.clipboardEnabled = true
        #expect(clips.defaults.bool(forKey: "clipboard.enabled"))
        model.snippetExpansionEnabled = true
        #expect(snippets.defaults.bool(forKey: "snippets.expansionEnabled"))
        model.windowHotKeysEnabled = true
        #expect(defaults.bool(forKey: "windows.hotkeysEnabled"))
        #expect(registrar.liveCount == 19)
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

    @Test func recordedLayoutHotKeyNeedsAccessibility() {
        permission.isGranted = false
        model.reload()
        let requests = permission.requests
        #expect(model.layoutAccessibilityNotice == nil)

        model.beginRecording(.layout(.center))
        model.finishRecording(HotKey(keyCode: 8, modifiers: [.command, .control], keyLabel: "C"))
        #expect(!model.windowHotKeysEnabled)
        #expect(permission.requests == requests + 1)
        #expect(model.layoutAccessibilityNotice != nil)
        #expect(model.accessibilityNotice != nil)

        model.clearHotKey(.layout(.center))
        #expect(permission.requests == requests + 1)
        #expect(model.layoutAccessibilityNotice == nil)
    }

    @Test func conflictEndsWhenTheHolderLosesItsHotKey() {
        model.windowHotKeysEnabled = true
        model.beginRecording(.clipboardHistory)
        model.finishRecording(HotKey(keyCode: 36, modifiers: [.control, .option], keyLabel: "Return"))
        #expect(model.conflict?.holder == .layout(.maximize))

        model.windowHotKeysEnabled = false
        #expect(model.conflict == nil)
        #expect(model.hotKeyNotice(for: .clipboardHistory) == nil)
    }

    @Test func labelsFollowTheKeyboardLayout() {
        // Colemak: the US F and E keys type T and F.
        let registrar = self.registrar
        let colemak: [UInt32: String] = [3: "t", 14: "f", 123: "\u{F702}"]
        let settings = HotKeySettings(
            defaults: defaults,
            register: { registrar.register($0, $1) },
            character: { colemak[$0] }
        )
        settings.layoutDefaultsEnabled = true
        #expect(settings.hotKey(for: .layout(.centerThird))?.label == "Ctrl Opt T")
        #expect(settings.hotKey(for: .layout(.firstTwoThirds))?.label == "Ctrl Opt F")
        #expect(settings.hotKey(for: .layout(.leftHalf))?.label == "Ctrl Opt Left")
        #expect(settings.hotKey(for: .layout(.center))?.label == "Ctrl Opt C")
        #expect(settings.hotKey(for: .layout(.centerThird))?.keyCode == 3)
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

    @Test func clipboardPoliciesPersistWhileOff() {
        #expect(model.clipboardRetention == .noAgeLimit && model.excludedBundleIDs.isEmpty)
        model.clipboardRetention = .oneDay
        model.setExcluded(true, bundleID: " Z.App ")
        model.setExcluded(true, bundleID: "a.app")
        model.setExcluded(true, bundleID: "A.APP")
        model.setExcluded(true, bundleID: " ")
        #expect(model.excludedBundleIDs == ["a.app", "z.app"])
        #expect(clips.defaults.stringArray(forKey: "clipboard.excludedBundleIDs") == model.excludedBundleIDs)
        let reloaded = ClipboardStore(directory: clips.directory, defaults: clips.defaults)
        #expect(reloaded.retention == .oneDay && !reloaded.isEnabled)
        #expect(reloaded.excludedBundleIDs == ["a.app", "z.app"])
        model.setExcluded(false, bundleID: " Z.APP")
        #expect(model.excludedBundleIDs == ["a.app"])
        clips.defaults.set(5, forKey: "clipboard.retentionDays")
        #expect(ClipboardStore(directory: clips.directory, defaults: clips.defaults).retention == .noAgeLimit)
    }

    @Test func importReviewRechecksLiveLibraryAndPreservesDraft() throws {
        let url = clips.directory.appendingPathComponent("import.json")
        try FileManager.default.createDirectory(at: clips.directory, withIntermediateDirectories: true)
        try Data(#"[{"name":"One","text":"{time}","keyword":";hi"},{"name":"Two","text":"hi","keyword":";hi"}]"#.utf8).write(to: url)
        let draft = SnippetDraft(snippetID: nil, name: "draft", keyword: "", folder: "", body: "draft")
        snippetStore.draft = draft
        model.previewSnippets(from: url)
        #expect(model.snippetRows.count == 2 && model.snippetReview.merged == nil)
        model.cancelSnippetImport()
        #expect(model.snippetRows.isEmpty && snippetStore.library.snippets.isEmpty)
        model.previewSnippets(from: url)
        model.snippetRows[1].included = false
        model.reload()
        #expect(model.snippetReview.merged != nil)
        let existing = Snippet(name: "Existing", keyword: ";hi", folder: "Work", body: "body", modifiedAt: SnippetFixture.now)
        #expect(snippetStore.save(existing))
        model.confirmSnippetImport()
        #expect(model.snippetNotice != nil && model.snippetRows.count == 2)
        #expect(snippetStore.library.snippets == [existing])
        model.snippetRows[0].snippet.keyword = ""
        model.confirmSnippetImport()
        #expect(model.snippetRows.isEmpty && snippetStore.library.snippets.count == 2)
        #expect(snippetStore.draft == draft)
        model.exportSnippets(to: url)
        #expect(try snippetStore.previewImport(from: url).count == 2)
        model.previewSnippets(from: url)
        let window = SettingsWindowController(model: model)
        window.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(model.snippetRows.count == 2)
        window.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(model.snippetRows.isEmpty)
        for invalid in ["[]", "[{}]"] {
            try Data(invalid.utf8).write(to: url)
            model.previewSnippets(from: url)
            #expect(model.snippetRows.isEmpty && model.snippetNotice != nil)
        }
    }

    @Test func corruptLibraryReportsExportFailureWithoutTouchingBackup() throws {
        let fixture = SnippetFixture()
        let directory = fixture.fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let backup = directory.appendingPathComponent("backup.json")
        let bytes = Data("original".utf8)
        let invalid = Data("invalid".utf8)
        try invalid.write(to: fixture.fileURL)
        try bytes.write(to: backup)
        let settings = SettingsModelTests(snippets: fixture).model
        settings.exportSnippets(to: backup)
        #expect(settings.snippetNotice?.contains("Could not export") == true)
        #expect(try Data(contentsOf: backup) == bytes)
        #expect(try Data(contentsOf: fixture.fileURL) == invalid)
    }

    @Test func failedImportRetainsReview() throws {
        let url = clips.directory.appendingPathComponent("import.json")
        try FileManager.default.createDirectory(at: clips.directory, withIntermediateDirectories: true)
        try Data(#"[{"name":"One","text":"Body"}]"#.utf8).write(to: url)
        model.previewSnippets(from: url)
        try FileManager.default.createDirectory(at: snippets.fileURL, withIntermediateDirectories: true)
        model.confirmSnippetImport()
        #expect(model.snippetNotice != nil && model.snippetRows.count == 1)
        #expect(snippetStore.library.snippets.isEmpty)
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

private let alphaApp = AppEntry(name: "Alpha", url: URL(fileURLWithPath: "/Applications/Alpha.app", isDirectory: true))
private let betaApp = AppEntry(name: "Beta", url: URL(fileURLWithPath: "/Applications/Beta.app", isDirectory: true))

extension HotKeySettingsTests {
    @Test func appLifecycleAndRestoringReservedBinding() throws {
        let alpha = HotKeyAction.app(alphaApp)
        settings.updateApps([alphaApp])
        #expect(settings.assign(launcherDefault, to: alpha, replacing: true) == .conflict(.launcher))
        #expect(settings.assign(commandShiftV, to: alpha) == .assigned)
        #expect(alpha.defaultsKey == "hotkeys.app:/Applications/Alpha.app")
        let count = registrar.bindings.count
        settings.updateApps([alphaApp])
        #expect(registrar.bindings.count == count)
        let stale = try #require(registrar.handlers[binding(commandShiftV)])
        var fired: [HotKeyAction] = []
        settings.onFire = { fired.append($0) }
        stale()
        settings.updateApps([])
        stale()
        #expect(fired == [alpha])
        #expect(registrar.liveCount == 2)
        #expect(settings.action(id: alpha.id) == nil)
        #expect(settings.assign(nil, to: alpha) == .refused)
        let second = FakeRegistrar()
        let restarted = Self.make(second, defaults)
        #expect(restarted.action(holding: commandShiftV)?.title == "Alpha")
        restarted.refresh()
        #expect(second.liveCount == 2)
        restarted.isSuspended = true
        restarted.updateApps([alphaApp])
        #expect(second.liveCount == 0)
        restarted.isSuspended = false
        #expect(second.liveCount == 3)
        restarted.onFire = { fired.append($0) }
        second.handlers[binding(commandShiftV)]?()
        #expect(fired == [alpha, alpha])
    }

    @Test func replacingAnAbsentAppRequiresSuccessfulRegistration() {
        let alpha = HotKeyAction.app(alphaApp)
        let beta = HotKeyAction.app(betaApp)
        settings.updateApps([alphaApp])
        settings.assign(commandShiftV, to: alpha)
        settings.updateApps([])
        let second = FakeRegistrar()
        let restarted = Self.make(second, defaults)
        restarted.updateApps([betaApp])
        #expect(restarted.assign(commandShiftV, to: beta) == .conflict(alpha))
        second.refused = [binding(commandShiftV)]
        #expect(restarted.assign(commandShiftV, to: beta, replacing: true) == .refused)
        #expect(second.liveCount == 2)
        #expect(restarted.action(holding: commandShiftV) == alpha)
        #expect(defaults.dictionary(forKey: alpha.defaultsKey) != nil)
        second.refused = []
        #expect(restarted.assign(commandShiftV, to: beta, replacing: true) == .assigned)
        #expect(defaults.dictionary(forKey: alpha.defaultsKey) == nil)
        restarted.updateApps([alphaApp, betaApp])
        #expect(restarted.hotKey(for: alpha) == nil)
        #expect(restarted.hotKey(for: beta) == commandShiftV)
        var fired: [HotKeyAction] = []
        restarted.onFire = { fired.append($0) }
        second.handlers[binding(commandShiftV)]?()
        #expect(fired == [beta])
        #expect(second.liveCount == 3)
    }
}

@MainActor
private final class FakeLoginItem: LoginItemControlling {
    var status: LoginItemStatus = .notRegistered
    var next: LoginItemStatus = .enabled
    var fails = false
    var changes: [Bool] = []
    var opens = 0

    func setEnabled(_ enabled: Bool) async throws {
        changes.append(enabled)
        status = next
        if fails { throw CountingKeys.SaveError() }
    }

    func openSettings() { opens += 1 }
}

extension SettingsModelTests {
    @Test func loginReadsActualStatusAndHandlesFailures() async {
        model.reload()
        #expect(login.changes.isEmpty && model.loginStatus == .notRegistered)
        login.next = .requiresApproval
        await model.setLoginEnabled(true)
        #expect(model.loginStatus == .requiresApproval)
        model.openLoginSettings()
        #expect(login.opens == 1)
        login.next = .notRegistered
        await model.setLoginEnabled(false)
        #expect(model.loginStatus == .notRegistered && login.changes == [true, false])
        login.fails = true
        login.next = .enabled
        await model.setLoginEnabled(true)
        #expect(model.loginStatus == .enabled && model.loginNotice != nil)
        login.fails = false
        await model.setLoginEnabled(false)
        #expect(model.loginNotice != nil && !model.changingLogin)
        for status in [LoginItemStatus.notFound, .unknown] {
            login.status = status
            model.reload()
            await model.setLoginEnabled(true)
            #expect(model.loginStatus == status && login.changes.count == 4)
        }
    }

    @Test func resetRankingPublishesOnlyAfterWriting() throws {
        let file = directory.appendingPathComponent("usage.json")
        let usage = try #require(model.usage)
        usage.record(id: "app:/Editor.app", query: "ed")
        usage.record(id: "app:/Editor.app", query: "ed")
        var resets = 0
        usage.onReset = { resets += 1 }
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        model.resetRanking()
        #expect(resets == 0 && usage.preferredID(for: "ed") != nil)
        #expect(model.rankingNotice?.contains("Could not") == true)
        try FileManager.default.removeItem(at: file)
        model.resetRanking()
        #expect(resets == 1 && usage.history == UsageHistory())
        #expect(UsageStore(fileURL: file).history == UsageHistory())
        #expect(model.rankingNotice?.contains("Cleared") == true)
    }

    @Test func isolatedSettingsLayout() {
        model.reload()
        let host = NSHostingController(rootView: SettingsView(model: model))
        let size = NSSize(width: Theme.settingsWidth, height: Theme.settingsHeight)
        for tab in [SettingsTab.general, .launcher] {
            model.tab = tab
            host.view.frame.size = size
            host.view.layoutSubtreeIfNeeded()
            #expect(host.view.fittingSize.width >= size.width)
            #expect(host.view.fittingSize.height >= size.height)
        }
        #expect(login.changes.isEmpty && permission.requests == 0)
    }

    @Test func reviewCancelCloseAndRestoreExactlyReviewedFile() throws {
        let store = try #require(model.preferences)
        let file = directory.appendingPathComponent("backup.json")
        try store.setHidden(true, for: CommandCatalog.askAI.id)
        try store.setHidden(true, for: "macey.file-search")
        model.exportBackup(to: file)
        try store.setHidden(false, for: CommandCatalog.askAI.id)
        model.previewBackup(from: file)
        #expect(model.pendingWebSearchFirst && model.pendingFallbacks.map(\.title) == ["Search the Web"])
        #expect(store.value.hiddenResultIDs.count == 1)
        model.cancelBackupRestore()
        #expect(model.pendingBackup == nil && !model.pendingWebSearchFirst)
        model.previewBackup(from: file)
        SettingsWindowController(model: model).windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(model.pendingBackup == nil)
        model.previewBackup(from: file)
        model.previewBackup(from: directory)
        #expect(model.pendingBackup == nil && model.backupNotice != nil)
        model.previewBackup(from: file)
        try Data().write(to: file)
        model.confirmBackupRestore()
        #expect(model.restoreGeneration == 1 && model.pendingBackup == nil)
        #expect(store.value.hiddenResultIDs.count == 2 && permission.requests == 0)
        #expect(store.value.effectiveFallbacks(in: CommandCatalog.all).map(\.title) == ["Search the Web"])
    }

    @Test func restoredHiddenFallbacksMatchRootSearch() throws {
        let store = try #require(model.preferences)
        let file = directory.appendingPathComponent("backup.json")
        try store.setHidden(true, for: CommandCatalog.askAI.id)
        try store.setHidden(true, for: "macey.file-search")
        model.exportBackup(to: file)
        model.previewBackup(from: file)
        model.confirmBackupRestore()
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: .init(), preferences: store.value)
        guard case let .sections(sections) = search.content(for: "zzzz", files: [], now: Date()) else {
            Issue.record("Expected fallback")
            return
        }
        #expect(sections.flatMap(\.results).map(\.title) == ["Search the Web"])
    }

    @Test func explicitAndDefaultFallbackReviews() throws {
        let store = try #require(model.preferences)
        let url = directory.appendingPathComponent("backup.json")
        for order in [[], ["macey.web-search"]] {
            try store.setFallbackOrder(order)
            model.exportBackup(to: url)
            model.previewBackup(from: url)
            #expect(model.pendingWebSearchFirst == !order.isEmpty)
            #expect(model.pendingFallbacks.count == 3)
        }
    }

    @Test func appRecordingEndsOnTabChangeOrRemoval() {
        hotKeys.updateApps([alphaApp])
        model.configure(.app(alphaApp))
        #expect(model.tab == .shortcuts && hotKeys.isSuspended)
        model.tab = .launcher
        #expect(model.recording == nil && !hotKeys.isSuspended)
        model.configure(.app(alphaApp))
        hotKeys.updateApps([])
        #expect(model.recording == nil && !hotKeys.isSuspended)
    }
}
