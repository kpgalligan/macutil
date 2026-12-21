import Foundation
import MaceyCore
import Observation

/// Persists `SnippetLibrary` as JSON, written atomically after every change. Holds the editor's
/// unsaved draft in memory only.
@MainActor
@Observable
public final class SnippetStore {
    public nonisolated static let defaultURL: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Macey", isDirectory: true)
        .appendingPathComponent("Snippets", isDirectory: true)
        .appendingPathComponent("snippets.json")

    @ObservationIgnored private let fileURL: URL

    public private(set) var library: SnippetLibrary
    /// The editor's unsaved fields; never written to disk.
    @ObservationIgnored public var draft: SnippetDraft?

    public init(fileURL: URL = SnippetStore.defaultURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(SnippetLibrary.self, from: data) {
            library = decoded
        } else {
            library = SnippetLibrary()
        }
    }

    public func save(_ snippet: Snippet) {
        library.upsert(snippet)
        write()
    }

    public func remove(id: UUID) {
        guard library.remove(id: id) != nil else { return }
        write()
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try JSONEncoder().encode(library)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Macey: could not save snippets: \(error)")
        }
    }
}
