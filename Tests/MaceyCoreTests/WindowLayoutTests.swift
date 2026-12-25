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

    // MARK: Tiling

    private func tiled(_ layout: WindowLayout, gap: Int, step: Int = 0, displays: [WindowDisplay] = [first]) -> CGRect? {
        WindowGeometry.target(
            for: layout, window: window, displays: displays, tiling: WindowTiling(gap: gap), step: step
        )
    }

    @Test func tilingClampsTheGapAndDefaultsToOff() {
        #expect(WindowTiling() == WindowTiling(gap: 0, cyclesSizes: false))
        #expect(WindowTiling(gap: -5).gap == 0)
        #expect(WindowTiling(gap: 500).gap == WindowTiling.maxGap)
        #expect(WindowTiling(gap: 12).gap == 12)
    }

    @Test func defaultTilingMatchesOmittedArguments() {
        let both = [Self.first, Self.second]
        for layout in WindowLayout.allCases {
            #expect(tiled(layout, gap: 0, displays: both) == target(layout, displays: both), "\(layout)")
        }
    }

    @Test func gapSeparatesTilesAndMargins() throws {
        #expect(tiled(.maximize, gap: 10) == CGRect(x: 10, y: 35, width: 1420, height: 855))
        #expect(tiled(.leftHalf, gap: 10) == CGRect(x: 10, y: 35, width: 705, height: 855))
        #expect(tiled(.rightHalf, gap: 10) == CGRect(x: 725, y: 35, width: 705, height: 855))

        let visible = Self.first.visibleFrame
        for gap in [1, 7, 16, WindowTiling.maxGap] {
            let space = CGFloat(gap)
            let first = try #require(tiled(.firstThird, gap: gap))
            let center = try #require(tiled(.centerThird, gap: gap))
            let last = try #require(tiled(.lastThird, gap: gap))
            #expect(first.minX - visible.minX == space)
            #expect(center.minX - first.maxX == space)
            #expect(last.minX - center.maxX == space)
            #expect(visible.maxX - last.maxX == space)

            let top = try #require(tiled(.topLeft, gap: gap))
            let bottom = try #require(tiled(.bottomLeft, gap: gap))
            #expect(top.minY - visible.minY == space)
            #expect(bottom.minY - top.maxY == space)
            #expect(visible.maxY - bottom.maxY == space)
        }
    }

    @Test func gapInsetsCenterAndSkipsNextDisplay() {
        let both = [Self.first, Self.second]
        let huge = CGRect(x: 10, y: 10, width: 3000, height: 2000)
        #expect(tiled(.center, gap: 20) == target(.center))
        #expect(WindowGeometry.target(
            for: .center, window: huge, displays: [Self.first], tiling: WindowTiling(gap: 20)
        ) == CGRect(x: 20, y: 45, width: 1400, height: 835))
        #expect(tiled(.nextDisplay, gap: 20, displays: both) == target(.nextDisplay, displays: both))
        #expect(tiled(.restore, gap: 20) == nil)
    }

    @Test func halvesCycleThroughThreeRegions() {
        for layout in WindowLayout.allCases {
            #expect(layout.cycleRegions.first == layout.region, "\(layout)")
        }
        let halves: [WindowLayout] = [.leftHalf, .rightHalf, .topHalf, .bottomHalf]
        #expect(WindowLayout.allCases.filter { $0.cycleRegions.count == 3 } == halves)
        #expect(WindowLayout.allCases.filter { $0.cycleRegions.isEmpty } == [.center, .nextDisplay, .restore])

        #expect(tiled(.leftHalf, gap: 0, step: 1) == target(.firstTwoThirds))
        #expect(tiled(.leftHalf, gap: 0, step: 2) == target(.firstThird))
        #expect(tiled(.leftHalf, gap: 0, step: 3) == target(.leftHalf))
        #expect(tiled(.rightHalf, gap: 0, step: 1) == target(.lastTwoThirds))
        #expect(tiled(.rightHalf, gap: 0, step: 2) == target(.lastThird))
        #expect(tiled(.topHalf, gap: 0, step: 1) == CGRect(x: 0, y: 25, width: 1440, height: 583))
        #expect(tiled(.topHalf, gap: 0, step: 2) == CGRect(x: 0, y: 25, width: 1440, height: 292))
        #expect(tiled(.bottomHalf, gap: 0, step: 1) == CGRect(x: 0, y: 317, width: 1440, height: 583))
        #expect(tiled(.bottomHalf, gap: 0, step: 2) == CGRect(x: 0, y: 608, width: 1440, height: 292))
        #expect(tiled(.topLeft, gap: 0, step: 1) == target(.topLeft))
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
