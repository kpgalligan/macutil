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

/// What a recordable hotkey does.
public enum HotKeyAction: String, CaseIterable, Sendable {
    case launcher
    case clipboardHistory

    public var title: String {
        switch self {
        case .launcher: return "Show Macey"
        case .clipboardHistory: return "Clipboard History"
        }
    }

    public var defaultHotKey: HotKey {
        switch self {
        case .launcher: return HotKey(keyCode: 49, modifiers: [.option], keyLabel: "Space")
        case .clipboardHistory: return HotKey(keyCode: 9, modifiers: [.control, .option], keyLabel: "V")
        }
    }

    public var defaultsKey: String {
        switch self {
        case .launcher: return "hotkeys.launcher"
        case .clipboardHistory: return "hotkeys.clipboard-history"
        }
    }
}
