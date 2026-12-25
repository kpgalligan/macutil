import Foundation

public struct LauncherPreferences: Codable, Equatable, Sendable {
    public var aliasOverrides: [String: String]
    public var favorites: [String]
    public var fallbackOrder: [String]
    public var quicklinks: [Quicklink]
    public var hiddenResultIDs: [String]

    public init(
        aliasOverrides: [String: String] = [:],
        favorites: [String] = [],
        fallbackOrder: [String] = [],
        quicklinks: [Quicklink] = [],
        hiddenResultIDs: [String] = []
    ) {
        self.aliasOverrides = aliasOverrides
        self.favorites = favorites
        self.fallbackOrder = fallbackOrder
        self.quicklinks = quicklinks
        self.hiddenResultIDs = hiddenResultIDs
    }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        aliasOverrides = try data.decode([String: String].self, forKey: .aliasOverrides)
        favorites = try data.decode([String].self, forKey: .favorites)
        fallbackOrder = try data.decode([String].self, forKey: .fallbackOrder)
        quicklinks = try data.decode([Quicklink].self, forKey: .quicklinks)
        hiddenResultIDs = try data.decodeIfPresent([String].self, forKey: .hiddenResultIDs) ?? []
    }

    public func effectiveFallbacks(in commands: [CommandDescriptor]) -> [CommandDescriptor] {
        fallbacks(in: commands).filter { !hiddenResultIDs.contains($0.id) }
    }

    public func alias(for id: String, default inherited: String? = nil) -> String? {
        let alias = aliasOverrides[id] ?? inherited
        return alias == "" ? nil : alias
    }

    public static func isValidAlias(_ alias: String) -> Bool {
        alias.count <= 32 && alias.first?.isLetter == true
            && alias.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    public func fallbacks(in commands: [CommandDescriptor]) -> [CommandDescriptor] {
        let usable = commands.filter(\.usableAsFallback)
        var seen = Set<String>()
        return (fallbackOrder + usable.map(\.id)).compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return usable.first { $0.id == id }
        }
    }
}

public struct Quicklink: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let destination: String
    public let alias: String?

    public init(id: UUID = UUID(), name: String, destination: String, alias: String? = nil) {
        self.id = id
        self.name = name
        self.destination = destination
        self.alias = alias
    }

    public var resultID: String { "quicklink:\(id.uuidString)" }
    public var isTemplate: Bool { destination.contains("{query}") }

    public func url(argument: String?) -> URL? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if LauncherDestination.isPath(destination) {
            guard destination.hasPrefix("/"), !destination.contains("{"), !destination.contains("}"),
                  !destination.contains("\0") else { return nil }
            return URL(fileURLWithPath: destination, isDirectory: false)
        }
        guard isTemplate else { return LauncherDestination.webURL(destination) }
        guard let alias, LauncherPreferences.isValidAlias(alias),
              let argument = argument?.trimmingCharacters(in: .whitespacesAndNewlines), !argument.isEmpty,
              let queryStart = destination.firstIndex(of: "?"),
              !destination[..<queryStart].contains("#")
        else { return nil }
        let query = destination[destination.index(after: queryStart)...].prefix { $0 != "#" }
        let hasValue = query.split(separator: "&").contains { parameter in
            guard let equals = parameter.firstIndex(of: "="), equals != parameter.startIndex else { return false }
            return parameter[equals...].contains("{query}")
        }
        guard hasValue, destination.components(separatedBy: "{query}").count == 2,
              let encoded = argument.addingPercentEncoding(withAllowedCharacters: LauncherDestination.unreserved)
        else { return nil }
        return LauncherDestination.webURL(destination.replacingOccurrences(of: "{query}", with: encoded))
    }
}

public enum LauncherDestination {
    static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    public static func isPath(_ text: String) -> Bool {
        text == "~" || text.hasPrefix("~/") || text.hasPrefix("/")
    }

    /// Whitespace can be part of a file name, including at the end of a path.
    public static func searchText(_ text: String) -> String {
        isPath(text) ? text : text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func webURL(_ text: String) -> URL? {
        guard !text.isEmpty, !text.contains("\\"),
              !text.unicodeScalars.contains(where: { $0.properties.isWhitespace || CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        let explicit = text.lowercased().hasPrefix("https://") || text.lowercased().hasPrefix("http://")
        let address = explicit ? text : "https://" + text
        guard let url = URL(string: address, encodingInvalidCharacters: false),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil
        else { return nil }
        let authority = address.drop(while: { $0 != ":" }).dropFirst(3).prefix { !"/?#".contains($0) }
        guard !authority.contains("@"), !authority.contains("%") else { return nil }
        if !authority.hasSuffix("]"), let colon = authority.lastIndex(of: ":") {
            let port = authority[authority.index(after: colon)...]
            guard port.allSatisfy({ $0.isASCII && $0.isNumber }), let value = UInt16(port), value > 0 else { return nil }
        }
        if host.hasPrefix("[") {
            return explicit && host.hasSuffix("]") && host.contains(":") ? url : nil
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, labels.allSatisfy({ label in
            !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        if labels.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            guard explicit, labels.count == 4, labels.allSatisfy({ UInt8($0) != nil && ($0.count == 1 || $0.first != "0") })
            else { return nil }
        } else if !explicit {
            guard labels.count > 1, labels.last?.allSatisfy(\.isLetter) == true else { return nil }
        }
        return url
    }
}
