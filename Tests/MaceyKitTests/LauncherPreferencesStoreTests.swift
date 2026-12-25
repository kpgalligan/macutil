import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct LauncherPreferencesStoreTests {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID())/launcher.json")
    let app = "app:/Applications/Editor.app"

    @Test func legacyVisibilityPersistsAndFailedWriteDoesNotPublish() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"aliasOverrides":{},"favorites":[],"fallbackOrder":[],"quicklinks":[]}"#.utf8).write(to: file)
        let store = LauncherPreferencesStore(fileURL: file)
        #expect(store.value.hiddenResultIDs.isEmpty)
        try store.setHidden(true, for: app)
        try store.setHidden(true, for: app)
        #expect(LauncherPreferencesStore(fileURL: file).value.hiddenResultIDs == [app])
        try store.setHidden(false, for: app)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try store.setHidden(true, for: app) }
        #expect(store.value.hiddenResultIDs.isEmpty)
    }

    @Test func aliasesConflictAndRestoreWithoutLosingThePreviousValue() throws {
        let store = LauncherPreferencesStore(fileURL: file)
        let command = CommandCatalog.askAI
        var changes = 0
        store.onChange = { changes += 1 }
        try store.saveAlias("  Ed ", for: app)
        #expect(store.value.aliasOverrides[app] == "ed")
        for alias in ["AI", "f", "wl", "two words", "1ed", String(repeating: "z", count: 33)] {
            #expect(throws: (any Error).self) { try store.saveAlias(alias, for: app) }
        }
        #expect(store.value.aliasOverrides[app] == "ed")
        #expect(changes == 1)
        try store.saveAlias("", for: command.id)
        try store.saveAlias("ai", for: app)
        #expect(throws: (any Error).self) { try store.saveAlias(nil, for: command.id) }
        #expect(store.value.aliasOverrides[command.id] == "")
        try store.saveAlias(nil, for: app)
        try store.saveAlias(nil, for: command.id)
        #expect(store.value.aliasOverrides.isEmpty)
        #expect(LauncherPreferencesStore(fileURL: file).value == store.value)
    }

    @Test func quicklinkEditPinReloadAndDelete() throws {
        let store = LauncherPreferencesStore(fileURL: file)
        let link = Quicklink(name: " Docs ", destination: "example.com/?q={query}", alias: "DOCS")
        try store.saveQuicklink(link)
        #expect(store.value.quicklinks.first?.destination == "https://example.com/?q={query}")
        #expect(store.value.quicklinks.first?.alias == "docs")
        #expect(throws: (any Error).self) { try store.saveAlias("docs", for: app) }
        try store.saveAlias("ed", for: app)
        for invalid in [
            Quicklink(name: " ", destination: "example.com"),
            Quicklink(name: "Bad", destination: "example.com", alias: "ed"),
            Quicklink(name: "Bad", destination: "example.com", alias: "cb"),
            Quicklink(name: "Bad", destination: link.destination),
            Quicklink(name: "Bad", destination: "/tmp/{query}", alias: "bad"),
        ] {
            #expect(throws: (any Error).self) { try store.saveQuicklink(invalid) }
        }
        try store.saveQuicklink(Quicklink(id: link.id, name: "Downloads", destination: "~/Downloads", alias: "docs"))
        try store.setFavorites([app, link.resultID, app])
        try store.setFallbackOrder(["macey.web-search", "macey.web-search"])
        let loaded = LauncherPreferencesStore(fileURL: file)
        #expect(loaded.value == store.value)
        #expect(loaded.value.quicklinks.count == 1)
        #expect(loaded.value.quicklinks.first?.destination == ("~/Downloads" as NSString).expandingTildeInPath)
        #expect(loaded.value.favorites == [app, link.resultID])
        #expect(loaded.value.fallbackOrder == ["macey.web-search"])
        try loaded.deleteQuicklink(id: link.id)
        #expect(loaded.value.quicklinks.isEmpty)
        #expect(loaded.value.favorites == [app])
    }

    @Test func siblingPathsKeepTrailingSpaceAfterReload() throws {
        let store = LauncherPreferencesStore(fileURL: file)
        let paths = ["report", "report "].map { file.deletingLastPathComponent().appendingPathComponent($0) }
        for (index, path) in paths.enumerated() {
            try store.saveQuicklink(Quicklink(name: "Report \(index)", destination: path.path))
            try Data().write(to: path)
        }
        let links = LauncherPreferencesStore(fileURL: file).value.quicklinks
        #expect(links.map(\.destination) == paths.map(\.path))
        #expect(links.compactMap { $0.url(argument: nil) } == paths)
    }

    @Test func corruptFileAndFailedWriteNeverPublishChanges() throws {
        let store = LauncherPreferencesStore(fileURL: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: (any Error).self) { try store.setFavorites([app]) }
        #expect(store.value.favorites.isEmpty)
        let corrupt = file.appendingPathComponent("invalid.json")
        let bytes = Data("not json".utf8)
        try bytes.write(to: corrupt)
        let broken = LauncherPreferencesStore(fileURL: corrupt)
        #expect(broken.loadError != nil)
        #expect(throws: (any Error).self) { try broken.setFavorites([app]) }
        #expect(try Data(contentsOf: corrupt) == bytes)
    }
}
