import Darwin
import Foundation
import MaceyCore
import Observation

struct ScriptEntry: Hashable, Sendable {
    let url: URL
    var id: String { "script:" + url.path }

    var result: SearchResult {
        SearchResult(
            id: id,
            title: url.deletingPathExtension().lastPathComponent,
            subtitle: "Local script · \(url.lastPathComponent)",
            kind: .command,
            alias: nil,
            icon: .symbol(name: "terminal", tintHex: CommandCatalog.scriptCommands.tintHex),
            actions: [ResultAction(id: "open-script", title: "Open Script", effect: .pushScreen(.scriptInput, query: id))]
        )
    }
}

enum ScriptDiscovery {
    static func scan(_ directory: URL) async throws -> [ScriptEntry] {
        try validateDirectory(directory)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var entries: [ScriptEntry] = []
        for name in files {
            try Task.checkCancellation()
            let url = directory.appendingPathComponent(name)
            if eligible(url, in: directory) { entries.append(ScriptEntry(url: url)) }
        }
        return entries.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
    }

    static func validate(_ url: URL, in directory: URL) throws {
        try validateDirectory(directory)
        guard eligible(url, in: directory) else { throw CocoaError(.fileReadNoPermission) }
    }

    private static func validateDirectory(_ directory: URL) throws {
        guard directory.isFileURL, directory.path.hasPrefix("/"), !directory.path.utf8.contains(0),
              directory.resolvingSymlinksInPath().path == directory.path else {
            throw CocoaError(.fileReadInvalidFileName)
        }
    }

    private static func eligible(_ url: URL, in directory: URL) -> Bool {
        guard url.isFileURL, url.pathExtension == "sh", !url.lastPathComponent.hasPrefix("."),
              !url.path.utf8.contains(0), url.deletingLastPathComponent().path == directory.path else {
            return false
        }
        let fresh = URL(fileURLWithPath: url.path, isDirectory: false)
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
            && access(url.path, R_OK) == 0
            && info.st_flags & UInt32(UF_HIDDEN) == 0
            && (try? fresh.resourceValues(forKeys: [.isHiddenKey]).isHidden) == false
    }
}

@MainActor
@Observable
public final class ScriptStore {
    private static let key = "scripts.directory"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let scan: @Sendable (URL) async throws -> [ScriptEntry]
    @ObservationIgnored private(set) var refreshTask: Task<Void, Never>?
    @ObservationIgnored var onChange: (@MainActor ([SearchResult]) -> Void)?

    private(set) var directory: URL?
    private(set) var entries: [ScriptEntry] = []
    private(set) var isLoading = false
    private(set) var notice: String?

    init(
        defaults: UserDefaults = .standard,
        scan: @escaping @Sendable (URL) async throws -> [ScriptEntry] = ScriptDiscovery.scan
    ) {
        self.defaults = defaults
        self.scan = scan
        if let path = defaults.string(forKey: Self.key), path.hasPrefix("/"), !path.utf8.contains(0) {
            let url = URL(fileURLWithPath: path, isDirectory: true)
            if url.path == path { directory = url }
        }
    }

    func setDirectory(_ url: URL?) {
        refreshTask?.cancel()
        if let url, url.isFileURL, url.path.hasPrefix("/"), !url.path.utf8.contains(0) {
            directory = URL(fileURLWithPath: url.resolvingSymlinksInPath().path, isDirectory: true)
        } else {
            directory = nil
        }
        if let directory {
            defaults.set(directory.path, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
        entries = []
        onChange?([])
        refresh()
    }

    func refresh() {
        refreshTask?.cancel()
        refreshTask = nil
        notice = nil
        isLoading = false
        guard let directory else { return }
        isLoading = true
        let scan = self.scan
        refreshTask = Task { [weak self] in
            let found: [ScriptEntry]?
            do {
                found = try await scan(directory)
            } catch {
                found = nil
            }
            guard let self, !Task.isCancelled else { return }
            self.entries = found ?? []
            self.notice = found == nil ? "Cannot read the script folder. Check Settings → General." : nil
            self.isLoading = false
            self.refreshTask = nil
            self.onChange?(self.entries.map(\.result))
        }
    }
}
