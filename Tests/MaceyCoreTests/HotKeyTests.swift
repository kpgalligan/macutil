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
        #expect(HotKeyAction.launcher.defaultHotKey.label == "Opt Space")
        #expect(HotKeyAction.clipboardHistory.defaultHotKey == HotKey(keyCode: 9, modifiers: [.control, .option], keyLabel: ""))
        #expect(HotKeyAction.clipboardHistory.defaultHotKey.label == "Ctrl Opt V")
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
        #expect(first.title == "Macey Settings")
        #expect(first.actions.map(\.effect) == [.openSettings])
    }

    @Test func settingsIsNotListedWhenEmptyOrAsFallback() throws {
        #expect(!sections("").flatMap(\.results).contains { $0.id == "macey.settings" })
        let fallbacks = try #require(sections("zzqx").last)
        #expect(!fallbacks.results.contains { $0.id == "macey.settings" })
    }
}
