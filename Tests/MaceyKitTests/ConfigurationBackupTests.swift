import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct ConfigurationBackupTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let registrar = FakeRegistrar()
    let store: LauncherPreferencesStore
    let keys: HotKeySettings
    let app = "app:/Volumes/Old Drive/Editor.APP"
    let sleep = "macey.system.sleep-mac"
    let askAI = CommandCatalog.askAI.id

    init() {
        store = LauncherPreferencesStore(fileURL: directory.appendingPathComponent("support/launcher.json"))
        let registrar = self.registrar
        keys = HotKeySettings(defaults: defaults, register: { registrar.register($0, $1) },
                              character: { $0 == 3 ? "t" : nil })
        keys.refresh()
    }

    private func key(_ id: String, _ code: UInt32, _ label: String = "F8") -> ConfigurationBackup.Binding {
        .init(id: id, keyLabel: label, keyCode: code, modifiers: HotKey.Modifiers.option.rawValue)
    }

    @Test func canonicalReviewRestoreAndRestart() throws {
        let link = Quicklink(name: "Docs", destination: "https://example.com/?q={query}", alias: " Docs ")
        let backup = ConfigurationBackup(
            aliases: [.init(id: app, value: " ED "), .init(id: askAI, value: "")],
            favorites: [link.resultID, app], hiddenResultIDs: [app], quicklinks: [link],
            hotKeys: [key(sleep, 36), key(askAI, 3), key(app, 127)],
            removedHotKeys: [HotKeyAction.clipboardHistory.id]
        )
        let review = try backup.validated(keys: keys)
        #expect(review.quicklinks.first?.alias == "docs")
        #expect(review.aliases.map(\.value) == ["ed", ""])
        #expect(review.hotKeys.map(\.keyLabel) == ["Return", "T", "Key code 127"])
        var changes = 0
        store.onChange = {
            changes += 1
            #expect(keys.hotKey(for: HotKeyAction.command(id: sleep)!)?.label == "Opt Return")
        }
        try review.restore(store: store, keys: keys)
        #expect(changes == 1 && registrar.liveCount == 3)
        #expect(keys.action(holding: HotKey(keyCode: 127, modifiers: [.option], keyLabel: ""))?.id == app)
        #expect(!keys.layoutDefaultsEnabled)
        let restarted = HotKeySettings(defaults: defaults, register: { _, _ in nil })
        #expect(restarted.hotKey(for: HotKeyAction.command(id: sleep)!)?.label == "Opt Return")
        #expect(restarted.hotKey(for: .clipboardHistory) == nil)
        let loaded = LauncherPreferencesStore(fileURL: store.fileURL)
        #expect(loaded.value == review.preferences)
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: .init(), preferences: loaded.value)
        guard case let .sections(sections) = search.content(for: "Docs report", files: [], now: Date()) else {
            Issue.record("Expected Quicklink")
            return
        }
        #expect(sections.first?.results.first?.actions.first?.effect == .open(URL(string: "https://example.com/?q=report")!))
        defaults.set("secret", forKey: "ai.model")
        let export = try ConfigurationBackup.snapshot(store: loaded, keys: keys)
        let file = directory.appendingPathComponent("backup.json")
        try export.write(to: file, protecting: store.fileURL)
        #expect(try ConfigurationBackup.read(from: file) == export)
        #expect(!(try String(contentsOf: file, encoding: .utf8)).contains("secret"))
        store.onChange = nil
        try ConfigurationBackup().restore(store: store, keys: keys)
        #expect(defaults.object(forKey: "hotkeys." + app) == nil)
        #expect(keys.isDefault(.clipboardHistory) && keys.hotKey(for: .clipboardHistory) != nil)
        try export.restore(store: store, keys: keys)
        #expect(store.value == loaded.value)
    }

    @Test func invalidInputs() throws {
        let link = Quicklink(name: "Docs", destination: "https://example.com", alias: " DOCS ")
        let variants: [ConfigurationBackup] = [
            .init(version: 2), .init(aliases: [.init(id: app, value: "ai")]),
            .init(aliases: [.init(id: app, value: "Docs")], quicklinks: [link]),
            .init(aliases: [.init(id: app, value: "two words")]),
            .init(aliases: [.init(id: app, value: "one"), .init(id: app, value: "two")]),
            .init(favorites: [app, app]), .init(favorites: ["quicklink:missing"]),
            .init(fallbackOrder: [sleep]), .init(hiddenResultIDs: ["launcher"]),
            .init(quicklinks: [link, link]), .init(quicklinks: [.init(name: " ", destination: "/tmp")]),
            .init(quicklinks: [.init(name: "Bad", destination: "file:///tmp")]),
            .init(quicklinks: [.init(name: "Bad", destination: "https://example.com/?q={query}", alias: " ")]),
            .init(hotKeys: [key(sleep, 36), key(askAI, 36, "Return")]),
            .init(hotKeys: [key(sleep, 49)]), .init(hotKeys: [key(sleep, 128)]),
            .init(hotKeys: [key(sleep, 36, " ")]), .init(hotKeys: [key(sleep, 36, "A\n")]),
            .init(hotKeys: [key(sleep, 36)], removedHotKeys: [sleep]),
            .init(removedHotKeys: [sleep, sleep])
        ]
        for variant in variants {
            #expect(throws: (any Error).self) { try variant.validated(keys: keys) }
        }
        for modifier: UInt32 in [0, 0x200, 0xffff] {
            let backup = ConfigurationBackup(hotKeys: [.init(id: sleep, keyLabel: "X", keyCode: 0, modifiers: modifier)])
            #expect(throws: (any Error).self) { try backup.validated(keys: keys) }
        }
        for id in ["app:Editor.app", "app:/a/../b.app", "app:/a//b.app", "app:/\0.app", "app:/foo.txt"] {
            #expect(throws: (any Error).self) { try ConfigurationBackup(favorites: [id]).validated(keys: keys) }
        }
        #expect(throws: (any Error).self) { try JSONDecoder().decode(ConfigurationBackup.self, from: Data("{}".utf8)) }
        #expect(registrar.liveCount == 2)
    }

    @Test func protectedFilesAndBounds() throws {
        try store.setFavorites([app])
        let backup = ConfigurationBackup()
        let support = store.fileURL.deletingLastPathComponent()
        let alias = directory.appendingPathComponent("alias")
        let hardLink = directory.appendingPathComponent("linked.json")
        let manager = FileManager.default
        try manager.createSymbolicLink(at: alias, withDestinationURL: support)
        try manager.linkItem(at: store.fileURL, to: hardLink)
        for destination in [store.fileURL, support.appendingPathComponent("other.json"),
                            alias.appendingPathComponent("other.json"), hardLink] {
            #expect(throws: ConfigurationBackup.Failure.protected) {
                try backup.write(to: destination, protecting: store.fileURL)
            }
        }
        let large = directory.appendingPathComponent("large.json")
        try Data(count: 5 * 1024 * 1024 + 1).write(to: large)
        #expect(throws: ConfigurationBackup.Failure.size) { try ConfigurationBackup.read(from: large) }
        let broken = LauncherPreferencesStore(fileURL: large)
        #expect(throws: ConfigurationBackup.Failure.store) { try backup.restore(store: broken, keys: keys) }
        #expect(throws: ConfigurationBackup.Failure.store) { try ConfigurationBackup.snapshot(store: broken, keys: keys) }
    }

    @Test func failedRestoreLeavesPriorStateAndStagedHandlersInert() throws {
        let backup = ConfigurationBackup(favorites: [app], hotKeys: [key(askAI, 3), key(sleep, 36)])
        let first = WindowHotKeyBinding(keyCode: 3, modifiers: 0x800)
        let second = WindowHotKeyBinding(keyCode: 36, modifiers: 0x800)
        let launcher = WindowHotKeyBinding(HotKeyAction.launcher.defaultHotKey!)
        var fired: [HotKeyAction] = []
        keys.onFire = { fired.append($0) }
        var changes = 0
        store.onChange = { changes += 1 }
        registrar.refused = [second]
        #expect(throws: ConfigurationBackup.Failure.refused) { try backup.restore(store: store, keys: keys) }
        let stale = try #require(registrar.handlers[first])
        stale()
        registrar.refused = []
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try backup.restore(store: store, keys: keys) }
        registrar.handlers[first]?()
        registrar.handlers[second]?()
        registrar.handlers[launcher]?()
        #expect(fired == [.launcher] && changes == 0 && registrar.liveCount == 2)
        #expect(store.value == LauncherPreferences() && defaults.object(forKey: "hotkeys.ask-ai") == nil)
        try FileManager.default.removeItem(at: store.fileURL)
        try backup.restore(store: store, keys: keys)
        stale()
        #expect(fired == [.launcher])
        keys.isSuspended = true
        #expect(throws: ConfigurationBackup.Failure.recording) { try backup.restore(store: store, keys: keys) }
    }

    @Test func swapsReuseTokensAndRetargetHandlers() throws {
        let first = HotKeyAction.launcher.defaultHotKey!
        let second = HotKeyAction.clipboardHistory.defaultHotKey!
        let swap = ConfigurationBackup(hotKeys: [
            .init(id: "launcher", keyLabel: "V", keyCode: second.keyCode, modifiers: second.modifiers.rawValue),
            key(HotKeyAction.clipboardHistory.id, first.keyCode)
        ])
        var fired: [HotKeyAction] = []
        keys.onFire = { fired.append($0) }
        try swap.restore(store: store, keys: keys)
        #expect(registrar.bindings.count == 2)
        registrar.handlers[WindowHotKeyBinding(first)]?()
        registrar.handlers[WindowHotKeyBinding(second)]?()
        #expect(fired == [.clipboardHistory, .launcher])
    }
}
