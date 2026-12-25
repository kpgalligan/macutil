import Foundation
import MaceyCore
import Observation

/// Persists `SavedLayoutLibrary` as JSON, written atomically after every change.
@MainActor
@Observable
public final class SavedLayoutStore {
    public nonisolated static let defaultURL: URL = AppSupport.directory
        .appendingPathComponent("Windows", isDirectory: true)
        .appendingPathComponent("layouts.json")

    @ObservationIgnored private let fileURL: URL

    public private(set) var library: SavedLayoutLibrary
    /// The file exists but cannot be used. Every change is refused so the file is kept as it is.
    public private(set) var loadFailed = false

    public init(fileURL: URL = SavedLayoutStore.defaultURL) {
        self.fileURL = fileURL
        library = SavedLayoutLibrary()
        do {
            let loaded = try JSONDecoder().decode(SavedLayoutLibrary.self, from: Data(contentsOf: fileURL))
            if loaded.isValid {
                library = loaded
            } else {
                loadFailed = true
            }
        } catch CocoaError.fileReadNoSuchFile {
            // A dangling link is an existing entry, even though its target is missing.
            loadFailed = (try? FileManager.default.destinationOfSymbolicLink(atPath: fileURL.path)) != nil
        } catch {
            loadFailed = true
        }
    }

    /// nil when the library refuses the layout or the file cannot be written.
    @discardableResult
    public func add(name: String, windows: [SavedWindow], at date: Date) -> SavedLayout? {
        var candidate = library
        guard let layout = candidate.add(name: name, windows: windows, at: date), persist(candidate) else { return nil }
        return layout
    }

    @discardableResult
    public func replaceWindows(id: UUID, windows: [SavedWindow], at date: Date) -> Bool {
        var candidate = library
        return candidate.replaceWindows(id: id, windows: windows, at: date) && persist(candidate)
    }

    @discardableResult
    public func remove(id: UUID) -> Bool {
        var candidate = library
        return candidate.remove(id: id) != nil && persist(candidate)
    }

    private func persist(_ candidate: SavedLayoutLibrary) -> Bool {
        guard !loadFailed else { return false }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try JSONEncoder().encode(candidate).write(to: fileURL, options: .atomic)
            library = candidate
            return true
        } catch {
            return false
        }
    }
}
