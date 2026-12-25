import Foundation

public struct UsageRecord: Codable, Sendable, Equatable {
    public var count: Int
    public var lastUsed: Date
    public var generalCount: Int?
    public var lastGeneralUse: Date?

    public init(count: Int, lastUsed: Date) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

public struct QueryChoice: Codable, Equatable, Sendable {
    public let id: String
    public let streak: Int
    public let lastUsed: Date
}

/// Launch counts and recency per result id.
public struct UsageHistory: Codable, Sendable, Equatable {
    public private(set) var records: [String: UsageRecord]

    public private(set) var queryChoices: [String: QueryChoice]

    public init() {
        records = [:]
        queryChoices = [:]
    }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        records = try data.decode([String: UsageRecord].self, forKey: .records)
        queryChoices = try data.decodeIfPresent([String: QueryChoice].self, forKey: .queryChoices) ?? [:]
        while queryChoices.count > 256 { evictOldest() }
    }

    public func preferredID(forKey key: String) -> String? {
        guard let choice = queryChoices[key], choice.streak >= 2 else { return nil }
        return choice.id
    }

    private mutating func evictOldest() {
        let oldest = queryChoices.min { first, second in
            first.value.lastUsed == second.value.lastUsed
                ? first.key < second.key : first.value.lastUsed < second.value.lastUsed
        }
        if let oldest { queryChoices.removeValue(forKey: oldest.key) }
    }

    public mutating func record(id: String, at date: Date, queryKey: String? = nil) {
        var record = records[id] ?? UsageRecord(count: 0, lastUsed: date)
        let generalCount = record.generalCount ?? record.count
        let lastGeneralUse = record.lastGeneralUse ?? record.lastUsed
        record.count += 1
        record.lastUsed = max(record.lastUsed, date)
        if let queryKey {
            record.generalCount = generalCount
            record.lastGeneralUse = generalCount > 0 ? lastGeneralUse : nil
            let streak = queryChoices[queryKey]?.id == id ? 2 : 1
            queryChoices[queryKey] = QueryChoice(id: id, streak: streak, lastUsed: date)
            if queryChoices.count > 256 { evictOldest() }
        } else if record.generalCount != nil {
            record.generalCount = generalCount + 1
            record.lastGeneralUse = generalCount > 0 ? max(lastGeneralUse, date) : date
        }
        records[id] = record
    }

    /// Grows with the launch count and decays with the time since the last launch. Unknown ids score 0.
    public func boost(for id: String, now: Date) -> Int {
        guard let record = records[id] else { return 0 }
        let count = record.generalCount ?? record.count
        guard count > 0 else { return 0 }
        let ageDays = max(0, now.timeIntervalSince(record.lastGeneralUse ?? record.lastUsed)) / 86_400
        let decay = 1 / (1 + ageDays / 7)
        let base = 40 * log2(Double(count) + 1)
        return Int((base * decay).rounded())
    }

    /// Ids ordered by most recent launch first.
    public func mostRecent(limit: Int) -> [String] {
        let sorted = records.sorted { lhs, rhs in
            lhs.value.lastUsed != rhs.value.lastUsed
                ? lhs.value.lastUsed > rhs.value.lastUsed
                : lhs.key < rhs.key
        }
        return sorted.prefix(max(0, limit)).map(\.key)
    }
}
