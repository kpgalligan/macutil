import Foundation

public enum CommandTarget: Hashable, Sendable {
    case screen(ScreenID)
    case webSearch
}

public struct CommandDescriptor: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let alias: String?
    public let symbol: String
    public let tintHex: String
    public let target: CommandTarget
    public let listedInRoot: Bool
    public let usableAsFallback: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        alias: String?,
        symbol: String,
        tintHex: String,
        target: CommandTarget,
        listedInRoot: Bool,
        usableAsFallback: Bool
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.alias = alias
        self.symbol = symbol
        self.tintHex = tintHex
        self.target = target
        self.listedInRoot = listedInRoot
        self.usableAsFallback = usableAsFallback
    }

    public func effect(query: String) -> ActionEffect {
        switch target {
        case .screen(let screen):
            return .pushScreen(screen, query: query)
        case .webSearch:
            let allowed = CharacterSet(
                charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
            )
            let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return .open(URL(string: "https://www.google.com/search?q=\(encoded)")!)
        }
    }
}

public enum CommandCatalog {
    public static let askAI = CommandDescriptor(
        id: "macey.ask-ai",
        title: "Ask AI",
        subtitle: "Quick answer without leaving the bar",
        alias: "ai",
        symbol: "sparkle",
        tintHex: "#8a3f9c",
        target: .screen(.askAI),
        listedInRoot: true,
        usableAsFallback: true
    )

    public static let all: [CommandDescriptor] = [askAI] + phase1

    public static let phase1: [CommandDescriptor] = [
        CommandDescriptor(
            id: "macey.file-search",
            title: "Search Files",
            subtitle: "Find files by name",
            alias: "f",
            symbol: "magnifyingglass",
            tintHex: "#2a7a8c",
            target: .screen(.fileSearch),
            listedInRoot: true,
            usableAsFallback: true
        ),
        CommandDescriptor(
            id: "macey.web-search",
            title: "Search the Web",
            subtitle: "Search with Google",
            alias: nil,
            symbol: "globe",
            tintHex: "#2f6fd0",
            target: .webSearch,
            listedInRoot: false,
            usableAsFallback: true
        ),
    ]
}
