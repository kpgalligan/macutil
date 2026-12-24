import CoreGraphics
import Foundation
@testable import MaceyCore
import Testing

struct WindowLayoutTests {
    static let first = WindowDisplay(
        name: "Built-in Display",
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 875)
    )
    static let second = WindowDisplay(
        name: "Studio Display",
        frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    )
    let window = CGRect(x: 100, y: 100, width: 800, height: 600)

    private func target(_ layout: WindowLayout, _ window: CGRect? = nil, displays: [WindowDisplay] = [first]) -> CGRect? {
        WindowGeometry.target(for: layout, window: window ?? self.window, displays: displays)
    }

    // MARK: Regions

    @Test func regionsOnTheFirstDisplay() {
        let expected: [WindowLayout: CGRect] = [
            .leftHalf: CGRect(x: 0, y: 25, width: 720, height: 875),
            .rightHalf: CGRect(x: 720, y: 25, width: 720, height: 875),
            .topHalf: CGRect(x: 0, y: 25, width: 1440, height: 438),
            .bottomHalf: CGRect(x: 0, y: 463, width: 1440, height: 437),
            .maximize: CGRect(x: 0, y: 25, width: 1440, height: 875),
            .topLeft: CGRect(x: 0, y: 25, width: 720, height: 438),
            .topRight: CGRect(x: 720, y: 25, width: 720, height: 438),
            .bottomLeft: CGRect(x: 0, y: 463, width: 720, height: 437),
            .bottomRight: CGRect(x: 720, y: 463, width: 720, height: 437),
            .firstThird: CGRect(x: 0, y: 25, width: 480, height: 875),
            .centerThird: CGRect(x: 480, y: 25, width: 480, height: 875),
            .lastThird: CGRect(x: 960, y: 25, width: 480, height: 875),
            .firstTwoThirds: CGRect(x: 0, y: 25, width: 960, height: 875),
            .lastTwoThirds: CGRect(x: 480, y: 25, width: 960, height: 875),
        ]
        for layout in WindowLayout.allCases where layout.region != nil {
            #expect(target(layout) == expected[layout], "\(layout)")
        }
        #expect(expected.count == WindowLayout.allCases.filter { $0.region != nil }.count)
    }

    @Test func maximizeEqualsVisibleFrame() {
        #expect(target(.maximize) == Self.first.visibleFrame)
    }

    @Test func thirdsTileWithoutGapsOnOddWidth() throws {
        let odd = WindowDisplay(
            name: "Odd",
            frame: CGRect(x: 0, y: 0, width: 1441, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1441, height: 900)
        )
        let first = try #require(target(.firstThird, displays: [odd]))
        let center = try #require(target(.centerThird, displays: [odd]))
        let last = try #require(target(.lastThird, displays: [odd]))
        #expect(first.minX == 0)
        #expect(first.maxX == center.minX)
        #expect(center.maxX == last.minX)
        #expect(last.maxX == 1441)
        let firstTwo = try #require(target(.firstTwoThirds, displays: [odd]))
        let lastTwo = try #require(target(.lastTwoThirds, displays: [odd]))
        #expect(firstTwo.maxX == last.minX)
        #expect(lastTwo.minX == center.minX)
        #expect(lastTwo.maxX == 1441)
    }

    @Test func centerKeepsAndClampsSize() {
        #expect(target(.center) == CGRect(x: 320, y: 163, width: 800, height: 600))
        let huge = CGRect(x: 10, y: 10, width: 3000, height: 2000)
        #expect(target(.center, huge) == Self.first.visibleFrame)
    }

    @Test func nextDisplayMapsProportionallyAndWraps() throws {
        let both = [Self.first, Self.second]
        let left = CGRect(x: 0, y: 25, width: 720, height: 875)
        let moved = try #require(target(.nextDisplay, left, displays: both))
        #expect(moved == CGRect(x: 1440, y: 0, width: 960, height: 1080))
        let back = try #require(target(.nextDisplay, moved, displays: both))
        #expect(back == left)
        #expect(target(.nextDisplay, left) == nil)
    }

    @Test func restoreHasNoTarget() {
        #expect(target(.restore) == nil)
    }

    @Test func emptyDisplaysHaveNoTarget() {
        for layout in WindowLayout.allCases {
            #expect(target(layout, displays: []) == nil)
        }
    }

    @Test func displayIndexPicksLargestOverlap() {
        let both = [Self.first, Self.second]
        #expect(WindowGeometry.displayIndex(of: CGRect(x: 1300, y: 100, width: 400, height: 300), in: both) == 1)
        #expect(WindowGeometry.displayIndex(of: CGRect(x: 1200, y: 100, width: 400, height: 300), in: both) == 0)
        #expect(WindowGeometry.displayIndex(of: CGRect(x: -5000, y: -5000, width: 100, height: 100), in: both) == 0)
        #expect(WindowGeometry.displayIndex(of: window, in: []) == nil)
    }

    @Test func flippedRoundTrips() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        let flipped = WindowGeometry.flipped(rect, primaryHeight: 900)
        #expect(flipped == CGRect(x: 10, y: 680, width: 300, height: 200))
        #expect(WindowGeometry.flipped(flipped, primaryHeight: 900) == rect)
    }

    @Test func displayLabels() {
        let both = WindowDisplayContext(displays: [Self.first, Self.second], currentIndex: 0)
        let single = WindowDisplayContext(displays: [Self.first], currentIndex: 0)
        #expect(WindowGeometry.displayLabel(for: .leftHalf, context: nil) == "Unknown")
        #expect(WindowGeometry.displayLabel(for: .nextDisplay, context: both) == "Built-in Display to Studio Display")
        #expect(WindowGeometry.displayLabel(for: .nextDisplay, context: single) == "Built-in Display, no other display")
        #expect(WindowGeometry.displayLabel(for: .maximize, context: both) == "Built-in Display")
    }

    // MARK: Catalog and root search

    @Test func aliasesAreUnique() {
        let aliases = CommandCatalog.all.compactMap(\.alias)
        #expect(Set(aliases).count == aliases.count)
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func sections(_ query: String) -> [ResultSection] {
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: UsageHistory())
        if case .sections(let sections) = search.content(for: query, files: [], now: now) { return sections }
        Issue.record("expected sections")
        return []
    }

    @Test func aliasRanksLeftHalfFirst() throws {
        let first = try #require(sections("wl").first?.results.first)
        #expect(first.id == "macey.window.left-half")
        #expect(first.subtitle == "Window Management")
        #expect(first.actions.map(\.id) == ["run-command", "set-hotkey"])
        #expect(first.actions.first?.title == "Run Command")
        #expect(first.actions.first?.effect == .windowLayout(.leftHalf))
    }

    @Test func emptyQueryListsNoLayouts() {
        let commands = sections("").first { $0.title == "Commands" }
        #expect(commands?.results.map(\.id) == [
            "macey.clipboard-history", "macey.snippets", "macey.ask-ai", "macey.window-management", "macey.file-search",
        ])
    }

    @Test func fallbacksHaveNoWindowCommand() throws {
        let fallbacks = try #require(sections("zzqx").last)
        #expect(fallbacks.title == "Use \"zzqx\" with")
        #expect(!fallbacks.results.contains { $0.id.hasPrefix("macey.window") })
    }
}
