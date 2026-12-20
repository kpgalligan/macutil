import Foundation

/// Scores a query against a candidate. For one query the tiers rank
/// exact > prefix > word-start or acronym > contiguous substring > scattered subsequence.
public enum FuzzyMatcher {
    private static let exactScore = 1000
    private static let prefixScore = 800
    private static let wordStartScore = 600
    private static let substringScore = 400
    private static let scatteredScore = 200

    public static func score(query: String, candidate: String) -> Int? {
        let q = Array(normalize(query.trimmingCharacters(in: .whitespacesAndNewlines)))
        let c = Array(normalize(candidate))
        guard !q.isEmpty else { return 0 }
        guard isSubsequence(q, of: c) else { return nil }

        // Within a tier, shorter candidates rank higher. The bonus stays below the gap between tiers.
        let lengthBonus = max(0, 99 - (c.count - q.count))

        if q == c { return exactScore }
        if c.starts(with: q) { return prefixScore + lengthBonus }

        let words = splitWords(candidate).map { Array(normalize($0)) }.filter { !$0.isEmpty }
        let initials = words.compactMap(\.first)
        if words.dropFirst().contains(where: { $0.starts(with: q) })
            || (q.count > 1 && isSubsequence(q, of: initials)) {
            return wordStartScore + lengthBonus
        }

        if containsContiguous(q, in: c) { return substringScore + lengthBonus }

        return scatteredScore + lengthBonus / 2
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    private static func isSubsequence(_ query: [Character], of candidate: [Character]) -> Bool {
        var qi = 0
        for char in candidate where qi < query.count {
            if char == query[qi] { qi += 1 }
        }
        return qi == query.count
    }

    private static func containsContiguous(_ query: [Character], in candidate: [Character]) -> Bool {
        guard query.count <= candidate.count else { return false }
        for start in 0...(candidate.count - query.count)
        where candidate[start..<(start + query.count)].elementsEqual(query) {
            return true
        }
        return false
    }

    /// Splits on non-alphanumerics and on lower-to-upper camel case boundaries.
    private static func splitWords(_ text: String) -> [String] {
        var words: [String] = []
        var current = ""
        var previous: Character?
        for char in text {
            if !(char.isLetter || char.isNumber) {
                if !current.isEmpty { words.append(current) }
                current = ""
                previous = nil
                continue
            }
            if let previous, previous.isLowercase, char.isUppercase, !current.isEmpty {
                words.append(current)
                current = ""
            }
            current.append(char)
            previous = char
        }
        if !current.isEmpty { words.append(current) }
        return words
    }
}
