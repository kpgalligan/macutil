import Foundation

/// A recordable global hotkey: a virtual key code, its modifiers and the key's display name.
public struct HotKey: Hashable, Sendable {
    /// Raw values are the Carbon modifier masks.
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let command = Modifiers(rawValue: 0x0100)
        public static let shift = Modifiers(rawValue: 0x0200)
        public static let option = Modifiers(rawValue: 0x0800)
        public static let control = Modifiers(rawValue: 0x1000)
    }

    public let keyCode: UInt32
    public let modifiers: Modifiers
    /// "V", "Space". Not part of equality.
    public let keyLabel: String

    public init(keyCode: UInt32, modifiers: Modifiers, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public static func == (lhs: HotKey, rhs: HotKey) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(keyCode)
        hasher.combine(modifiers)
    }

    /// Modifier words, then the key: "Ctrl Opt V".
    public var label: String {
        var words: [String] = []
        if modifiers.contains(.control) { words.append("Ctrl") }
        if modifiers.contains(.option) { words.append("Opt") }
        if modifiers.contains(.shift) { words.append("Shift") }
        if modifiers.contains(.command) { words.append("Cmd") }
        words.append(keyLabel)
        return words.joined(separator: " ")
    }

    /// The hotkey for a pressed key; nil without Command, Control or Option, or for a key with no name.
    public static func recorded(keyCode: UInt16, characters: String?, modifiers: Modifiers) -> HotKey? {
        guard !modifiers.isDisjoint(with: [.command, .control, .option]) else { return nil }
        guard let keyLabel = namedKeys[keyCode] ?? printableLabel(characters) else { return nil }
        return HotKey(keyCode: UInt32(keyCode), modifiers: modifiers, keyLabel: keyLabel)
    }

    /// The same physical key, named by the character it types. Named keys such as Space keep their
    /// name, as does any key when `character` isn't printable.
    public func relabeled(character: String?) -> HotKey {
        if let code = UInt16(exactly: keyCode), Self.namedKeys[code] != nil { return self }
        guard let keyLabel = Self.printableLabel(character) else { return self }
        return HotKey(keyCode: keyCode, modifiers: modifiers, keyLabel: keyLabel)
    }

    public var defaultsValue: [String: Any] {
        [
            "keyCode": Int(keyCode),
            "modifiers": Int(modifiers.rawValue),
            "keyLabel": keyLabel,
        ]
    }

    public init?(defaultsValue: [String: Any]) {
        guard let storedKeyCode = defaultsValue["keyCode"] as? Int,
              let keyCode = UInt32(exactly: storedKeyCode),
              let storedModifiers = defaultsValue["modifiers"] as? Int,
              let modifiers = UInt32(exactly: storedModifiers),
              let keyLabel = defaultsValue["keyLabel"] as? String
        else { return nil }
        self.init(keyCode: keyCode, modifiers: Modifiers(rawValue: modifiers), keyLabel: keyLabel)
    }

    private static let namedKeys: [UInt16: String] = [
        49: "Space", 36: "Return", 48: "Tab", 51: "Delete", 53: "Escape",
        123: "Left", 124: "Right", 125: "Down", 126: "Up",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]

    /// `characters` uppercased when it is one printable non-space character.
    private static func printableLabel(_ characters: String?) -> String? {
        guard let characters, characters.count == 1 else { return nil }
        let printable = characters.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned,
                 .spaceSeparator, .lineSeparator, .paragraphSeparator:
                return false
            default:
                return true
            }
        }
        return printable ? characters.uppercased() : nil
    }
}

extension HotKey {
    public static let commandSpace = HotKey(keyCode: 49, modifiers: [.command], keyLabel: "Space")
}

/// What a recordable hotkey does: shows the launcher or runs a root command. Identity is the id alone.
public struct HotKeyAction: Hashable, Sendable, Identifiable, CaseIterable {
    /// "launcher", or the command's id.
    public let id: String
    public let title: String
    /// nil for the launcher and apps.
    public let target: CommandTarget?

    public let appURL: URL?

    private init(id: String, title: String, target: CommandTarget?, appURL: URL? = nil) {
        self.appURL = appURL
        self.id = id
        self.title = title
        self.target = target
    }

    public static let launcher = HotKeyAction(id: "launcher", title: "Show Cut and Run", target: nil)
    public static let clipboardHistory = command(CommandCatalog.clipboardHistory)

    public static func app(_ entry: AppEntry) -> HotKeyAction {
        HotKeyAction(id: "app:\(entry.url.path)", title: entry.name, target: nil, appURL: entry.url)
    }

    public static func command(_ command: CommandDescriptor) -> HotKeyAction {
        HotKeyAction(id: command.id, title: command.title, target: command.target)
    }

    public static func layout(_ layout: WindowLayout) -> HotKeyAction {
        HotKeyAction(id: layout.commandID, title: layout.title, target: .windowLayout(layout))
    }

    /// nil unless the id is in `allCases`.
    public static func command(id: String) -> HotKeyAction? {
        allCases.first { $0.id == id }
    }

    /// The launcher, then every command listed in the root, in catalog order.
    public static let allCases: [HotKeyAction] = [launcher]
        + CommandCatalog.all.filter(\.listedInRoot).map { command($0) }

    public static func == (lhs: HotKeyAction, rhs: HotKeyAction) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    public var layout: WindowLayout? {
        if case .windowLayout(let layout) = target { return layout }
        return nil
    }

    public var defaultHotKey: HotKey? {
        if let layout { return layout.defaultHotKey }
        switch self {
        case .launcher: return HotKey(keyCode: 49, modifiers: [.option], keyLabel: "Space")
        case .clipboardHistory: return HotKey(keyCode: 9, modifiers: [.control, .option], keyLabel: "V")
        default: return nil
        }
    }

    public var defaultsKey: String {
        let prefix = "macey."
        return "hotkeys." + (id.hasPrefix(prefix) ? String(id.dropFirst(prefix.count)) : id)
    }
}
