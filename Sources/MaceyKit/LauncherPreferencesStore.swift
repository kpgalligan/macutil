import Foundation
import MaceyCore
import Observation

@MainActor
@Observable
public final class LauncherPreferencesStore {
    private struct ValidationError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    let fileURL: URL
    public private(set) var value = LauncherPreferences()
    public private(set) var apps: [AppEntry] = []
    public private(set) var loadError: String?
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?

    public init(fileURL: URL = AppSupport.directory.appendingPathComponent("launcher.json")) {
        self.fileURL = fileURL
        do {
            var loaded = try JSONDecoder().decode(LauncherPreferences.self, from: Data(contentsOf: fileURL))
            loaded.favorites = Self.unique(loaded.favorites)
            loaded.fallbackOrder = Self.unique(loaded.fallbackOrder)
            loaded.hiddenResultIDs = Self.unique(loaded.hiddenResultIDs)
            guard Set(loaded.quicklinks.map(\.id)).count == loaded.quicklinks.count else {
                throw ValidationError(message: "Duplicate Quicklink identifiers.")
            }
            value = loaded
        } catch CocoaError.fileReadNoSuchFile {
            // First launch.
        } catch {
            loadError = "Could not load launcher.json. \(error.localizedDescription) Changes are disabled."
        }
    }

    public func updateApps(_ apps: [AppEntry]) {
        self.apps = apps
    }

    public func saveAlias(_ alias: String?, for id: String) throws {
        let command = CommandCatalog.all.first { $0.listedInRoot && $0.id == id }
        guard command != nil || id.hasPrefix("app:/") else {
            throw ValidationError(message: "Unknown app or command.")
        }
        let normalized = alias.map(Self.normalize)
        try validateAlias(normalized ?? command?.alias, excluding: id)
        try change { $0.aliasOverrides[id] = normalized }
    }

    public func saveQuicklink(_ link: Quicklink) throws {
        let name = link.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ValidationError(message: "Enter a name.") }
        let alias = Self.normalize(link.alias ?? "")
        try validateAlias(alias, excluding: link.resultID)
        var destination = LauncherDestination.searchText(link.destination)
        if LauncherDestination.isPath(destination) {
            destination = (destination as NSString).expandingTildeInPath
        } else if !destination.lowercased().hasPrefix("https://") && !destination.lowercased().hasPrefix("http://") {
            guard LauncherDestination.webURL(destination.replacingOccurrences(of: "{query}", with: "example")) != nil
            else { throw ValidationError(message: "Enter a valid website or absolute path.") }
            destination = "https://" + destination
        }
        let saved = Quicklink(id: link.id, name: name, destination: destination, alias: alias.isEmpty ? nil : alias)
        if saved.isTemplate && saved.alias == nil {
            throw ValidationError(message: "A search with {query} needs an alias.")
        }
        guard saved.url(argument: "example") != nil else {
            throw ValidationError(message: "Use HTTP(S) or a local path. Place {query} once in a search parameter value.")
        }
        try change { preferences in
            if let index = preferences.quicklinks.firstIndex(where: { $0.id == link.id }) {
                preferences.quicklinks[index] = saved
            } else {
                preferences.quicklinks.append(saved)
            }
        }
    }

    public func deleteQuicklink(id: UUID) throws {
        guard let link = value.quicklinks.first(where: { $0.id == id }) else { return }
        try change {
            $0.quicklinks.removeAll { $0.id == id }
            $0.favorites.removeAll { $0 == link.resultID }
        }
    }

    public func setFavorites(_ ids: [String]) throws {
        try change { $0.favorites = Self.unique(ids) }
    }

    public func toggleFavorite(_ id: String) throws {
        let ids = value.favorites
        try setFavorites(ids.contains(id) ? ids.filter { $0 != id } : ids + [id])
    }

    public func setFallbackOrder(_ ids: [String]) throws {
        try change { $0.fallbackOrder = Self.unique(ids) }
    }

    public func setHidden(_ hidden: Bool, for id: String) throws {
        guard HotKeyAction.command(id: id)?.target != nil || ConfigurationBackup.appAction(id) != nil else {
            throw ValidationError(message: "Unknown app or command.")
        }
        guard value.hiddenResultIDs.contains(id) != hidden else { return }
        try change {
            if hidden {
                $0.hiddenResultIDs.append(id)
            } else {
                $0.hiddenResultIDs.removeAll { $0 == id }
            }
        }
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    nonisolated static func normalize(_ alias: String) -> String {
        alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func validateAlias(_ alias: String?, excluding id: String) throws {
        guard let alias, !alias.isEmpty else { return }
        guard LauncherPreferences.isValidAlias(alias) else {
            throw ValidationError(message: "Start with a letter. Use up to 32 letters, numbers, hyphens or underscores.")
        }
        var aliases = value.aliasOverrides
        for command in CommandCatalog.all where command.listedInRoot && aliases[command.id] == nil {
            aliases[command.id] = command.alias
        }
        for link in value.quicklinks { aliases[link.resultID] = link.alias }
        if aliases.contains(where: { $0.key != id && Self.normalize($0.value) == alias }) {
            throw ValidationError(message: "“\(alias)” is already in use.")
        }
    }

    private func change(_ edit: (inout LauncherPreferences) -> Void) throws {
        var updated = value
        edit(&updated)
        try replace(with: updated) {}
    }

    func replace(with updated: LauncherPreferences, beforePublish: () -> Void) throws {
        if let loadError { throw ValidationError(message: loadError) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: fileURL, options: .atomic)
        beforePublish()
        value = updated
        onChange?()
    }
}
