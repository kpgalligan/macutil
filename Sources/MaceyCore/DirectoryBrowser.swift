import Foundation

/// Ordering, filtering and paths for the Browse Folders screen.
public enum DirectoryBrowser {
    public static let rowLimit = 100

    /// Folders first, then files; each group by `localizedStandardCompare` on `name`.
    public static func sorted(_ entries: [FileEntry]) -> [FileEntry] {
        entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// Blank query: `entries` unchanged. Otherwise entries whose `name` matches, best first, ties in input order.
    public static func filtered(_ entries: [FileEntry], query: String) -> [FileEntry] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return entries }
        return entries.enumerated().compactMap { offset, entry -> (offset: Int, entry: FileEntry, score: Int)? in
            FuzzyMatcher.score(query: query, candidate: entry.name).map { (offset, entry, $0) }
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
        .map(\.entry)
    }

    /// The enclosing folder, nil for "/".
    public static func parent(of directory: URL) -> URL? {
        guard directory.path != "/" else { return nil }
        return directory.deletingLastPathComponent()
    }

    /// `home` unless `path` is an absolute or `~` path; then the tilde-expanded, standardized file URL.
    public static func start(path: String, home: URL) -> URL {
        guard LauncherDestination.isPath(path) else { return home }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    /// The path with the home folder abbreviated to `~`.
    public static func displayPath(_ directory: URL) -> String {
        (directory.path as NSString).abbreviatingWithTildeInPath
    }
}
