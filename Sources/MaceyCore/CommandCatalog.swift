import Foundation

public enum CommandTarget: Hashable, Sendable {
    case screen(ScreenID)
    case webSearch
    case windowLayout(WindowLayout)
    case system(SystemCommand)
    case settings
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
    /// Whether the empty root query lists it under Commands (it also needs `listedInRoot`).
    public let listedWhenEmpty: Bool

    public init(
        id: String,
        title: String,
        subtitle: String,
        alias: String?,
        symbol: String,
        tintHex: String,
        target: CommandTarget,
        listedInRoot: Bool,
        usableAsFallback: Bool,
        listedWhenEmpty: Bool = true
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
        self.listedWhenEmpty = listedWhenEmpty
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
        case .windowLayout(let layout):
            return .windowLayout(layout)
        case .system(let command):
            return .system(command)
        case .settings:
            return .openSettings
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

    public static let clipboardHistory = CommandDescriptor(
        id: "macey.clipboard-history",
        title: "Clipboard History",
        subtitle: "Browse and paste past copies",
        alias: "cb",
        symbol: "clipboard",
        tintHex: "#a8482a",
        target: .screen(.clipboardHistory),
        listedInRoot: true,
        usableAsFallback: false
    )

    public static let snippets = CommandDescriptor(
        id: "macey.snippets",
        title: "Search Snippets",
        subtitle: "Insert saved text by keyword",
        alias: "sn",
        symbol: "text.alignleft",
        tintHex: "#6b4fc4",
        target: .screen(.snippets),
        listedInRoot: true,
        usableAsFallback: false
    )

    public static let windowManagement = CommandDescriptor(
        id: "macey.window-management",
        title: "Window Management",
        subtitle: "Arrange the frontmost window",
        alias: "win",
        symbol: "macwindow",
        tintHex: "#1f7a54",
        target: .screen(.windowManagement),
        listedInRoot: true,
        usableAsFallback: false
    )

    /// Found by search, not listed when empty.
    public static let switchWindows = CommandDescriptor(
        id: "macey.switch-windows",
        title: "Switch Windows",
        subtitle: "Find an open window by title or app",
        alias: nil,
        symbol: "macwindow.on.rectangle",
        tintHex: "#1f7a54",
        target: .screen(.windowSwitcher),
        listedInRoot: true,
        usableAsFallback: false,
        listedWhenEmpty: false
    )

    /// Found by search, not listed when empty.
    public static let savedLayouts = CommandDescriptor(
        id: "macey.saved-layouts",
        title: "Saved Window Layouts",
        subtitle: "Save and restore where your windows are",
        alias: nil,
        symbol: "rectangle.3.group",
        tintHex: "#1f7a54",
        target: .screen(.savedLayouts),
        listedInRoot: true,
        usableAsFallback: false,
        listedWhenEmpty: false
    )

    /// Found by search, not listed when empty.
    public static let browseFolders = CommandDescriptor(
        id: "macey.browse-folders",
        title: "Browse Folders",
        subtitle: "Move through folders without leaving the bar",
        alias: nil,
        symbol: "folder",
        tintHex: "#2a7a8c",
        target: .screen(.directoryBrowser),
        listedInRoot: true,
        usableAsFallback: false,
        listedWhenEmpty: false
    )

    /// Found by search, not listed when empty.
    public static let settings = CommandDescriptor(
        id: "macey.settings",
        title: "Cut and Run Settings",
        subtitle: "Hotkeys, features and Ask AI",
        alias: "set",
        symbol: "gearshape",
        tintHex: "#5b6472",
        target: .settings,
        listedInRoot: true,
        usableAsFallback: false,
        listedWhenEmpty: false
    )

    /// One root command per layout, in `WindowLayout.allCases` order; found by search, not listed when empty.
    public static let windowLayouts: [CommandDescriptor] = WindowLayout.allCases.map { layout in
        CommandDescriptor(
            id: layout.commandID,
            title: layout.title,
            subtitle: "Window Management",
            alias: layout.alias,
            symbol: layout.symbol,
            tintHex: "#1f7a54",
            target: .windowLayout(layout),
            listedInRoot: true,
            usableAsFallback: false,
            listedWhenEmpty: false
        )
    }

    public static let systemCommands: [CommandDescriptor] = SystemCommand.allCases.map { command in
        let title: String
        let description: String
        let symbol: String
        switch command {
        case .lockScreen:
            title = "Lock Screen"
            description = "Use the standard Control-Command-Q shortcut"
            symbol = "lock.fill"
        case .sleepDisplays:
            title = "Sleep Displays"
            description = "Put displays to sleep"
            symbol = "display"
        case .sleepMac:
            title = "Sleep Mac"
            description = "Put this Mac to sleep"
            symbol = "moon.fill"
        }
        return CommandDescriptor(
            id: "macey.system.\(command.rawValue)",
            title: title,
            subtitle: "System · \(description)",
            alias: nil,
            symbol: symbol,
            tintHex: "#5b6472",
            target: .system(command),
            listedInRoot: true,
            usableAsFallback: false,
            listedWhenEmpty: false
        )
    }

    public static let scriptCommands = CommandDescriptor(
        id: ScreenID.scriptCommands.rawValue,
        title: "Script Commands",
        subtitle: "Browse local shell scripts",
        alias: nil,
        symbol: "terminal",
        tintHex: "#5b6472",
        target: .screen(.scriptCommands),
        listedInRoot: true,
        usableAsFallback: false,
        listedWhenEmpty: false
    )

    public static let all: [CommandDescriptor] = [
        clipboardHistory, snippets, askAI, windowManagement, switchWindows, savedLayouts,
    ]
        + windowLayouts + phase1 + [browseFolders, settings] + systemCommands + [scriptCommands]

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
