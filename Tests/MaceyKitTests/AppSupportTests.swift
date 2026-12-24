import Foundation
import Testing
@testable import MaceyKit

@Suite struct AppSupportTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("AppSupportTests-\(UUID().uuidString)", isDirectory: true)
    private var old: URL { root.appendingPathComponent("Macey", isDirectory: true) }
    private var new: URL { root.appendingPathComponent("Cut and Run", isDirectory: true) }

    private func write(_ text: String, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: folder.appendingPathComponent("usage.json"))
    }

    private func read(_ folder: URL) -> String? {
        try? String(contentsOf: folder.appendingPathComponent("usage.json"), encoding: .utf8)
    }

    @Test func movesTheOldFolder() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("old", in: old)
        AppSupport.migrateFiles(from: old, to: new)
        #expect(read(new) == "old")
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test func leavesBothFoldersAlone() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try write("old", in: old)
        try write("new", in: new)
        AppSupport.migrateFiles(from: old, to: new)
        #expect(read(old) == "old")
        #expect(read(new) == "new")
    }

    @Test func createsNothingWithoutAnOldFolder() {
        AppSupport.migrateFiles(from: old, to: new)
        #expect(!FileManager.default.fileExists(atPath: new.path))
    }

    @Test func copiesSettingsOnceWithoutOverwriting() {
        let suite = "AppSupportTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("kept", forKey: "existing")
        AppSupport.migrateSettings(from: ["existing": "old", "clipboard.enabled": true], to: defaults)
        #expect(defaults.string(forKey: "existing") == "kept")
        #expect(defaults.bool(forKey: "clipboard.enabled"))

        defaults.removeObject(forKey: "clipboard.enabled")
        AppSupport.migrateSettings(from: ["clipboard.enabled": true], to: defaults)
        #expect(defaults.object(forKey: "clipboard.enabled") == nil)
    }
}
