import Darwin
import Foundation
import MaceyCore
import Observation

/// Persists `SnippetLibrary` as JSON, written atomically after every change. Holds the editor's
/// unsaved draft in memory only.
@MainActor
@Observable
public final class SnippetStore {
    public nonisolated static let defaultURL: URL = AppSupport.directory
        .appendingPathComponent("Snippets", isDirectory: true)
        .appendingPathComponent("snippets.json")

    @ObservationIgnored private let fileURL: URL

    public private(set) var library: SnippetLibrary
    /// The editor's unsaved fields; never written to disk.
    @ObservationIgnored public var draft: SnippetDraft?

    @ObservationIgnored var clipDraft: (clipID: UUID, draft: SnippetDraft)?
    @ObservationIgnored private var loadFailed = false

    public init(fileURL: URL = SnippetStore.defaultURL) {
        self.fileURL = fileURL
        do {
            library = try JSONDecoder().decode(SnippetLibrary.self, from: Data(contentsOf: fileURL))
        } catch CocoaError.fileReadNoSuchFile {
            library = SnippetLibrary()
            // A dangling link is an existing entry, even though its target is missing.
            loadFailed = (try? FileManager.default.destinationOfSymbolicLink(atPath: fileURL.path)) != nil
        } catch {
            library = SnippetLibrary()
            loadFailed = true
        }
    }

    @discardableResult
    public func save(_ snippet: Snippet) -> Bool {
        var candidate = library
        candidate.upsert(snippet)
        return persist(candidate)
    }

    @discardableResult
    public func remove(id: UUID) -> Bool {
        var candidate = library
        guard candidate.remove(id: id) != nil else { return false }
        return persist(candidate)
    }

    private func persist(_ candidate: SnippetLibrary) -> Bool {
        do {
            try commit(candidate)
            return true
        } catch {
            return false
        }
    }

    public func previewImport(from url: URL) throws -> [SnippetImportRow] {
        try SnippetTransfer.decode(Data(contentsOf: url), at: Date())
    }

    enum TransferError: Error {
        case invalidSelection
        case internalDestination
    }

    public func importRows(_ rows: [SnippetImportRow]) throws -> Int {
        guard let merged = SnippetTransfer.review(rows, against: library).merged else {
            throw TransferError.invalidSelection
        }
        try commit(merged)
        return rows.filter(\.included).count
    }

    public func exportSnippets(to url: URL) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        guard url.resolvingSymlinksInPath().standardizedFileURL != fileURL.resolvingSymlinksInPath().standardizedFileURL
        else { throw TransferError.internalDestination }
        // Case variants and hard links can name the same file even after resolving symlinks.
        if let internalID = try fileIdentity(fileURL),
           let destinationID = try fileIdentity(url), destinationID == internalID {
            throw TransferError.internalDestination
        }
        try SnippetTransfer.encode(library).write(to: url, options: .atomic)
    }

    private func fileIdentity(_ url: URL) throws -> (dev_t, ino_t)? {
        var info = stat()
        guard stat(url.path, &info) == 0 else {
            if errno == ENOENT { return nil }
            throw CocoaError(.fileReadUnknown)
        }
        return (info.st_dev, info.st_ino)
    }

    private func commit(_ candidate: SnippetLibrary) throws {
        guard !loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(candidate).write(to: fileURL, options: .atomic)
        library = candidate
    }
}
