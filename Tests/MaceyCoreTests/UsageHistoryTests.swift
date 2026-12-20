import Foundation
import MaceyCore
import Testing

struct UsageHistoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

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
