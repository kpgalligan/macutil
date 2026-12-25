import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

// Avoid saturating the cooperative pool with simultaneous Launch Services calls during fixture scans.
@Suite(.serialized)
@MainActor
struct RootScreenModelTests {
    let fixture: Fixture
    let files = [
        FileEntry(name: "zzqx one.txt", url: URL(fileURLWithPath: "/Users/me/zzqx one.txt")),
        FileEntry(name: "zzqx two.txt", url: URL(fileURLWithPath: "/Users/me/zzqx two.txt")),
    ]

    init() throws {
        fixture = try Fixture(apps: ["Alpha"])
    }

    private func makeModel() -> RootScreenModel {
        RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.phase1,
            files: StubFiles(entries: files),
            usage: UsageStore(fileURL: fixture.usageURL)
        )
    }

    @Test func selectionKeptByIdWhenFilesArrive() async throws {
        let model = makeModel()
        await model.refreshApps()

        model.query = "zzqx"
        let rows = model.flatResults.map(\.id)
        #expect(rows == ["macey.file-search", "macey.web-search"])
        model.select(1)
        #expect(model.selectedResult?.id == "macey.web-search")

        let lookup = try #require(model.fileLookup)
        await lookup.value

        #expect(model.flatResults.count == 4)
        #expect(model.selectedResult?.id == "macey.web-search")
        #expect(model.selection == 3)
        #expect(model.fileLookup == nil)
    }

    @Test func firstFallbackSelectionFollowsItsRow() async {
        let model = makeModel()
        await model.refreshApps()
        model.query = "zzqx"
        #expect(model.selectedResult?.id == "macey.file-search")
        await model.fileLookup?.value
        #expect(model.flatResults.prefix(2).map(\.id) == files.map { "file:\($0.url.path)" })
        #expect(model.selection == 2)
        #expect(model.selectedResult?.id == "macey.file-search")
    }

    @Test func staleFileResultsAreDropped() async {
        let model = makeModel()
        await model.refreshApps()
        model.query = "zzqx"
        let stale = model.fileLookup
        model.query = "zzq"
        let current = model.fileLookup
        await stale?.value
        #expect(model.flatResults.allSatisfy { $0.kind != .file })
        await current?.value
        #expect(model.flatResults.contains { $0.kind == .file })
    }

    @Test func shortQueriesSkipFileLookup() async {
        let model = makeModel()
        model.query = "z"
        #expect(model.fileLookup == nil)
        model.query = "2+2"
        #expect(model.fileLookup == nil)
        #expect(model.selectedResult?.actions.first?.title == "Copy Answer")
    }

    @Test func clockIsSharedAcrossSearchAndDelayedFiles() async throws {
        let midnight = try #require(ISO8601DateFormatter().date(from: "2025-03-09T05:00:00Z"))
        var reads = 0
        let model = RootScreenModel(
            indexer: .init(roots: [fixture.appsRoot]), catalog: CommandCatalog.phase1,
            files: StubFiles(entries: files), usage: UsageStore(fileURL: fixture.usageURL),
            now: {
                reads += 1
                if reads <= 2 { return midnight.addingTimeInterval(-1) }
                return reads == 3 ? midnight : midnight.addingTimeInterval(86400)
            }
        )
        #expect(reads == 1)
        model.query = "02:30 ET in UTC"
        #expect(reads == 2)
        #expect(model.selectedResult?.title == "2025-03-08 07:30 UTC")
        #expect(model.fileLookup == nil)
        await model.refreshApps()
        #expect(reads == 2)
        model.preferencesDidChange()
        #expect(reads == 3)
        #expect(model.selectedResult?.id != SearchResult.calculatorID)
        let lookup = try #require(model.fileLookup)
        await lookup.value
        #expect(reads == 3)
        #expect(model.flatResults.contains { $0.kind == .file })
        model.query = "zzqx"
        let stale = try #require(model.fileLookup)
        model.query = "02:30 ET in UTC"
        #expect(reads == 5)
        #expect(stale.isCancelled)
        await stale.value
        #expect(model.fileLookup == nil)
        #expect(model.selectedResult?.title == "2025-03-10 06:30 UTC")
    }

    @Test func emptyQueryShowsSuggestionsAndCommands() async {
        let model = makeModel()
        await model.refreshApps()
        guard case .sections(let sections) = model.content else {
            Issue.record("expected sections")
            return
        }
        #expect(sections.map(\.title) == ["Suggestions", "Commands"])
        #expect(sections[0].results.map(\.title) == ["Alpha"])
    }
}

extension RootScreenModelTests {
    @Test func learnedChoiceWinsLateScanAndResetKeepsPendingFiles() async throws {
        for explicit in [false, true] {
            let usage = UsageStore(fileURL: fixture.usageURL)
            let id = "app:\(fixture.appURL("Alpha").path)"
            usage.record(id: id, query: "al")
            usage.record(id: id, query: "al")
            let model = RootScreenModel(indexer: .init(roots: [fixture.appsRoot]), catalog: CommandCatalog.all,
                                        files: StubFiles(entries: files), usage: usage)
            usage.onReset = { [weak model] in model?.rankingDidReset() }
            model.query = "al"
            let first = try #require(model.selectedResult)
            if explicit { model.select(0) }
            await model.refreshApps()
            #expect(model.flatResults.first?.id == id)
            #expect(model.selectedResult?.id == (explicit ? first.id : id))
            model.query = "zzqx"
            let lookup = try #require(model.fileLookup)
            try usage.reset()
            #expect(model.fileLookup == lookup)
            await lookup.value
            #expect(model.selectedResult?.id == CommandCatalog.askAI.id)
            #expect(model.flatResults.first?.kind == .file)
        }
    }

    @Test func savedAliasWinsLateScanUnlessSelectionWasExplicit() async throws {
        let prefs = LauncherPreferencesStore(fileURL: fixture.base.appendingPathComponent("launcher.json"))
        let appID = "app:\(fixture.appURL("Alpha").path)"
        try prefs.saveAlias("ed", for: appID)
        try prefs.setFavorites([appID])
        for manual in [false, true] {
            let root = RootScreenModel(indexer: .init(roots: [fixture.appsRoot]), catalog: CommandCatalog.all,
                                       files: StubFiles(), usage: UsageStore(fileURL: fixture.usageURL), preferences: prefs)
            root.query = "ed"
            let fuzzy = try #require(root.selectedResult)
            #expect(fuzzy.kind == .command)
            if manual { root.select(0) }
            await root.refreshApps()
            #expect(root.flatResults.first?.id == appID)
            #expect(root.selectedResult?.id == (manual ? fuzzy.id : appID))
            root.query = ""
            #expect(root.selectedResult?.id == appID)
            #expect(prefs.apps.first?.name == "Alpha")
        }
    }

    @Test func delayedFilenameKeepsBothWebAndLocalChoices() async throws {
        let file = FileEntry(name: "report.pdf", url: fixture.base.appendingPathComponent("report.pdf"))
        let model = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all,
                                    files: StubFiles(entries: [file]), usage: UsageStore(fileURL: fixture.usageURL))
        model.query = "report.pdf"
        #expect(model.selectedResult?.id == "direct-url")
        let lookup = try #require(model.fileLookup)
        await lookup.value
        #expect(model.selectedResult?.actions.first?.effect == .open(URL(string: "https://report.pdf")!))
        #expect(model.flatResults.prefix(2).map(\.kind) == [.url, .file])
        model.select(1)
        #expect(model.selectedResult?.actions.first?.effect == .open(file.url))
        #expect(model.selectedResult?.subtitle.contains(fixture.base.lastPathComponent) == true)
        model.query = "https://example.com"
        #expect(model.fileLookup == nil)
        #expect(model.flatResults.map(\.id) == ["direct-url"])
    }

    @Test func webFirstAndTemplateLookupChanges() async throws {
        let prefs = LauncherPreferencesStore(fileURL: fixture.base.appendingPathComponent("launcher.json"))
        try prefs.setFallbackOrder(["macey.web-search"])
        let model = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all, files: StubFiles(entries: files),
                                    usage: UsageStore(fileURL: fixture.usageURL), preferences: prefs)
        prefs.onChange = { [weak model] in model?.preferencesDidChange() }
        model.query = "docs A&B"
        await model.fileLookup?.value
        #expect(model.selectedResult?.id == "macey.web-search")
        let link = Quicklink(name: "Docs", destination: "https://docs.org/?q={query}", alias: "docs")
        try prefs.saveQuicklink(link)
        #expect(model.fileLookup == nil)
        #expect(model.selectedResult?.id == link.resultID)
        try prefs.deleteQuicklink(id: link.id)
        #expect(model.fileLookup != nil)
        await model.fileLookup?.value
        #expect(model.selectedResult?.id == "macey.web-search")
    }

    @Test func trailingSpaceDistinguishesSiblingPathsInBothScreens() async throws {
        let service = SpotlightFileSearch()
        let root = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all,
                                   files: service, usage: UsageStore(fileURL: fixture.usageURL))
        let pushed = FileSearchScreenModel(query: "", files: service)
        for name in ["report", "report "] {
            let file = fixture.base.appendingPathComponent(name)
            try Data().write(to: file)
            root.query = file.path
            pushed.query = file.path
            await root.fileLookup?.value
            await pushed.lookup?.value
            #expect(root.selectedResult?.actions.first?.effect == .open(file))
            #expect(pushed.selectedResult?.actions.first?.effect == .open(file))
        }
    }

    @Test func resolvePathsInBothScreensAndCancelOnTeardown() async throws {
        let service = SpotlightFileSearch()
        let file = fixture.base.appendingPathComponent("my report.pdf")
        try Data().write(to: file)
        let model = RootScreenModel(indexer: .init(roots: []), catalog: CommandCatalog.all, files: service,
                                    usage: UsageStore(fileURL: fixture.usageURL))
        model.query = "/"
        #expect(model.fileLookup != nil)
        model.query = file.path
        #expect(model.selectedResult == nil)
        await model.fileLookup?.value
        #expect(model.selectedResult?.actions.first?.effect == .open(file))
        model.query = file.path + ".missing"
        await model.fileLookup?.value
        #expect(model.flatResults.isEmpty)
        let pushed = FileSearchScreenModel(query: "~", files: service)
        await pushed.lookup?.value
        #expect(pushed.selectedResult?.id == "file:\(NSHomeDirectory())")
        pushed.query = file.path
        await pushed.lookup?.value
        #expect(pushed.selectedResult?.actions.first?.effect == .open(file))
        pushed.query = "/"
        let stale = try #require(pushed.lookup)
        pushed.teardown()
        await stale.value
        #expect(pushed.results.isEmpty && pushed.lookup == nil)
    }
}
