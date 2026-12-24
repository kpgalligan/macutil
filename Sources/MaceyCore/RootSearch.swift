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

    public init(apps: [AppEntry], commands: [CommandDescriptor], usage: UsageHistory) {
        self.apps = apps
        self.commands = commands
        self.usage = usage
    }

    public func content(for query: String, files: [FileEntry], now: Date) -> RootContent {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .sections(emptyQuerySections())
        }
        if let result = Calculator.evaluate(trimmed) {
            return .calculator(expression: trimmed, result: result)
        }

        let listed = commands.filter(\.listedInRoot)
        let lowered = trimmed.lowercased()
        var aliasHits: [SearchResult] = []
        var scored: [(result: SearchResult, score: Int)] = []

        for command in listed {
            if let alias = command.alias, alias.lowercased() == lowered {
                aliasHits.append(.command(command))
            } else if let score = FuzzyMatcher.score(query: trimmed, candidate: command.title) {
                scored.append((.command(command), score + usage.boost(for: command.id, now: now)))
            }
        }
        for app in apps {
            let result = SearchResult.app(app)
            if let score = FuzzyMatcher.score(query: trimmed, candidate: app.name) {
                scored.append((result, score + usage.boost(for: result.id, now: now)))
            }
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.result.title.localizedCaseInsensitiveCompare(rhs.result.title) == .orderedAscending
        }

        let matched = aliasHits + scored.map(\.result)
        var rows = matched
        var seen = Set(rows.map(\.id))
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
            let fallbacks = commands.filter(\.usableAsFallback).map { SearchResult.fallback($0, query: trimmed) }
            if !fallbacks.isEmpty {
                sections.append(ResultSection(title: "Use \"\(trimmed)\" with", results: fallbacks))
            }
        }
        return .sections(sections)
    }

    private func emptyQuerySections() -> [ResultSection] {
        let appsByID = Dictionary(apps.map { (SearchResult.app($0).id, $0) }, uniquingKeysWith: { first, _ in first })
        var suggestions = usage.mostRecent(limit: usage.records.count)
            .compactMap { appsByID[$0] }
            .prefix(Self.suggestionLimit)
            .map(SearchResult.app)
        if suggestions.isEmpty {
            suggestions = apps
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                .prefix(Self.suggestionLimit)
                .map(SearchResult.app)
        }

        var sections: [ResultSection] = []
        if !suggestions.isEmpty {
            sections.append(ResultSection(title: "Suggestions", results: suggestions))
        }
        let listed = commands.filter { $0.listedInRoot && $0.listedWhenEmpty }.map(SearchResult.command)
        if !listed.isEmpty {
            sections.append(ResultSection(title: "Commands", results: listed))
        }
        return sections
    }
}

extension SearchResult {
    public static let calculatorID = "calculator"

    public static func app(_ app: AppEntry) -> SearchResult {
        SearchResult(
            id: "app:\(app.url.path)",
            title: app.name,
            subtitle: "Application",
            kind: .app,
            alias: nil,
            icon: .fileIcon(app.url),
            actions: [
                ResultAction(id: "open", title: "Open Application", effect: .open(app.url)),
                ResultAction(id: "reveal", title: "Show in Finder", effect: .revealInFinder(app.url)),
                ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText(app.url.path)),
            ]
        )
    }

    public static func file(_ file: FileEntry) -> SearchResult {
        let folder = (file.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        return SearchResult(
            id: "file:\(file.url.path)",
            title: file.name,
            subtitle: folder,
            kind: .file,
            alias: nil,
            icon: .fileIcon(file.url),
            actions: [
                ResultAction(id: "open", title: "Open File", effect: .open(file.url)),
                ResultAction(id: "reveal", title: "Show in Finder", effect: .revealInFinder(file.url)),
                ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText(file.url.path)),
            ]
        )
    }

    public static func command(_ command: CommandDescriptor) -> SearchResult {
        let action: ResultAction
        if case .windowLayout = command.target {
            action = ResultAction(id: "run-command", title: "Run Command", effect: command.effect(query: ""))
        } else {
            action = ResultAction(id: "open-command", title: "Open Command", effect: command.effect(query: ""))
        }
        return SearchResult(
            id: command.id,
            title: command.title,
            subtitle: command.subtitle,
            kind: .command,
            alias: command.alias,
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
