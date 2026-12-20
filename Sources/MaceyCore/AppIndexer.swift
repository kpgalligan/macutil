import Foundation

/// Finds `.app` bundles under a set of roots, following symlinks.
public struct AppIndexer: Sendable {
    public static let defaultRoots: [URL] = [
        URL(fileURLWithPath: "/Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
        URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: true),
        URL(fileURLWithPath: "/System/Library/CoreServices/Applications", isDirectory: true),
    ]

    public let roots: [URL]

    public init(roots: [URL] = AppIndexer.defaultRoots) {
        self.roots = roots
    }

    public func scan() -> [AppEntry] {
        let fileManager = FileManager.default
        var seenResolvedPaths = Set<String>()
        var entries: [AppEntry] = []

        func resolvedDirectory(_ url: URL) -> String? {
            let resolved = url.resolvingSymlinksInPath().path
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: resolved, isDirectory: &isDirectory), isDirectory.boolValue else {
                return nil
            }
            return resolved
        }

        func isAppBundleName(_ url: URL) -> Bool {
            url.pathExtension.lowercased() == "app"
        }

        func add(_ url: URL, resolvedPath: String) {
            guard seenResolvedPaths.insert(resolvedPath).inserted else { return }
            var name = fileManager.displayName(atPath: url.path)
            // displayName can report `X.APP` as `X.APP.app`, so strip the suffix until it is gone.
            while name.count > 4, name.lowercased().hasSuffix(".app") {
                name = String(name.dropLast(4))
            }
            entries.append(AppEntry(name: name, url: url))
        }

        func walk(_ directory: URL, depth: Int) {
            guard let items = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return }
            for listed in items {
                // Keep the path as listed under `directory`; FileManager may hand back a resolved parent.
                let item = directory.appendingPathComponent(listed.lastPathComponent)
                guard let resolved = resolvedDirectory(item) else { continue }
                if isAppBundleName(item) {
                    add(item, resolvedPath: resolved)
                } else if depth < 1 {
                    walk(item, depth: depth + 1)
                }
            }
        }

        for root in roots {
            guard let resolved = resolvedDirectory(root) else { continue }
            if isAppBundleName(root) {
                add(root, resolvedPath: resolved)
            } else {
                walk(root, depth: 0)
            }
        }

        return entries.sorted { lhs, rhs in
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            return order == .orderedSame ? lhs.url.path < rhs.url.path : order == .orderedAscending
        }
    }
}
