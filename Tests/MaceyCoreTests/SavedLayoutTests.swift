import CoreGraphics
import Foundation
import MaceyCore
import Testing

struct SavedLayoutTests {
    static let builtIn = WindowDisplay(
        name: "Built-in Display",
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 875)
    )
    static let studio = WindowDisplay(
        name: "Studio Display",
        frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    )
    static let left = CGRect(x: 0, y: 25, width: 700, height: 800)
    static let right = CGRect(x: 720, y: 25, width: 700, height: 800)

    let date = Date(timeIntervalSinceReferenceDate: 1000)

    private func window(
        _ app: String = "Safari", _ title: String = "News", frame: CGRect = SavedLayoutTests.left,
        bundleID: String? = nil, display: WindowDisplay = SavedLayoutTests.builtIn
    ) -> SavedWindow {
        SavedWindow(bundleID: bundleID, appName: app, title: title, frame: frame, display: display)
    }

    private func layout(_ windows: [SavedWindow]) throws -> SavedLayout {
        var library = SavedLayoutLibrary()
        let added = library.add(name: "Test", windows: windows, at: date)
        return try #require(added)
    }

    private func candidate(
        _ app: String = "Safari", _ title: String = "", minimized: Bool = false, frame: CGRect? = nil,
        bundleID: String? = nil
    ) -> WindowCandidate {
        WindowCandidate(bundleID: bundleID, appName: app, title: title, isMinimized: minimized, frame: frame)
    }

    // MARK: Library

    @Test func namesAreNormalized() {
        #expect(SavedLayoutLibrary.normalizedName("  Work desk \n") == "Work desk")
        #expect(SavedLayoutLibrary.normalizedName(" \n ") == nil)
        #expect(SavedLayoutLibrary.normalizedName("a\nb") == nil)
        #expect(SavedLayoutLibrary.normalizedName("a\u{2028}b") == nil)
        #expect(SavedLayoutLibrary.normalizedName("a\u{7}b") == nil)
        let longest = String(repeating: "x", count: 64)
        #expect(SavedLayoutLibrary.normalizedName(longest) == longest)
        #expect(SavedLayoutLibrary.normalizedName(longest + "x") == nil)
        #expect(SavedLayoutLibrary.normalizedName("Family 👨‍👩‍👧") == "Family 👨‍👩‍👧")
    }

    @Test func addSortsAndRefusesBadLayouts() {
        var library = SavedLayoutLibrary()
        #expect(library.add(name: " work ", windows: [window()], at: date)?.name == "work")
        #expect(library.add(name: "Home", windows: [window()], at: date) != nil)
        #expect(library.layouts.map(\.name) == ["Home", "work"])
        #expect(library.add(name: "WORK", windows: [window()], at: date) == nil)
        #expect(library.add(name: "", windows: [window()], at: date) == nil)
        #expect(library.add(name: "Empty", windows: [], at: date) == nil)
        #expect(library.add(name: "Flat", windows: [window(frame: .zero)], at: date) == nil)
        #expect(library.layouts.count == 2)
        #expect(library.layout(named: "Work")?.name == "work")
        #expect(library.isValid)
    }

    @Test func limitsHold() {
        var library = SavedLayoutLibrary()
        let many = Array(repeating: window(), count: 201)
        #expect(library.add(name: "Many", windows: many, at: date)?.windows.count == 200)
        for index in 1..<100 {
            #expect(library.add(name: "Layout \(index)", windows: [window()], at: date) != nil)
        }
        #expect(library.add(name: "One more", windows: [window()], at: date) == nil)
        #expect(library.layouts.count == 100)
        #expect(library.isValid)
    }

    @Test func replaceAndRemove() throws {
        var library = SavedLayoutLibrary()
        let result = library.add(name: "Work", windows: [window()], at: date)
        let added = try #require(result)
        let later = date.addingTimeInterval(60)
        let replaced = library.replaceWindows(id: added.id, windows: [window("Mail"), window("Notes")], at: later)
        #expect(replaced)
        #expect(library.layouts[0].appNames == ["Mail", "Notes"])
        #expect(library.layouts[0].savedAt == later)
        let refusedEmpty = library.replaceWindows(id: added.id, windows: [], at: later)
        let refusedUnknown = library.replaceWindows(id: UUID(), windows: [window()], at: later)
        #expect(!refusedEmpty)
        #expect(!refusedUnknown)
        #expect(library.remove(id: UUID()) == nil)
        #expect(library.remove(id: added.id)?.name == "Work")
        #expect(library.layouts.isEmpty)
    }

    @Test func matchesRankByName() {
        var library = SavedLayoutLibrary()
        for name in ["Homework", "Work desk", "Travel"] {
            _ = library.add(name: name, windows: [window()], at: date)
        }
        #expect(library.matches(query: " ").map(\.name) == ["Homework", "Travel", "Work desk"])
        #expect(library.matches(query: "work").map(\.name) == ["Work desk", "Homework"])
        #expect(library.matches(query: "zzq").isEmpty)
    }

    @Test func jsonRoundTrip() throws {
        var library = SavedLayoutLibrary()
        _ = library.add(
            name: "Work",
            windows: [window(bundleID: "com.apple.Safari"), window("Tool", "", display: Self.studio)],
            at: date
        )
        let decoded = try JSONDecoder().decode(SavedLayoutLibrary.self, from: JSONEncoder().encode(library))
        #expect(decoded == library)
        #expect(decoded.isValid)
    }

    @Test func decodedLibrariesAreChecked() throws {
        var library = SavedLayoutLibrary()
        _ = library.add(name: "Work", windows: [window()], at: date)
        let json = try #require(String(bytes: JSONEncoder().encode(library), encoding: .utf8))
        func isValid(replacing old: String, with new: String) throws -> Bool {
            #expect(json.contains(old))
            let changed = Data(json.replacingOccurrences(of: old, with: new).utf8)
            return try JSONDecoder().decode(SavedLayoutLibrary.self, from: changed).isValid
        }
        #expect(try isValid(replacing: "\"Work\"", with: "\"Play\""))
        #expect(try !isValid(replacing: "\"Work\"", with: "\" Work\""))
        #expect(try !isValid(replacing: "\"version\":1", with: "\"version\":2"))
        #expect(try !isValid(replacing: "[700,800]", with: "[0,800]"))
    }

    // MARK: Matching

    @Test func titleBeatsOrder() throws {
        let saved = try layout([window(frame: Self.left), window("Safari", "Docs", frame: Self.right)])
        let plan = saved.plan(
            candidates: [candidate("Safari", "Docs"), candidate("Safari", "News")], displays: [Self.builtIn]
        )
        #expect(plan.moves.map(\.candidate) == [1, 0])
        #expect(plan.moves.map(\.frame) == [Self.left, Self.right])
        #expect(plan.missing.isEmpty)
    }

    @Test func minimizedCandidatesPairLast() throws {
        let saved = try layout([window(), window("Safari", "Docs", frame: Self.right)])
        let plan = saved.plan(
            candidates: [candidate(minimized: true), candidate(), candidate()], displays: [Self.builtIn]
        )
        #expect(plan.moves.map(\.candidate) == [1, 2])
        let short = saved.plan(candidates: [candidate(minimized: true), candidate()], displays: [Self.builtIn])
        #expect(short.moves.map(\.candidate) == [1, 0])
    }

    @Test func windowsNeverPairAcrossApps() throws {
        let saved = try layout([
            window("Safari", "News", bundleID: "com.apple.Safari"), window("Mail", "Inbox"), window("Mail", "Draft"),
        ])
        let plan = saved.plan(
            candidates: [
                candidate("Safari", "News", frame: Self.left, bundleID: "com.example.other"),
                candidate("Mail", "News", frame: Self.left),
            ],
            displays: [Self.builtIn]
        )
        #expect(plan.moves.map(\.candidate) == [1])
        #expect(plan.missing.map(\.title) == ["News", "Draft"])
        #expect(plan.missingAppNames == ["Safari", "Mail"])
    }

    @Test func windowsInPlaceKeepTheirFrames() throws {
        let saved = try layout([window(frame: Self.left), window("Safari", "Docs", frame: Self.right)])
        let plan = saved.plan(
            candidates: [candidate("Safari", "B", frame: Self.right), candidate("Safari", "A", frame: Self.left)],
            displays: [Self.builtIn]
        )
        #expect(plan.moves.map(\.candidate) == [1, 0])
        #expect(plan.moves.map(\.frame) == [Self.left, Self.right])
    }

    @Test func sameTitledWindowsInPlaceKeepTheirFrames() throws {
        let saved = try layout([
            window("Terminal", "zsh", frame: Self.left), window("Terminal", "zsh", frame: Self.right),
        ])
        let inPlace = saved.plan(
            candidates: [
                candidate("Terminal", "zsh", frame: Self.right), candidate("Terminal", "zsh", frame: Self.left),
            ],
            displays: [Self.builtIn]
        )
        #expect(inPlace.moves.map(\.candidate) == [1, 0])
        #expect(inPlace.moves.map(\.frame) == [Self.left, Self.right])
        // A window still in place is not taken by an earlier saved window with the same title.
        let moved = CGRect(x: 300, y: 200, width: 700, height: 600)
        let oneMoved = saved.plan(
            candidates: [
                candidate("Terminal", "zsh", frame: Self.right), candidate("Terminal", "zsh", frame: moved),
            ],
            displays: [Self.builtIn]
        )
        #expect(oneMoved.moves.map(\.candidate) == [1, 0])
    }

    @Test func inPlaceComparesOriginsAndPrefersTheClosestSize() throws {
        let saved = try layout([window(frame: Self.left)])
        let elsewhere = candidate(frame: Self.right)
        let refusedSize = candidate(frame: CGRect(x: 1, y: 25, width: 900, height: 800))
        let closer = candidate(frame: CGRect(x: 0, y: 24, width: 710, height: 800))
        #expect(saved.plan(candidates: [elsewhere, refusedSize], displays: [Self.builtIn]).moves.map(\.candidate) == [1])
        #expect(
            saved.plan(candidates: [elsewhere, refusedSize, closer], displays: [Self.builtIn])
                .moves.map(\.candidate) == [2]
        )
    }

    @Test func unreadFramesFallBackToOrder() throws {
        let saved = try layout([window(frame: Self.left), window("Safari", "Docs", frame: Self.right)])
        let plan = saved.plan(candidates: [candidate(), candidate()], displays: [Self.builtIn])
        #expect(plan.moves.map(\.candidate) == [0, 1])
    }

    @Test func everythingIsMissingWithoutDisplays() throws {
        let saved = try layout([window()])
        let plan = saved.plan(candidates: [candidate("Safari", "News")], displays: [])
        #expect(plan.moves.isEmpty)
        #expect(plan.missing == saved.windows)
    }

    // MARK: Restored frame

    @Test func sameDisplayKeepsTheFrame() {
        let odd = CGRect(x: -20.5, y: 10, width: 3000, height: 50)
        let renamed = WindowDisplay(name: "Other", frame: Self.builtIn.frame, visibleFrame: Self.builtIn.frame)
        #expect(WindowGeometry.restoredFrame(odd, savedOn: Self.builtIn, displays: [Self.studio, renamed]) == odd)
        #expect(WindowGeometry.restoredFrame(odd, savedOn: Self.builtIn, displays: []) == nil)
    }

    @Test func missingDisplayFallsBackInsideTheFirst() throws {
        let saved = CGRect(x: 2400, y: 540, width: 960, height: 540)
        let frame = try #require(WindowGeometry.restoredFrame(saved, savedOn: Self.studio, displays: [Self.builtIn]))
        #expect(Self.builtIn.visibleFrame.contains(frame))
        #expect(frame.minX == 720)
        #expect(frame.width == 720)
        let huge = CGRect(x: 1000, y: -500, width: 5000, height: 5000)
        #expect(WindowGeometry.restoredFrame(huge, savedOn: Self.studio, displays: [Self.builtIn])
            == Self.builtIn.visibleFrame)
    }

    @Test func movedDisplayIsFoundByName() {
        let moved = WindowDisplay(
            name: "Studio Display",
            frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        )
        let frame = CGRect(x: 1540, y: 100, width: 800, height: 600)
        #expect(WindowGeometry.restoredFrame(frame, savedOn: Self.studio, displays: [Self.builtIn, moved])
            == CGRect(x: -1820, y: 100, width: 800, height: 600))
    }
}
