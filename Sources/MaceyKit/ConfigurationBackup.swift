import Darwin
import Foundation
import MaceyCore

struct ConfigurationBackup: Codable, Equatable, Sendable {
    struct Alias: Codable, Equatable, Sendable {
        let id: String
        let value: String
    }

    struct Binding: Codable, Equatable, Sendable {
        let id: String
        let keyLabel: String
        let keyCode: UInt32
        let modifiers: UInt32
    }

    enum Failure: String, Error {
        case invalid = "Check the format, version and result IDs. Choose a valid Cut and Run backup."
        case aliases = "Check for invalid or duplicate aliases, including command defaults."
        case links = "Check Quicklink names, destinations and search templates."
        case shortcuts = "Check for invalid or conflicting shortcuts, including the launcher shortcut."
        case recording = "Finish recording shortcuts before restoring."
        case refused = "A shortcut is unavailable. Resolve the conflict and try again."
        case protected = "Choose a destination outside the Cut and Run support folder."
        case size = "Choose a regular JSON file up to 5 MiB."
        case store = "Check launcher.json and reopen Cut and Run before transferring settings."
    }

    var version = 1
    var aliases: [Alias] = []
    var favorites: [String] = []
    var fallbackOrder: [String] = []
    var hiddenResultIDs: [String] = []
    var quicklinks: [Quicklink] = []
    var hotKeys: [Binding] = []
    var removedHotKeys: [String] = []

    private static let limit = 5 * 1024 * 1024

    static func appAction(_ id: String) -> HotKeyAction? {
        guard id.hasPrefix("app:/"), id.lowercased().hasSuffix(".app"), !id.contains("\0") else { return nil }
        let path = String(id.dropFirst(4))
        let parts = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        guard url.path.utf8.elementsEqual(path.utf8) else { return nil }
        return .app(AppEntry(name: url.deletingPathExtension().lastPathComponent, url: url))
    }

    static func action(_ id: String) -> HotKeyAction? {
        HotKeyAction.command(id: id) ?? appAction(id)
    }

    @MainActor
    static func snapshot(store: LauncherPreferencesStore, keys: HotKeySettings) throws -> Self {
        guard store.loadError == nil else { throw Failure.store }
        let value = store.value
        let bindings = keys.backupKeys()
        let backup = Self(
            aliases: value.aliasOverrides.keys.sorted().map { Alias(id: $0, value: value.aliasOverrides[$0]!) },
            favorites: value.favorites, fallbackOrder: value.fallbackOrder, hiddenResultIDs: value.hiddenResultIDs,
            quicklinks: value.quicklinks, hotKeys: bindings.custom, removedHotKeys: bindings.removed
        )
        return try backup.validated(keys: keys)
    }

    @MainActor
    func validated(keys: HotKeySettings) throws -> Self {
        var result = self
        result.aliases = aliases.map { Alias(id: $0.id, value: LauncherPreferencesStore.normalize($0.value)) }
        result.quicklinks = quicklinks.map {
            let alias = LauncherPreferencesStore.normalize($0.alias ?? "")
            return Quicklink(id: $0.id, name: $0.name, destination: $0.destination, alias: alias.isEmpty ? nil : alias)
        }
        let links = Set(quicklinks.map(\.resultID))
        let usable = Set(CommandCatalog.all.filter(\.usableAsFallback).map(\.id))
        func listed(_ id: String) -> Bool { id != "launcher" && Self.action(id) != nil }
        guard version == 1, links.count == quicklinks.count,
              favorites.allSatisfy({ links.contains($0) || listed($0) }),
              fallbackOrder.allSatisfy(usable.contains),
              hiddenResultIDs.allSatisfy(listed), aliases.map(\.id).allSatisfy(listed),
              (hotKeys.map(\.id) + removedHotKeys).allSatisfy({ Self.action($0) != nil })
        else { throw Failure.invalid }
        for ids in [favorites, fallbackOrder, hiddenResultIDs, aliases.map(\.id), hotKeys.map(\.id) + removedHotKeys] {
            guard Set(ids).count == ids.count else { throw Failure.invalid }
        }
        try result.validateLinksAndAliases()
        result.hotKeys = try hotKeys.map { binding in
            let key = try keys.restoreKey(for: binding)
            return Binding(id: binding.id, keyLabel: key.keyLabel, keyCode: binding.keyCode, modifiers: binding.modifiers)
        }
        try keys.validateRestore(result)
        return result
    }

    private func validateLinksAndAliases() throws {
        let overrides = preferences.aliasOverrides
        var used = Set<String>()
        func check(_ alias: String?) throws {
            guard let alias, !alias.isEmpty else { return }
            guard LauncherPreferences.isValidAlias(alias), used.insert(alias).inserted else { throw Failure.aliases }
        }
        for alias in aliases { try check(alias.value) }
        for command in CommandCatalog.all where command.listedInRoot && overrides[command.id] == nil {
            try check(command.alias)
        }
        for link in quicklinks {
            try check(link.alias)
            guard link.url(argument: "example") != nil else { throw Failure.links }
        }
    }

    var preferences: LauncherPreferences {
        LauncherPreferences(
            aliasOverrides: Dictionary(uniqueKeysWithValues: aliases.map { ($0.id, $0.value) }),
            favorites: favorites, fallbackOrder: fallbackOrder, quicklinks: quicklinks, hiddenResultIDs: hiddenResultIDs
        )
    }

    @MainActor
    func restore(store: LauncherPreferencesStore, keys: HotKeySettings) throws {
        guard store.loadError == nil else { throw Failure.store }
        let reviewed = try validated(keys: keys)
        let commit = try keys.prepareRestore(reviewed)
        try store.replace(with: reviewed.preferences, beforePublish: commit)
    }

    static func read(from url: URL) throws -> Self {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else { throw Failure.invalid }
        let fd = Darwin.open(url.path, O_RDONLY | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= limit else {
            throw Failure.size
        }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw Failure.size }
        return try JSONDecoder().decode(Self.self, from: data)
    }

    func write(to url: URL, protecting launcher: URL) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else { throw Failure.invalid }
        let directory = launcher.deletingLastPathComponent().resolvingSymlinksInPath().path
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let destination = url.resolvingSymlinksInPath().path
        let manager = FileManager.default
        guard parent != directory, !parent.hasPrefix(directory + "/"),
              destination != directory, !destination.hasPrefix(directory + "/"),
              !manager.contentsEqualIdentity(url, launcher) else { throw Failure.protected }
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw Failure.size }
        try data.write(to: url, options: .atomic)
    }
}

private extension FileManager {
    func contentsEqualIdentity(_ first: URL, _ second: URL) -> Bool {
        var a = stat()
        var b = stat()
        return stat(first.path, &a) == 0 && stat(second.path, &b) == 0
            && a.st_dev == b.st_dev && a.st_ino == b.st_ino
    }
}
