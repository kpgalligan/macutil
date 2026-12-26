import Foundation

public enum RootContent: Equatable, Sendable {
    case calculator(expression: String, result: String)
    case sections([ResultSection])
}

/// Turns a root query into sections or a calculator answer.
public struct RootSearch: Sendable {
    public static let resultLimit = 50
    public static let suggestionLimit = 4

    public let apps: [AppEntry]
    public let commands: [CommandDescriptor]
    public let usage: UsageHistory

    public let preferences: LauncherPreferences
    public let scriptResults: [SearchResult]

    public init(
        apps: [AppEntry], commands: [CommandDescriptor], usage: UsageHistory,
        preferences: LauncherPreferences = .init(), scriptResults: [SearchResult] = []
    ) {
        self.apps = apps
        self.commands = commands
        self.usage = usage
        self.preferences = preferences
        self.scriptResults = scriptResults
    }

    /// Dotted filenames and bare domains can look identical. Keep local search for both.
    private enum Input {
        case calculator(String)
        case path
        case dedicated(SearchResult)
        case ordinary(direct: SearchResult?)
    }

    private func input(_ text: String, now: Date) -> Input {
        if LauncherDestination.isPath(text) { return .path }
        if let url = LauncherDestination.webURL(text) {
            let row = SearchResult.web(url)
            return text.contains(where: { ":/?#".contains($0) }) ? .dedicated(row) : .ordinary(direct: row)
        }
        let parts = text.split(maxSplits: 1, whereSeparator: \.isWhitespace)
        if parts.count == 2,
           let link = preferences.quicklinks.first(where: { $0.isTemplate && $0.alias == parts[0].lowercased() }),
           let result = SearchResult.quicklink(link, argument: String(parts[1])) {
            return .dedicated(result)
        }
        if let answer = Calculator.evaluate(text, now: now) { return .calculator(answer) }
        return .ordinary(direct: nil)
    }

    public func shouldSearchFiles(for query: String) -> Bool {
        shouldSearchFiles(for: query, now: Date())
    }

    public func shouldSearchFiles(for query: String, now: Date) -> Bool {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        switch input(text, now: now) {
        case .path: return true
        case .ordinary: return text.count >= 2
        default: return false
        }
    }

    private var candidates: [SearchResult] {
        let hidden = Set(preferences.hiddenResultIDs)
        return commands.filter { $0.listedInRoot && !hidden.contains($0.id) }
            .map { .command($0, preferences: preferences) }
            + apps.filter { !hidden.contains(HotKeyAction.app($0).id) }.map { .app($0, preferences: preferences) }
            + preferences.quicklinks.compactMap { .quicklink($0, argument: nil) }
    }

    public func canLearn(_ result: SearchResult) -> Bool {
        switch result.kind {
        case .app: return apps.contains { HotKeyAction.app($0).id == result.id }
        case .command: return CommandCatalog.all.contains { $0.listedInRoot && $0.id == result.id }
        case .quicklink: return preferences.quicklinks.contains { $0.resultID == result.id && !$0.isTemplate }
        case .file, .folder, .url, .window: return false
        }
    }

    public func content(
        for query: String, files: [FileEntry], now: Date, preferredID: String? = nil
    ) -> RootContent {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .sections(emptyQuerySections()) }
        var rows: [SearchResult] = []
        switch input(trimmed, now: now) {
        case .calculator(let answer):
            return .calculator(expression: trimmed, result: answer)
        case .dedicated(let result):
            return .sections([ResultSection(title: "Results", results: [result])])
        case .path:
            guard let file = files.first else { return .sections([]) }
            return .sections([ResultSection(title: "Path", results: [.file(file)])])
        case .ordinary(let direct):
            if let direct { rows.append(direct) }
        }

        let lowered = trimmed.lowercased()
        var aliasHits: [SearchResult] = []
        var scored: [(result: SearchResult, score: Int)] = []
        for result in candidates + scriptResults {
            if result.alias?.lowercased() == lowered {
                aliasHits.append(result)
            } else if let score = FuzzyMatcher.score(query: trimmed, candidate: result.title) {
                scored.append((result, score + usage.boost(for: result.id, now: now)))
            }
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.result.title.localizedCaseInsensitiveCompare(rhs.result.title) == .orderedAscending
        }

        if let preferredID, let index = scored.firstIndex(where: {
            $0.result.id == preferredID && canLearn($0.result)
        }) {
            let preferred = scored.remove(at: index)
            scored.insert(preferred, at: 0)
        }
        let matched = aliasHits + scored.map(\.result)
        var seen = Set(rows.map(\.id))
        rows += matched.filter { seen.insert($0.id).inserted }
        for file in files {
            let result = SearchResult.file(file)
            if seen.insert(result.id).inserted {
                rows.append(result)
            }
        }

        var sections: [ResultSection] = []
        if !rows.isEmpty {
            sections.append(ResultSection(title: "Results", results: Array(rows.prefix(Self.resultLimit))))
        }
        if matched.isEmpty {
            let fallbacks = preferences.effectiveFallbacks(in: commands).map { SearchResult.fallback($0, query: trimmed) }
            if !fallbacks.isEmpty {
                sections.append(ResultSection(title: "Use \"\(trimmed)\" with", results: fallbacks))
            }
        }
        return .sections(sections)
    }

    private func emptyQuerySections() -> [ResultSection] {
        let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pinned = Set<String>()
        let favorites = preferences.favorites.compactMap { pinned.insert($0).inserted ? byID[$0] : nil }
        let remaining = byID.filter { $0.value.kind == .app && !pinned.contains($0.key) }
        var suggestions = Array(usage.mostRecent(limit: usage.records.count)
            .compactMap { remaining[$0] }.prefix(Self.suggestionLimit))
        if suggestions.isEmpty {
            suggestions = Array(remaining.values.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }.prefix(Self.suggestionLimit))
        }

        var sections: [ResultSection] = []
        if !favorites.isEmpty {
            sections.append(ResultSection(title: "Favorites", results: favorites))
        }
        if !suggestions.isEmpty {
            sections.append(ResultSection(title: "Suggestions", results: suggestions))
        }
        let listed = commands.filter { $0.listedInRoot && $0.listedWhenEmpty && !pinned.contains($0.id) }
            .compactMap { byID[$0.id] }
        if !listed.isEmpty {
            sections.append(ResultSection(title: "Commands", results: listed))
        }
        return sections
    }
}

extension SearchResult {
    public static let calculatorID = "calculator"
    /// The action that opens a folder row in the Browse Folders screen.
    public static let browseActionID = "browse"

    public static func app(_ app: AppEntry) -> SearchResult {
        .app(app, preferences: .init())
    }

    fileprivate static func app(_ app: AppEntry, preferences: LauncherPreferences) -> SearchResult {
        SearchResult(
            id: "app:\(app.url.path)",
            title: app.name,
            subtitle: "Application",
            kind: .app,
            alias: preferences.alias(for: HotKeyAction.app(app).id),
            icon: .fileIcon(app.url),
            actions: [
                ResultAction(id: "open", title: "Open Application", effect: .open(app.url)),
                ResultAction(id: "reveal", title: "Reveal in Finder", effect: .revealInFinder(app.url)),
                ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText(app.url.path)),
                ResultAction(id: "set-hotkey", title: "Set Hotkey…", effect: .configureHotKey(HotKeyAction.app(app).id)),
            ]
        )
    }

    public static func file(_ file: FileEntry) -> SearchResult {
        let folder = (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let reveal = ResultAction(id: "reveal", title: "Reveal in Finder", effect: .revealInFinder(file.url))
        let copyPath = ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText(file.url.path))
        let preview = ResultAction(id: "preview", title: "Preview", effect: .previewFile(file.url))
        let actions: [ResultAction]
        if file.isDirectory {
            actions = [
                ResultAction(id: "open", title: "Open in Finder", effect: .open(file.url)),
                ResultAction(
                    id: browseActionID, title: "Browse Folder",
                    effect: .pushScreen(.directoryBrowser, query: file.url.path)
                ),
                reveal,
                copyPath,
                ResultAction(id: "terminal", title: "Open in Terminal", effect: .openInTerminal(file.url)),
                preview,
            ]
        } else {
            actions = [
                ResultAction(id: "open", title: "Open File", effect: .open(file.url)),
                reveal,
                copyPath,
                preview,
            ]
        }
        return SearchResult(
            id: "file:\(file.url.path)",
            title: file.name,
            subtitle: folder,
            kind: file.isDirectory ? .folder : .file,
            alias: nil,
            icon: .fileIcon(file.url),
            actions: actions
        )
    }

    fileprivate static func web(_ url: URL) -> SearchResult {
        SearchResult(
            id: "direct-url", title: url.absoluteString, subtitle: "Open URL", kind: .url, alias: nil,
            icon: .symbol(name: "globe", tintHex: "#2f6fd0"),
            actions: [
                ResultAction(id: "open", title: "Open URL", effect: .open(url)),
                ResultAction(id: "copy-url", title: "Copy URL", effect: .copyText(url.absoluteString)),
            ]
        )
    }

    fileprivate static func quicklink(_ link: Quicklink, argument: String?) -> SearchResult? {
        guard let url = link.url(argument: argument ?? "example") else { return nil }
        let target = url.isFileURL ? file(FileEntry(name: link.name, url: url)) : web(url)
        let actions: [ResultAction]
        if link.isTemplate, argument == nil, let alias = link.alias {
            actions = [ResultAction(id: "enter", title: "Enter Search Terms", effect: .enterQuery(alias + " "))]
        } else {
            actions = target.actions
        }
        return SearchResult(
            id: link.resultID, title: link.name, subtitle: argument == nil ? link.destination : url.absoluteString,
            kind: .quicklink, alias: link.alias, icon: target.icon, actions: actions
        )
    }

    public static func command(_ command: CommandDescriptor) -> SearchResult {
        .command(command, preferences: .init())
    }

    fileprivate static func command(_ command: CommandDescriptor, preferences: LauncherPreferences) -> SearchResult {
        let action: ResultAction
        switch command.target {
        case .windowLayout, .system:
            action = ResultAction(id: "run-command", title: "Run Command", effect: command.effect(query: ""))
        default:
            action = ResultAction(id: "open-command", title: "Open Command", effect: command.effect(query: ""))
        }
        return SearchResult(
            id: command.id,
            title: command.title,
            subtitle: command.subtitle,
            kind: .command,
            alias: preferences.alias(for: command.id, default: command.alias),
            icon: .symbol(name: command.symbol, tintHex: command.tintHex),
            actions: [
                action,
                ResultAction(id: "set-hotkey", title: "Set Hotkey\u{2026}", effect: .configureHotKey(command.id)),
            ]
        )
    }

    public static func fallback(_ command: CommandDescriptor, query: String) -> SearchResult {
        SearchResult(
            id: command.id,
            title: command.title,
            subtitle: query,
            kind: .command,
            alias: nil,
            icon: .symbol(name: command.symbol, tintHex: command.tintHex),
            actions: [
                ResultAction(id: "fallback", title: command.title, effect: command.effect(query: query)),
            ]
        )
    }

    public static func calculator(expression: String, result: String) -> SearchResult {
        SearchResult(
            id: calculatorID,
            title: result,
            subtitle: expression,
            kind: .command,
            alias: nil,
            icon: .symbol(name: "equal", tintHex: "#5b6472"),
            actions: [
                ResultAction(id: "copy-answer", title: "Copy Answer", effect: .copyText(result)),
            ]
        )
    }
}
