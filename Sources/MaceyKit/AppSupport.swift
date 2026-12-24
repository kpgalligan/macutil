import Foundation

/// Where the app keeps its files, and the one-time move of data from builds named Macey.
public enum AppSupport {
    static let migratedDefaultsKey = "migratedFromMacey"
    private static let legacyBundleIdentifier = "dev.macey.Macey"

    private static let root = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    /// The app's folder in Application Support.
    public static let directory = root.appendingPathComponent("Cut and Run", isDirectory: true)

    /// Call once at launch, before any store or setting is read.
    static func migrateFromMacey() {
        migrateFiles(from: root.appendingPathComponent("Macey", isDirectory: true), to: directory)
        migrateSettings(
            from: UserDefaults.standard.persistentDomain(forName: legacyBundleIdentifier),
            to: .standard
        )
    }

    /// Moves the old folder, unless there is none or the new one already exists.
    static func migrateFiles(from old: URL, to new: URL) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: old.path), !manager.fileExists(atPath: new.path) else { return }
        do {
            try manager.moveItem(at: old, to: new)
        } catch {
            NSLog("Cut and Run: could not move the Macey data folder: \(error)")
        }
    }

    /// Copies the old settings on first launch only, never over a value that is already set.
    static func migrateSettings(from old: [String: Any]?, to defaults: UserDefaults) {
        guard !defaults.bool(forKey: migratedDefaultsKey) else { return }
        for (key, value) in old ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: migratedDefaultsKey)
    }
}
