import CryptoKit
import Foundation
import MaceyCore
import Observation

/// Persists `ClipboardHistory` as JSON, written atomically after every change, with images as
/// PNG files beside it. Records nothing while clipboard history is off.
@MainActor
@Observable
public final class ClipboardStore {
    public nonisolated static let defaultDirectory: URL = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Macey", isDirectory: true)
        .appendingPathComponent("Clipboard", isDirectory: true)
    public static let enabledDefaultsKey = "clipboard.enabled"
    public static let maxImageBytes = 10_000_000

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults

    public private(set) var history: ClipboardHistory
    private var storedEnabled: Bool

    public init(directory: URL = ClipboardStore.defaultDirectory, defaults: UserDefaults = .standard) {
        self.directory = directory
        self.defaults = defaults
        self.storedEnabled = defaults.bool(forKey: Self.enabledDefaultsKey)
        let fileURL = directory.appendingPathComponent("history.json")
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(ClipboardHistory.self, from: data) {
            history = decoded
        } else {
            history = ClipboardHistory()
        }
    }

    /// Off by default; the history is kept when it is turned off.
    public var isEnabled: Bool {
        get { storedEnabled }
        set {
            storedEnabled = newValue
            defaults.set(newValue, forKey: Self.enabledDefaultsKey)
        }
    }

    private var historyURL: URL {
        directory.appendingPathComponent("history.json")
    }

    private var imagesDirectory: URL {
        directory.appendingPathComponent("Images", isDirectory: true)
    }

    public func record(_ payload: ClipPayload, source: FrontApp?, at date: Date) {
        guard isEnabled else { return }
        let item: ClipItem
        switch payload {
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.count <= ClipboardHistory.maxTextLength
            else { return }
            item = ClipItem(
                kind: ClipClassifier.kind(of: text, sourceBundleID: source?.bundleID),
                text: text,
                sourceApp: source?.name,
                copiedAt: date
            )
        case .files(let paths):
            guard !paths.isEmpty else { return }
            item = ClipItem(kind: .file, text: paths.joined(separator: "\n"), sourceApp: source?.name, copiedAt: date)
        case .image(let png, let width, let height):
            guard png.count <= Self.maxImageBytes else { return }
            let name = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined() + ".png"
            do {
                try writeImageIfAbsent(png, name: name)
            } catch {
                NSLog("Macey: could not save clipboard image: \(error)")
                return
            }
            item = ClipItem(
                kind: .image,
                text: "",
                imageFile: name,
                pixelWidth: width,
                pixelHeight: height,
                sourceApp: source?.name,
                copiedAt: date
            )
        }
        let evicted = history.insert(item)
        deleteUnreferencedImages(of: evicted)
        save()
    }

    /// What pasting `item` puts on the pasteboard; nil when its image file is missing or unreadable.
    public func payload(for item: ClipItem) -> ClipPayload? {
        switch item.kind {
        case .image:
            guard let url = imageURL(for: item), let data = try? Data(contentsOf: url) else { return nil }
            return .image(png: data, width: item.pixelWidth ?? 0, height: item.pixelHeight ?? 0)
        case .file:
            return .files(item.filePaths)
        default:
            return .text(item.text)
        }
    }

    public func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFile else { return nil }
        return imagesDirectory.appendingPathComponent(name)
    }

    public func setPinned(_ pinned: Bool, id: UUID) {
        history.setPinned(pinned, id: id)
        save()
    }

    public func remove(id: UUID) {
        guard let removed = history.remove(id: id) else { return }
        deleteUnreferencedImages(of: [removed])
        save()
    }

    public func clearUnpinned() {
        let removed = history.removeUnpinned()
        deleteUnreferencedImages(of: removed)
        save()
    }

    // MARK: - Private

    private func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private func writeImageIfAbsent(_ png: Data, name: String) throws {
        try createDirectory(imagesDirectory)
        let url = imagesDirectory.appendingPathComponent(name)
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try png.write(to: url, options: .atomic)
    }

    private func deleteUnreferencedImages(of removed: [ClipItem]) {
        let referenced = Set(history.items.compactMap(\.imageFile))
        for name in Set(removed.compactMap(\.imageFile)) where !referenced.contains(name) {
            try? FileManager.default.removeItem(at: imagesDirectory.appendingPathComponent(name))
        }
    }

    private func save() {
        do {
            try createDirectory(directory)
            let data = try JSONEncoder().encode(history)
            try data.write(to: historyURL, options: .atomic)
        } catch {
            NSLog("Macey: could not save clipboard history: \(error)")
        }
    }
}
