import CryptoKit
import Darwin
import Foundation
import MaceyCore
import Observation

/// Persists `ClipboardHistory` as JSON, written atomically after every change, with images as
/// PNG files beside it. Records nothing while clipboard history is off.
@MainActor
@Observable
public final class ClipboardStore {
    public nonisolated static let defaultDirectory: URL = AppSupport.directory
        .appendingPathComponent("Clipboard", isDirectory: true)
    public static let enabledDefaultsKey = "clipboard.enabled"
    public static let maxImageBytes = 10_000_000

    private static let retentionKey = "clipboard.retentionDays"
    private static let exclusionsKey = "clipboard.excludedBundleIDs"

    @ObservationIgnored let now: @MainActor () -> Date
    @ObservationIgnored var onCapturePolicyChange: (@MainActor () -> Void)?
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults

    public private(set) var history: ClipboardHistory
    private var storedEnabled: Bool

    public private(set) var excludedBundleIDs: Set<String>
    public var retention: ClipboardRetention {
        didSet {
            guard retention != oldValue else { return }
            defaults.set(retention.rawValue, forKey: Self.retentionKey)
            pruneExpired()
        }
    }

    public init(
        directory: URL = ClipboardStore.defaultDirectory,
        defaults: UserDefaults = .standard,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.now = now
        retention = ClipboardRetention(rawValue: defaults.integer(forKey: Self.retentionKey)) ?? .noAgeLimit
        let ids = defaults.stringArray(forKey: Self.exclusionsKey) ?? []
        excludedBundleIDs = Set(ids.map(Self.normalizedID).filter { !$0.isEmpty })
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
        pruneExpired()
    }

    /// Off by default; the history is kept when it is turned off.
    public var isEnabled: Bool {
        get { storedEnabled }
        set {
            guard newValue != storedEnabled else { return }
            storedEnabled = newValue
            defaults.set(newValue, forKey: Self.enabledDefaultsKey)
            onCapturePolicyChange?()
        }
    }

    private static func normalizedID(_ id: String) -> String {
        id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public func setExcluded(_ excluded: Bool, bundleID: String) {
        let id = Self.normalizedID(bundleID)
        guard !id.isEmpty, excludedBundleIDs.contains(id) != excluded else { return }
        if excluded {
            excludedBundleIDs.insert(id)
        } else {
            excludedBundleIDs.remove(id)
        }
        defaults.set(excludedBundleIDs.sorted(), forKey: Self.exclusionsKey)
        onCapturePolicyChange?()
    }

    public func isExcluded(_ source: FrontApp?) -> Bool {
        guard !excludedBundleIDs.isEmpty else { return false }
        let id = Self.normalizedID(source?.bundleID ?? "")
        return id.isEmpty || excludedBundleIDs.contains(id)
    }

    public func pruneExpired() {
        guard retention != .noAgeLimit else { return }
        var candidate = history
        let removed = candidate.removeExpired(retention: retention, now: now())
        if !removed.isEmpty { commit(candidate, removed: removed) }
    }

    private var historyURL: URL {
        directory.appendingPathComponent("history.json")
    }

    private var imagesDirectory: URL {
        directory.appendingPathComponent("Images", isDirectory: true)
    }

    public func record(_ payload: ClipPayload, source: FrontApp?, at date: Date) {
        guard isEnabled, !isExcluded(source) else { return }
        var createdImage: String?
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
                if try writeImageIfAbsent(png, name: name) { createdImage = name }
            } catch {
                NSLog("Cut and Run: could not save clipboard image")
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
        var candidate = history
        var removed = candidate.insert(item)
        removed += candidate.removeExpired(retention: retention, now: now())
        commit(candidate, removed: removed, createdImage: createdImage)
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
        return regularImage(named: name)
    }

    public func setPinned(_ pinned: Bool, id: UUID) {
        guard let item = history.items.first(where: { $0.id == id }), item.pinned != pinned else { return }
        var candidate = history
        candidate.setPinned(pinned, id: id)
        let removed = candidate.removeExpired(retention: retention, now: now())
        commit(candidate, removed: removed)
    }

    public func remove(id: UUID) {
        var candidate = history
        guard let removed = candidate.remove(id: id) else { return }
        commit(candidate, removed: [removed])
    }

    public func clearUnpinned() {
        var candidate = history
        let removed = candidate.removeUnpinned()
        if !removed.isEmpty { commit(candidate, removed: removed) }
    }

    // MARK: - Private

    private func createDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    /// Inspect the directory entry itself, including dangling symlinks.
    private func fileType(_ url: URL) -> mode_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return info.st_mode & S_IFMT
    }

    private func regularImage(named name: String) -> URL? {
        guard name.utf8.count == 68, name.hasSuffix(".png"),
              name.utf8.prefix(64).allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              fileType(imagesDirectory) == S_IFDIR else { return nil }
        let url = imagesDirectory.appendingPathComponent(name)
        return fileType(url) == S_IFREG ? url : nil
    }

    private func writeImageIfAbsent(_ png: Data, name: String) throws -> Bool {
        if fileType(imagesDirectory) == nil { try createDirectory(imagesDirectory) }
        guard fileType(imagesDirectory) == S_IFDIR else { throw CocoaError(.fileWriteUnknown) }
        let url = imagesDirectory.appendingPathComponent(name)
        if let type = fileType(url) {
            guard type == S_IFREG else { throw CocoaError(.fileWriteUnknown) }
            return false
        }
        try png.write(to: url, options: .withoutOverwriting)
        return true
    }

    @discardableResult
    private func commit(_ candidate: ClipboardHistory, removed: [ClipItem], createdImage: String? = nil) -> Bool {
        do {
            try createDirectory(directory)
            try JSONEncoder().encode(candidate).write(to: historyURL, options: .atomic)
        } catch {
            if let createdImage { deleteUnreferencedImages([createdImage]) }
            NSLog("Cut and Run: could not save clipboard history")
            return false
        }
        history = candidate
        deleteUnreferencedImages(Set(removed.filter { $0.kind == .image }.compactMap(\.imageFile)))
        return true
    }

    private func deleteUnreferencedImages(_ names: Set<String>) {
        guard !names.isEmpty else { return }
        let referenced = Set(history.items.compactMap(\.imageFile))
        for name in names.subtracting(referenced) {
            if let url = regularImage(named: name) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
