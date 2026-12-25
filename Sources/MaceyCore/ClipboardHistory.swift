import Foundation

public enum ClipboardRetention: Int, CaseIterable, Sendable {
    case noAgeLimit = 0
    case oneDay = 1
    case sevenDays = 7
    case thirtyDays = 30
    case ninetyDays = 90
}

public enum ClipKind: String, Codable, Hashable, CaseIterable, Sendable {
    case text
    case code
    case link
    case image
    case color
    case file

    public var label: String {
        switch self {
        case .text: return "Text"
        case .code: return "Code"
        case .link: return "Link"
        case .image: return "Image"
        case .color: return "Color"
        case .file: return "File"
        }
    }

    public var symbol: String {
        switch self {
        case .text: return "text.alignleft"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .link: return "link"
        case .image: return "photo"
        case .color: return "paintpalette"
        case .file: return "doc"
        }
    }

    public var tintHex: String {
        switch self {
        case .text: return "#5b6472"
        case .code: return "#4a4a52"
        case .link: return "#2f6fd0"
        case .image: return "#8a3f9c"
        case .color: return "#5b6472"
        case .file: return "#2a7a8c"
        }
    }
}

public enum ClipFilter: String, Hashable, CaseIterable, Sendable {
    case all
    case text
    case links
    case images
    case colors
    case files

    public var label: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .links: return "Links"
        case .images: return "Images"
        case .colors: return "Colors"
        case .files: return "Files"
        }
    }

    public func matches(_ kind: ClipKind) -> Bool {
        switch self {
        case .all: return true
        case .text: return kind == .text || kind == .code
        case .links: return kind == .link
        case .images: return kind == .image
        case .colors: return kind == .color
        case .files: return kind == .file
        }
    }
}

/// What one copy put on the pasteboard: plain text, file paths, or one image as PNG.
public enum ClipPayload: Hashable, Sendable {
    case text(String)
    case files([String])
    case image(png: Data, width: Int, height: Int)
}

/// One recorded copy. `text` holds the string for text, code, link and colour, the paths joined
/// by newlines for files, and is empty for images; `imageFile` is `<sha256>.png` for images.
public struct ClipItem: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var kind: ClipKind
    public var text: String
    public var imageFile: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var sourceApp: String?
    public var copiedAt: Date
    public var pinned: Bool

    public init(
        id: UUID = UUID(),
        kind: ClipKind,
        text: String,
        imageFile: String? = nil,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        sourceApp: String? = nil,
        copiedAt: Date,
        pinned: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFile = imageFile
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sourceApp = sourceApp
        self.copiedAt = copiedAt
        self.pinned = pinned
    }
}

public struct ClipDetail: Hashable, Sendable {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct ClipSection: Hashable, Sendable {
    public let title: String
    public let items: [ClipItem]

    public init(title: String, items: [ClipItem]) {
        self.title = title
        self.items = items
    }
}

extension ClipItem {
    private static let rowTitleLimit = 120

    public var snippetText: String? {
        guard kind != .image, kind != .file,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    /// Two items with the same key are the same copy.
    public var contentKey: String {
        switch kind {
        case .image:
            return "image:\(imageFile ?? "")"
        case .file:
            return "file:\(text)"
        default:
            return "text:\(text)"
        }
    }

    public var rowTitle: String {
        switch kind {
        case .image:
            return "Image \(pixelWidth ?? 0) x \(pixelHeight ?? 0)"
        case .file:
            let paths = filePaths
            guard let first = paths.first else { return "" }
            let abbreviated = (first as NSString).abbreviatingWithTildeInPath
            return paths.count > 1 ? "\(abbreviated) and \(paths.count - 1) more" : abbreviated
        default:
            let collapsed = text
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            return String(collapsed.prefix(Self.rowTitleLimit))
        }
    }

    public var filePaths: [String] {
        guard kind == .file else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    public var colorHex: String? {
        guard kind == .color else { return nil }
        return ClipClassifier.colorHex(text)
    }

    public var rgbLabel: String? {
        guard let hex = colorHex, let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return "rgb(\((value >> 16) & 0xff), \((value >> 8) & 0xff), \(value & 0xff))"
    }

    public func timeLabel(calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: copiedAt)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    public func details(now: Date, calendar: Calendar) -> [ClipDetail] {
        var details = [
            ClipDetail(label: "Source app", value: sourceApp ?? "Unknown"),
            ClipDetail(label: "Copied at", value: copiedAtLabel(now: now, calendar: calendar)),
            ClipDetail(label: "Type", value: kind.label),
        ]
        switch kind {
        case .image:
            details.append(ClipDetail(label: "Dimensions", value: "\(pixelWidth ?? 0) x \(pixelHeight ?? 0)"))
        case .file:
            details.append(ClipDetail(label: "Items", value: String(filePaths.count)))
        default:
            details.append(ClipDetail(label: "Characters", value: String(text.count)))
        }
        return details
    }

    private func copiedAtLabel(now: Date, calendar: Calendar) -> String {
        let time = timeLabel(calendar: calendar)
        switch ClipDay(of: copiedAt, now: now, calendar: calendar) {
        case .today:
            return "Today, \(time)"
        case .yesterday:
            return "Yesterday, \(time)"
        case .earlier:
            let parts = calendar.dateComponents([.day, .month, .year], from: copiedAt)
            let months = calendar.shortMonthSymbols
            let monthIndex = (parts.month ?? 1) - 1
            let month = months.indices.contains(monthIndex) ? months[monthIndex] : ""
            return "\(parts.day ?? 0) \(month) \(parts.year ?? 0), \(time)"
        }
    }
}

private enum ClipDay {
    case today
    case yesterday
    case earlier

    init(of date: Date, now: Date, calendar: Calendar) {
        if calendar.isDate(date, inSameDayAs: now) {
            self = .today
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                  calendar.isDate(date, inSameDayAs: yesterday) {
            self = .yesterday
        } else {
            self = .earlier
        }
    }
}

public enum ClipClassifier {
    public static let codeBundleIDs: Set<String> = [
        "com.apple.dt.Xcode",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.microsoft.VSCode",
        "dev.zed.Zed",
        "com.sublimetext.4",
        "com.mitchellh.ghostty",
        "dev.warp.Warp-Stable",
    ]

    private static let codeEndings: Set<Character> = ["{", "}", ";", "(", ")"]

    public static func kind(of text: String, sourceBundleID: String?) -> ClipKind {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if colorHex(trimmed) != nil {
            return .color
        }
        if isLink(trimmed) {
            return .link
        }
        if let bundleID = sourceBundleID,
           codeBundleIDs.contains(bundleID) || bundleID.hasPrefix("com.jetbrains.") {
            return .code
        }
        if looksLikeCode(trimmed) {
            return .code
        }
        return .text
    }

    /// The uppercase `#RRGGBB` form of `#rgb` or `#rrggbb`, else nil.
    public static func colorHex(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let digits = trimmed.dropFirst()
        guard digits.count == 3 || digits.count == 6,
              digits.allSatisfy({ $0.isASCII && $0.isHexDigit })
        else { return nil }
        let expanded = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
        return "#" + expanded.uppercased()
    }

    private static func isLink(_ text: String) -> Bool {
        guard !text.isEmpty, !text.contains(where: { $0.isWhitespace }),
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { return false }
        return true
    }

    private static func looksLikeCode(_ text: String) -> Bool {
        let lines = text
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline })
            .filter { !$0.allSatisfy(\.isWhitespace) }
        guard lines.count >= 2 else { return false }
        let matching = lines.filter { line in
            if line.hasPrefix("\t") || line.hasPrefix("  ") { return true }
            let end = line.reversed().first { !$0.isWhitespace }
            return end.map { codeEndings.contains($0) } ?? false
        }.count
        return matching >= 2 && matching * 2 >= lines.count
    }
}

/// Recorded copies, newest first. Holds at most `unpinnedLimit` unpinned items.
public struct ClipboardHistory: Codable, Equatable, Sendable {
    public static let unpinnedLimit = 200
    public static let maxTextLength = 100_000

    public private(set) var items: [ClipItem]

    public init() {
        items = []
    }

    /// Puts `item` first, merging it with an earlier copy of the same content.
    /// Returns the unpinned items dropped to stay within the limit.
    @discardableResult
    public mutating func insert(_ item: ClipItem) -> [ClipItem] {
        var item = item
        if let index = items.firstIndex(where: { $0.contentKey == item.contentKey }) {
            let existing = items.remove(at: index)
            item = ClipItem(
                id: existing.id,
                kind: item.kind,
                text: item.text,
                imageFile: item.imageFile,
                pixelWidth: item.pixelWidth,
                pixelHeight: item.pixelHeight,
                sourceApp: item.sourceApp,
                copiedAt: item.copiedAt,
                pinned: existing.pinned
            )
        }
        items.insert(item, at: 0)

        var evicted: [ClipItem] = []
        var unpinned = items.filter { !$0.pinned }.count
        var index = items.count - 1
        while unpinned > Self.unpinnedLimit, index >= 0 {
            if !items[index].pinned {
                evicted.append(items.remove(at: index))
                unpinned -= 1
            }
            index -= 1
        }
        return evicted
    }

    @discardableResult
    public mutating func remove(id: UUID) -> ClipItem? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items.remove(at: index)
    }

    public mutating func setPinned(_ pinned: Bool, id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned = pinned
    }

    @discardableResult
    public mutating func removeUnpinned() -> [ClipItem] {
        let removed = items.filter { !$0.pinned }
        items.removeAll { !$0.pinned }
        return removed
    }

    public mutating func removeExpired(retention: ClipboardRetention, now: Date) -> [ClipItem] {
        guard retention != .noAgeLimit else { return [] }
        let seconds = TimeInterval(retention.rawValue) * 86_400
        func isExpired(_ item: ClipItem) -> Bool {
            !item.pinned && now.timeIntervalSince(item.copiedAt) >= seconds
        }
        let expired = items.filter(isExpired)
        if !expired.isEmpty { items.removeAll(where: isExpired) }
        return expired
    }

    /// `Pinned`, then the unpinned items by day: `Today`, `Yesterday`, `Earlier`. Empty sections are left out.
    public func sections(query: String, filter: ClipFilter, now: Date, calendar: Calendar) -> [ClipSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let kept = items.filter { item in
            guard filter.matches(item.kind) else { return false }
            guard !needle.isEmpty else { return true }
            return item.text.range(of: needle, options: .caseInsensitive) != nil
                || (item.sourceApp?.range(of: needle, options: .caseInsensitive) != nil)
                || item.kind.label.range(of: needle, options: .caseInsensitive) != nil
        }

        var pinned: [ClipItem] = []
        var today: [ClipItem] = []
        var yesterday: [ClipItem] = []
        var earlier: [ClipItem] = []
        for item in kept {
            if item.pinned {
                pinned.append(item)
                continue
            }
            switch ClipDay(of: item.copiedAt, now: now, calendar: calendar) {
            case .today: today.append(item)
            case .yesterday: yesterday.append(item)
            case .earlier: earlier.append(item)
            }
        }
        return [
            ClipSection(title: "Pinned", items: pinned),
            ClipSection(title: "Today", items: today),
            ClipSection(title: "Yesterday", items: yesterday),
            ClipSection(title: "Earlier", items: earlier),
        ].filter { !$0.items.isEmpty }
    }
}
