import Foundation
import MaceyCore
import Testing

struct DirectoryBrowserTests {
    private func file(_ name: String) -> FileEntry {
        FileEntry(name: name, url: URL(fileURLWithPath: "/work/\(name)", isDirectory: false))
    }

    private func folder(_ name: String) -> FileEntry {
        FileEntry(name: name, url: URL(fileURLWithPath: "/work/\(name)", isDirectory: true), isDirectory: true)
    }

    @Test func foldersSortFirstInFinderOrder() {
        let entries = [file("note 10.txt"), folder("zeta"), file("Note 2.txt"), folder("Alpha"), file("a.txt")]
        #expect(DirectoryBrowser.sorted(entries).map(\.name) == ["Alpha", "zeta", "a.txt", "Note 2.txt", "note 10.txt"])
    }

    @Test func filterKeepsBestMatchesFirst() {
        let entries = [folder("my-notes"), file("notes"), folder("b-old"), file("a-old"), file("zebra")]
        #expect(DirectoryBrowser.filtered(entries, query: "") == entries)
        #expect(DirectoryBrowser.filtered(entries, query: "  ") == entries)
        #expect(DirectoryBrowser.filtered(entries, query: "notes").map(\.name) == ["notes", "my-notes"])
        #expect(DirectoryBrowser.filtered(entries, query: "old").map(\.name) == ["b-old", "a-old"])
        #expect(DirectoryBrowser.filtered(entries, query: "qq").isEmpty)
    }

    @Test func parentStopsAtTheRoot() {
        #expect(DirectoryBrowser.parent(of: URL(fileURLWithPath: "/work/a", isDirectory: true))?.path == "/work")
        #expect(DirectoryBrowser.parent(of: URL(fileURLWithPath: "/work"))?.path == "/")
        #expect(DirectoryBrowser.parent(of: URL(fileURLWithPath: "/")) == nil)
    }

    @Test func startUsesPathsAndFallsBackToHome() {
        let home = URL(fileURLWithPath: "/home-stub", isDirectory: true)
        #expect(DirectoryBrowser.start(path: "", home: home) == home)
        #expect(DirectoryBrowser.start(path: "work", home: home) == home)
        #expect(DirectoryBrowser.start(path: "/work/a/../b/", home: home).path == "/work/b")
        #expect(DirectoryBrowser.start(path: "~/x", home: home).path == NSHomeDirectory() + "/x")
        #expect(DirectoryBrowser.displayPath(URL(fileURLWithPath: NSHomeDirectory() + "/x")) == "~/x")
        #expect(DirectoryBrowser.displayPath(URL(fileURLWithPath: "/work")) == "/work")
    }

    @Test func folderRowsOfferBrowsing() {
        let entry = folder("docs")
        let row = SearchResult.file(entry)
        #expect(row.id == "file:/work/docs")
        #expect(row.kind == .folder)
        #expect(row.subtitle == "/work")
        #expect(row.actions == [
            ResultAction(id: "open", title: "Open in Finder", effect: .open(entry.url)),
            ResultAction(
                id: SearchResult.browseActionID, title: "Browse Folder",
                effect: .pushScreen(.directoryBrowser, query: "/work/docs")
            ),
            ResultAction(id: "reveal", title: "Reveal in Finder", effect: .revealInFinder(entry.url)),
            ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText("/work/docs")),
            ResultAction(id: "terminal", title: "Open in Terminal", effect: .openInTerminal(entry.url)),
            ResultAction(id: "preview", title: "Preview", effect: .previewFile(entry.url)),
        ])
        let search = RootSearch(apps: [], commands: [], usage: UsageHistory())
        #expect(!search.canLearn(row))
    }

    @Test func fileRowsAreUnchanged() {
        let row = SearchResult.file(file("a.txt"))
        #expect(row.kind == .file)
        #expect(row.actions.map(\.id) == ["open", "reveal", "copy-path", "preview"])
        #expect(row.actions.first?.title == "Open File")
    }

    @Test func catalogEntry() throws {
        let command = CommandCatalog.browseFolders
        #expect(CommandCatalog.all.contains(command))
        #expect(command.id == ScreenID.directoryBrowser.rawValue)
        #expect(command.effect(query: "") == .pushScreen(.directoryBrowser, query: ""))
        #expect(!command.listedWhenEmpty && !command.usableAsFallback)
        #expect(HotKeyAction.command(id: command.id)?.target == .screen(.directoryBrowser))
    }
}
