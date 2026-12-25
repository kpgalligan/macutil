import Foundation
import MaceyCore
import Testing

struct HotKeyTests {
    @Test func labels() {
        #expect(HotKey(keyCode: 49, modifiers: [.option], keyLabel: "Space").label == "Opt Space")
        #expect(HotKey(keyCode: 9, modifiers: [.control, .option], keyLabel: "V").label == "Ctrl Opt V")
        #expect(HotKey(keyCode: 9, modifiers: [.command, .shift], keyLabel: "V").label == "Shift Cmd V")
    }

    @Test func recordedNeedsCommandControlOrOption() {
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: []) == nil)
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: [.shift]) == nil)
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: [.command]) != nil)
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: [.control]) != nil)
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: [.option, .shift]) != nil)
    }

    @Test func recordedNamesKeys() {
        #expect(HotKey.recorded(keyCode: 49, characters: " ", modifiers: [.option])?.keyLabel == "Space")
        #expect(HotKey.recorded(keyCode: 96, characters: "\u{F708}", modifiers: [.command])?.keyLabel == "F5")
        #expect(HotKey.recorded(keyCode: 9, characters: "v", modifiers: [.command])?.keyLabel == "V")
        #expect(HotKey.recorded(keyCode: 200, characters: nil, modifiers: [.command]) == nil)
        #expect(HotKey.recorded(keyCode: 200, characters: "", modifiers: [.command]) == nil)
        #expect(HotKey.recorded(keyCode: 200, characters: " ", modifiers: [.command]) == nil)
        #expect(HotKey.recorded(keyCode: 200, characters: "ab", modifiers: [.command]) == nil)
        #expect(HotKey.recorded(keyCode: 115, characters: "\u{F729}", modifiers: [.command]) == nil)
    }

    @Test func defaultsValueRoundTrips() throws {
        let hotKey = HotKey(keyCode: 9, modifiers: [.command, .shift], keyLabel: "V")
        let reloaded = try #require(HotKey(defaultsValue: hotKey.defaultsValue))
        #expect(reloaded == hotKey)
        #expect(reloaded.keyLabel == "V")
    }

    @Test func malformedDefaultsValueFails() {
        #expect(HotKey(defaultsValue: [:]) == nil)
        #expect(HotKey(defaultsValue: ["keyCode": 9, "modifiers": 256]) == nil)
        #expect(HotKey(defaultsValue: ["keyCode": "9", "modifiers": 256, "keyLabel": "V"]) == nil)
        #expect(HotKey(defaultsValue: ["keyCode": -1, "modifiers": 256, "keyLabel": "V"]) == nil)
        #expect(HotKey(defaultsValue: ["keyCode": 9, "modifiers": 256, "keyLabel": 1]) == nil)
    }

    @Test func equalityIgnoresKeyLabel() {
        let first = HotKey(keyCode: 9, modifiers: [.command], keyLabel: "V")
        let second = HotKey(keyCode: 9, modifiers: [.command], keyLabel: "K")
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
        #expect(first != HotKey(keyCode: 9, modifiers: [.option], keyLabel: "V"))
        #expect(first != HotKey(keyCode: 8, modifiers: [.command], keyLabel: "V"))
    }

    @Test func defaultHotKeys() {
        #expect(HotKeyAction.launcher.defaultHotKey == HotKey(keyCode: 49, modifiers: [.option], keyLabel: ""))
        #expect(HotKeyAction.launcher.defaultHotKey?.label == "Opt Space")
        #expect(HotKeyAction.clipboardHistory.defaultHotKey == HotKey(keyCode: 9, modifiers: [.control, .option], keyLabel: ""))
        #expect(HotKeyAction.clipboardHistory.defaultHotKey?.label == "Ctrl Opt V")
        #expect(HotKeyAction.layout(.nextDisplay).defaultHotKey?.label == "Ctrl Opt Cmd Right")
        #expect(HotKeyAction.command(CommandCatalog.askAI).defaultHotKey == nil)
        #expect(HotKey.commandSpace.label == "Cmd Space")

        let defaults = HotKeyAction.allCases.compactMap(\.defaultHotKey)
        #expect(defaults.count == 19)
        #expect(Set(defaults).count == 19)
    }

    @Test func actionsAreTheLauncherAndRootCommands() {
        let actions = HotKeyAction.allCases
        #expect(actions.count == 30)
        #expect(actions.first == .launcher)
        #expect(Set(actions.map(\.id)).count == 30)
        #expect(Set(actions.map(\.defaultsKey)).count == 30)
        #expect(!actions.contains { $0.id == "macey.web-search" })
        #expect(actions.dropFirst().map(\.id) == CommandCatalog.all.filter(\.listedInRoot).map(\.id))
        #expect(HotKeyAction.launcher.target == nil)
        #expect(actions.dropFirst().allSatisfy { $0.target != nil })
    }

    @Test func actionDefaultsKeys() {
        #expect(HotKeyAction.launcher.defaultsKey == "hotkeys.launcher")
        #expect(HotKeyAction.clipboardHistory.defaultsKey == "hotkeys.clipboard-history")
        #expect(HotKeyAction.layout(.leftHalf).defaultsKey == "hotkeys.window.left-half")
    }

    @Test func actionsResolveByID() {
        #expect(HotKeyAction.command(id: "macey.web-search") == nil)
        #expect(HotKeyAction.command(id: "macey.clipboard-history") == .clipboardHistory)
        #expect(HotKeyAction.command(id: "macey.window.center") == .layout(.center))
        #expect(HotKeyAction.command(id: "macey.window.center")?.layout == .center)
        #expect(HotKeyAction.clipboardHistory.layout == nil)
    }

    @Test func commandRowsOfferAHotkey() {
        for command in CommandCatalog.all where command.listedInRoot {
            let actions = SearchResult.command(command).actions
            let runs = HotKeyAction.command(command).layout != nil || CommandCatalog.systemCommands.contains(command)
            #expect(actions.map(\.title) == [runs ? "Run Command" : "Open Command", "Set Hotkey\u{2026}"])
            #expect(actions.last?.id == "set-hotkey")
            #expect(actions.last?.effect == .configureHotKey(command.id))
        }
        #expect(SearchResult.fallback(CommandCatalog.askAI, query: "q").actions.count == 1)
    }

    @Test func scriptCommandsAreSearchableAndBindable() throws {
        let command = CommandCatalog.scriptCommands
        let action = try #require(HotKeyAction.command(id: command.id))
        #expect(action.target == .screen(.scriptCommands))
        #expect(action.defaultHotKey == nil)
        #expect(HotKeyAction.command(id: ScreenID.scriptInput.rawValue) == nil)
        let row = try #require(sections("Script Commands").first?.results.first)
        #expect(row.id == command.id)
        #expect(row.actions.map(\.effect) == [.pushScreen(.scriptCommands, query: ""), .configureHotKey(command.id)])
    }

    @Test func systemCommandsAreSearchableAndBindable() throws {
        let commands = CommandCatalog.systemCommands
        #expect(commands.map(\.id) == ["macey.system.lock-screen", "macey.system.sleep-displays", "macey.system.sleep-mac"])
        #expect(commands.map(\.title) == ["Lock Screen", "Sleep Displays", "Sleep Mac"])
        #expect(commands.map(\.symbol) == ["lock.fill", "display", "moon.fill"])
        for (command, system) in zip(commands, SystemCommand.allCases) {
            let action = try #require(HotKeyAction.command(id: command.id))
            #expect(action.target == .system(system))
            #expect(action.defaultHotKey == nil)
            #expect(action.defaultsKey == "hotkeys.system.\(system.rawValue)")
            #expect(command.alias == nil)
            #expect(command.effect(query: "anything") == .system(system))
            let row = try #require(sections(command.title).first?.results.first)
            #expect(row.id == command.id)
            #expect(row.actions.first?.id == "run-command")
            #expect(row.actions.first?.effect == .system(system))
        }
        #expect(sections("").flatMap(\.results).map(\.id) == [
            "macey.clipboard-history", "macey.snippets", "macey.ask-ai", "macey.window-management", "macey.file-search",
        ])
        #expect(sections("zzqx").flatMap(\.results).map(\.id) == ["macey.ask-ai", "macey.file-search", "macey.web-search"])
    }

    // MARK: Settings command

    private func sections(_ query: String) -> [ResultSection] {
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: UsageHistory())
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        if case .sections(let sections) = search.content(for: query, files: [], now: now) { return sections }
        Issue.record("expected sections")
        return []
    }

    @Test func aliasFindsSettings() throws {
        let first = try #require(sections("set").first?.results.first)
        #expect(first.id == "macey.settings")
        #expect(first.title == "Cut and Run Settings")
        #expect(first.actions.map(\.effect) == [.openSettings, .configureHotKey("macey.settings")])
    }

    @Test func settingsIsNotListedWhenEmptyOrAsFallback() throws {
        #expect(!sections("").flatMap(\.results).contains { $0.id == "macey.settings" })
        let fallbacks = try #require(sections("zzqx").last)
        #expect(!fallbacks.results.contains { $0.id == "macey.settings" })
    }
}
