import Foundation

public enum ResultKind: String, Sendable {
    case app = "App"
    case file = "File"
    case command = "Command"
}

public enum IconSpec: Hashable, Sendable {
    case fileIcon(URL)
    case symbol(name: String, tintHex: String)
}

public struct ScreenID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let fileSearch = ScreenID(rawValue: "macey.file-search")
    public static let askAI = ScreenID(rawValue: "macey.ask-ai")
}

public enum ActionEffect: Hashable, Sendable {
    case open(URL)
    case revealInFinder(URL)
    case copyText(String)
    case pushScreen(ScreenID, query: String)
    /// Handled by the top screen; records no usage and does not dismiss.
    case screenCommand(String)
}

public struct ResultAction: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let effect: ActionEffect

    public init(id: String, title: String, effect: ActionEffect) {
        self.id = id
        self.title = title
        self.effect = effect
    }
}

/// A row in a result list. `actions` is non-empty and its first element is the primary action.
public struct SearchResult: Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let kind: ResultKind
    public let alias: String?
    public let icon: IconSpec
    public let actions: [ResultAction]

    public init(
        id: String,
        title: String,
        subtitle: String,
        kind: ResultKind,
        alias: String?,
        icon: IconSpec,
        actions: [ResultAction]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.alias = alias
        self.icon = icon
        self.actions = actions
    }
}

public struct ResultSection: Hashable, Sendable {
    public let title: String
    public let results: [SearchResult]

    public init(title: String, results: [SearchResult]) {
        self.title = title
        self.results = results
    }
}

public struct AppEntry: Hashable, Sendable {
    public let name: String
    public let url: URL

    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }
}

public struct FileEntry: Hashable, Sendable {
    public let name: String
    public let url: URL

    public init(name: String, url: URL) {
        self.name = name
        self.url = url
    }
}

public protocol FileSearching: Sendable {
    func search(name: String, limit: Int) async -> [FileEntry]
}
