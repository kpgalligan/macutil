import Foundation
import MaceyCore
import Testing

struct UsageHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func legacyCountsAndRecencyStayIndependentOfQueryChoices() throws {
        let legacy = Data(#"{"records":{"a":{"count":3,"lastUsed":0}}}"#.utf8)
        var history = try JSONDecoder().decode(UsageHistory.self, from: legacy)
        let original = history.boost(for: "a", now: now)
        #expect(history.queryChoices.isEmpty)
        history.record(id: "a", at: now, queryKey: "one")
        #expect(history.preferredID(forKey: "one") == nil)
        history.record(id: "b", at: now, queryKey: "two")
        history.record(id: "a", at: now, queryKey: "one")
        history.record(id: "a", at: now, queryKey: "one")
        #expect(history.preferredID(forKey: "one") == "a")
        #expect(history.queryChoices["one"]?.streak == 2)
        #expect(history.records["a"]?.count == 6)
        #expect(history.boost(for: "a", now: now) == original)
        #expect(history.boost(for: "b", now: now) == 0)
        history.record(id: "b", at: now, queryKey: "one")
        #expect(history.preferredID(forKey: "one") == nil)
        history.record(id: "b", at: now)
        #expect(history.boost(for: "b", now: now) > 0)
        #expect(try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(history)) == history)
    }

    @Test func oldestChoicesEvictDeterministically() {
        var history = UsageHistory()
        for index in 0...256 {
            history.record(id: "a", at: now, queryKey: String(index))
        }
        #expect(history.queryChoices.count == 256 && history.queryChoices["0"] == nil)
        history.record(id: "a", at: now.addingTimeInterval(1), queryKey: "0")
        #expect(history.queryChoices["1"] == nil && history.queryChoices.count == 256)
    }

    @Test func unknownIdHasNoBoost() {
        #expect(UsageHistory().boost(for: "app:/Applications/Nope.app", now: now) == 0)
    }

    @Test func boostGrowsWithCount() {
        var history = UsageHistory()
        history.record(id: "a", at: now)
        let once = history.boost(for: "a", now: now)
        history.record(id: "a", at: now)
        history.record(id: "a", at: now)
        let thrice = history.boost(for: "a", now: now)
        #expect(once > 0)
        #expect(thrice > once)
        #expect(history.records["a"]?.count == 3)
    }

    @Test func boostDecaysWithAge() {
        var history = UsageHistory()
        history.record(id: "a", at: now)
        let fresh = history.boost(for: "a", now: now)
        let week = history.boost(for: "a", now: now.addingTimeInterval(7 * 86_400))
        let month = history.boost(for: "a", now: now.addingTimeInterval(30 * 86_400))
        #expect(fresh > week)
        #expect(week > month)
    }

    @Test func mostRecentOrdersByLastUse() {
        var history = UsageHistory()
        history.record(id: "old", at: now.addingTimeInterval(-300))
        history.record(id: "new", at: now)
        history.record(id: "mid", at: now.addingTimeInterval(-60))
        #expect(history.mostRecent(limit: 2) == ["new", "mid"])
        #expect(history.mostRecent(limit: 10) == ["new", "mid", "old"])
    }

    @Test func codableRoundTrip() throws {
        var history = UsageHistory()
        history.record(id: "a", at: now)
        history.record(id: "b", at: now.addingTimeInterval(5))
        let data = try JSONEncoder().encode(history)
        let decoded = try JSONDecoder().decode(UsageHistory.self, from: data)
        #expect(decoded == history)
    }
}
