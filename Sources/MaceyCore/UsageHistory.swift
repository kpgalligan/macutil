import Foundation

public struct UsageRecord: Codable, Sendable, Equatable {
    public var count: Int
    public var lastUsed: Date

    public init(count: Int, lastUsed: Date) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

/// Launch counts and recency per result id.
public struct UsageHistory: Codable, Sendable, Equatable {
    public private(set) var records: [String: UsageRecord]

    public init() {
        records = [:]
    }

    public mutating func record(id: String, at date: Date) {
        if var existing = records[id] {
            existing.count += 1
            existing.lastUsed = max(existing.lastUsed, date)
            records[id] = existing
        } else {
            records[id] = UsageRecord(count: 1, lastUsed: date)
        }
    }

    /// Grows with the launch count and decays with the time since the last launch. Unknown ids score 0.
    public func boost(for id: String, now: Date) -> Int {
        guard let record = records[id], record.count > 0 else { return 0 }
        let ageDays = max(0, now.timeIntervalSince(record.lastUsed)) / 86_400
        let decay = 1 / (1 + ageDays / 7)
        let base = 40 * log2(Double(record.count) + 1)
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
