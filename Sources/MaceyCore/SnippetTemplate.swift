import Foundation

/// A placeholder in a snippet body. Only the exact lowercase forms are tokens.
public enum SnippetToken: String, CaseIterable, Hashable, Sendable {
    case date
    case clipboard
    case cursor

    /// `{date}`, `{clipboard}` or `{cursor}`.
    public var text: String {
        "{\(rawValue)}"
    }
}

public enum SnippetPart: Hashable, Sendable {
    case text(String)
    case token(SnippetToken)
}

/// Filled-in snippet text and how many Left Arrow presses put the caret at `{cursor}`.
public struct SnippetExpansion: Hashable, Sendable {
    public let text: String
    public let leftMoves: Int

    public init(text: String, leftMoves: Int) {
        self.text = text
        self.leftMoves = leftMoves
    }
}

public enum SnippetTemplate {
    /// Report literal placeholder forms without evaluating any tokens.
    public static func unresolvedPlaceholders(in body: String) -> [String] {
        let supported = Set(SnippetToken.allCases.map(\.text))
        var seen = Set<String>()
        var result: [String] = []
        var start: String.Index?
        for index in body.indices {
            let character = body[index]
            if character == "{" {
                start = index
            } else if character.isNewline {
                start = nil
            } else if character == "}", let opening = start {
                start = nil
                let first = body[body.index(after: opening)]
                guard first.isLetter || first == "_" else { continue }
                let group = String(body[opening...index])
                if !supported.contains(group), seen.insert(group).inserted {
                    result.append(group)
                }
            }
        }
        return result
    }

    /// The body as text runs and tokens. Other braces are literal text.
    public static func parts(_ body: String) -> [SnippetPart] {
        var result: [SnippetPart] = []
        var text = ""
        var index = body.startIndex
        while index < body.endIndex {
            if body[index] == "{",
               let token = SnippetToken.allCases.first(where: { body[index...].hasPrefix($0.text) }) {
                if !text.isEmpty {
                    result.append(.text(text))
                    text = ""
                }
                result.append(.token(token))
                index = body.index(index, offsetBy: token.text.count)
            } else {
                text.append(body[index])
                index = body.index(after: index)
            }
        }
        if !text.isEmpty {
            result.append(.text(text))
        }
        return result
    }

    /// `parts` of each `\n`-separated line; an empty line gives an empty array.
    public static func lines(_ body: String) -> [[SnippetPart]] {
        body.split(separator: "\n", omittingEmptySubsequences: false).map { parts(String($0)) }
    }

    public static func uses(_ token: SnippetToken, in body: String) -> Bool {
        parts(body).contains(.token(token))
    }

    /// Fills `{date}` and `{clipboard}` without rescanning the values and removes every `{cursor}`;
    /// `leftMoves` counts the characters after the first `{cursor}`.
    public static func expand(_ body: String, date: String, clipboard: String) -> SnippetExpansion {
        var before = ""
        var after = ""
        var sawCursor = false
        for part in parts(body) {
            let piece: String
            switch part {
            case .text(let text):
                piece = text
            case .token(.date):
                piece = date
            case .token(.clipboard):
                piece = clipboard
            case .token(.cursor):
                sawCursor = true
                continue
            }
            if sawCursor {
                after += piece
            } else {
                before += piece
            }
        }
        return SnippetExpansion(text: before + after, leftMoves: sawCursor ? after.count : 0)
    }

    /// `January 15, 2027`.
    public static func dateString(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.day, .month, .year], from: date)
        let months = calendar.monthSymbols
        let monthIndex = (parts.month ?? 1) - 1
        let month = months.indices.contains(monthIndex) ? months[monthIndex] : ""
        return "\(month) \(parts.day ?? 0), \(parts.year ?? 0)"
    }
}

/// What the keyword watcher saw: typed text, a Delete, or anything that ends the current word run.
public enum Keystroke: Hashable, Sendable {
    case text(String)
    case backspace
    case boundary
}

/// Watches typed text for a keyword at its end. Keeps at most the last 32 characters in memory.
public struct KeywordMatcher: Sendable {
    private var buffer = ""

    public init() {}

    /// The longest keyword the typed text now ends with, nil when there is none.
    public mutating func handle(_ stroke: Keystroke, keywords: [String]) -> String? {
        switch stroke {
        case .text(let text):
            buffer += text
            if buffer.count > Snippet.maxKeywordLength {
                buffer = String(buffer.suffix(Snippet.maxKeywordLength))
            }
            let match = keywords
                .filter { !$0.isEmpty && buffer.hasSuffix($0) }
                .max { $0.count < $1.count }
            if match != nil {
                buffer = ""
            }
            return match
        case .backspace:
            if !buffer.isEmpty {
                buffer.removeLast()
            }
            return nil
        case .boundary:
            buffer = ""
            return nil
        }
    }
}
