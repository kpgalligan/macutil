import Foundation

public enum ResultKind: String, Sendable {
    case app = "App"
    case file = "File"
    case quicklink = "Quicklink"
    case url = "URL"
    case command = "Command"
    case window = "Window"
    case folder = "Folder"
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

    public static let scriptCommands = ScreenID(rawValue: "macey.script-commands")
    public static let scriptInput = ScreenID(rawValue: "macey.script-input")
    public static let fileSearch = ScreenID(rawValue: "macey.file-search")
    public static let askAI = ScreenID(rawValue: "macey.ask-ai")
    public static let clipboardHistory = ScreenID(rawValue: "macey.clipboard-history")
    public static let snippets = ScreenID(rawValue: "macey.snippets")
    public static let snippetEditor = ScreenID(rawValue: "macey.snippet-editor")
    public static let windowManagement = ScreenID(rawValue: "macey.window-management")
    public static let windowSwitcher = ScreenID(rawValue: "macey.switch-windows")
    public static let savedLayouts = ScreenID(rawValue: "macey.saved-layouts")
    public static let directoryBrowser = ScreenID(rawValue: "macey.browse-folders")
}

public enum SystemCommand: String, CaseIterable, Hashable, Sendable {
    case lockScreen = "lock-screen"
    case sleepDisplays = "sleep-displays"
    case sleepMac = "sleep-mac"
}

public enum ActionEffect: Hashable, Sendable {
    case enterQuery(String)
    case previewFile(URL)
    case quitApplication(URL)
    case open(URL)
    case revealInFinder(URL)
    case copyText(String)
    case pushScreen(ScreenID, query: String)
    /// Handled by the top screen; records no usage and does not dismiss.
    case screenCommand(String)
    /// Handled by the top screen, then the launcher dismisses; records no usage.
    case dismissingCommand(String)
    /// Performed by `ActionPerforming`; records usage and dismisses.
    case windowLayout(WindowLayout)
    case system(SystemCommand)
    /// Performed by `ActionPerforming`; records usage and dismisses.
    case openSettings
    /// A command id. Performed by `ActionPerforming`; dismisses and records no usage.
    case configureHotKey(String)
    /// A folder. Performed by `ActionPerforming`; dismisses and records no usage.
    case openInTerminal(URL)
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
    /// A folder or a symlink to one. False for packages (bundles) and plain files.
    public let isDirectory: Bool

    public init(name: String, url: URL, isDirectory: Bool = false) {
        self.name = name
        self.url = url
        self.isDirectory = isDirectory
    }
}

public protocol FileSearching: Sendable {
    func search(name: String, limit: Int) async -> [FileEntry]
}

public protocol DirectoryListing: Sendable {
    /// The visible items directly inside `directory`, unsorted; nil when it is missing, not a folder or unreadable.
    func contents(of directory: URL) async -> [FileEntry]?
}
