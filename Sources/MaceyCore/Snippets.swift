import Foundation

/// A saved piece of text, inserted from Search Snippets or by typing its keyword.
public struct Snippet: Codable, Hashable, Identifiable, Sendable {
    public static let maxKeywordLength = 32
    public static let defaultFolder = "General"
    public static let symbol = "text.alignleft"

    private static let palette = ["#2f6fd0", "#1f7a54", "#6b4fc4", "#a8482a", "#2a7a8c", "#8a3f9c"]

    public let id: UUID
    public var name: String
    /// Empty when the snippet has no keyword.
    public var keyword: String
    public var folder: String
    public var body: String
    public var modifiedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        keyword: String,
        folder: String,
        body: String,
        modifiedAt: Date
    ) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.folder = folder
        self.body = body
        self.modifiedAt = modifiedAt
    }

    /// The folder's tile colour, stable for a folder name in any case.
    public var tintHex: String {
        let sum = folder.lowercased().unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Self.palette[sum % Self.palette.count]
    }

    /// `Jan 15, 2027`.
    public func modifiedLabel(calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.day, .month, .year], from: modifiedAt)
        let months = calendar.shortMonthSymbols
        let monthIndex = (parts.month ?? 1) - 1
        let month = months.indices.contains(monthIndex) ? months[monthIndex] : ""
        return "\(month) \(parts.day ?? 0), \(parts.year ?? 0)"
    }

    /// Trimmed name, keyword and folder, `General` for a blank folder, `\n` line endings.
    public func normalized() -> Snippet {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = folder.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.folder = folder.isEmpty ? Self.defaultFolder : folder
        copy.body = body.replacingOccurrences(of: "\r\n", with: "\n")
        return copy
    }
}

/// The editor's unsaved fields. `snippetID` is nil for a new snippet.
public struct SnippetDraft: Hashable, Sendable {
    public var snippetID: UUID?
    public var name: String
    public var keyword: String
    public var folder: String
    public var body: String

    public init(snippetID: UUID?, name: String, keyword: String, folder: String, body: String) {
        self.snippetID = snippetID
        self.name = name
        self.keyword = keyword
        self.folder = folder
        self.body = body
    }
}

public struct SnippetSection: Hashable, Sendable {
    public let title: String
    public let items: [Snippet]

    public init(title: String, items: [Snippet]) {
        self.title = title
        self.items = items
    }
}

/// Every saved snippet, in the order they were added.
public struct SnippetLibrary: Codable, Equatable, Sendable {
    public private(set) var snippets: [Snippet]

    public init() {
        snippets = []
    }

    /// Normalizes `snippet`, then replaces the one with its id or appends it.
    public mutating func upsert(_ snippet: Snippet) {
        let normalized = snippet.normalized()
        if let index = snippets.firstIndex(where: { $0.id == normalized.id }) {
            snippets[index] = normalized
        } else {
            snippets.append(normalized)
        }
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Snippet? {
        guard let index = snippets.firstIndex(where: { $0.id == id }) else { return nil }
        return snippets.remove(at: index)
    }

    public func snippet(id: UUID) -> Snippet? {
        snippets.first { $0.id == id }
    }

    public func snippet(keyword: String) -> Snippet? {
        guard !keyword.isEmpty else { return nil }
        return snippets.first { $0.keyword == keyword }
    }

    /// The non-empty keywords.
    public var keywords: [String] {
        snippets.map(\.keyword).filter { !$0.isEmpty }
    }

    /// The folder of the most recently modified snippet, else `General`.
    public var suggestedFolder: String {
        snippets.max { $0.modifiedAt < $1.modifiedAt }?.folder ?? Snippet.defaultFolder
    }

    /// Snippets whose name, keyword or folder contains the trimmed query, grouped by folder;
    /// folders and names in case-insensitive order.
    public func sections(query: String) -> [SnippetSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = needle.isEmpty ? snippets : snippets.filter { snippet in
            snippet.name.localizedCaseInsensitiveContains(needle)
                || snippet.keyword.localizedCaseInsensitiveContains(needle)
                || snippet.folder.localizedCaseInsensitiveContains(needle)
        }
        let grouped = Dictionary(grouping: matches, by: \.folder)
        let folders = grouped.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return folders.map { folder in
            let items = (grouped[folder] ?? []).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            return SnippetSection(title: folder, items: items)
        }
    }

    /// Why `keyword` cannot be saved for the snippet `id`, nil when it can (or is empty).
    public func keywordProblem(_ keyword: String, excluding id: UUID?) -> String? {
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty {
            return nil
        }
        if keyword.contains(where: \.isWhitespace) {
            return "A keyword cannot contain spaces."
        }
        if keyword.count < 2 {
            return "A keyword needs at least 2 characters."
        }
        if keyword.count > Snippet.maxKeywordLength {
            return "A keyword can have at most \(Snippet.maxKeywordLength) characters."
        }
        for other in snippets where other.id != id && !other.keyword.isEmpty {
            if Self.clash(keyword, other.keyword) {
                return "This keyword clashes with \(other.keyword) (\(other.name))."
            }
        }
        return nil
    }

    /// Equal, or one occurs inside the other with its last character dropped, so typing the
    /// longer one would expand the shorter one first.
    private static func clash(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        return String(b.dropLast()).contains(a) || String(a.dropLast()).contains(b)
    }
}
