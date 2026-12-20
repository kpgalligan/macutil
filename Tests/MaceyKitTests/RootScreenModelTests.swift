import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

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
