import AppKit
import Foundation
import MaceyCore
@testable import MaceyKit
import SwiftUI
import Testing

/// Folder contents keyed by path; a missing key is an unreadable folder.
struct FakeDirectoryListing: DirectoryListing {
    let folders: [String: [FileEntry]]

    func contents(of directory: URL) async -> [FileEntry]? {
        folders[directory.path]
    }
}

@MainActor
struct DirectoryBrowserScreenTests {
    private static func entry(_ path: String, folder: Bool = false) -> FileEntry {
        let url = URL(fileURLWithPath: path, isDirectory: folder)
        return FileEntry(name: url.lastPathComponent, url: url, isDirectory: folder)
    }

    private static let many = (1...150).map { entry("/work/many/item \($0)") }

    private let listing = FakeDirectoryListing(folders: [
        "/": [entry("/work", folder: true)],
        "/work": [
            entry("/work/b.txt"), entry("/work/src", folder: true), entry("/work/a.txt"),
            entry("/work/docs", folder: true), entry("/work/empty", folder: true),
            entry("/work/locked", folder: true), entry("/work/many", folder: true),
        ],
        "/work/src": [entry("/work/src/main.swift")],
        "/work/docs": [entry("/work/docs/guide.md")],
        "/work/empty": [],
        "/work/many": many,
    ])

    private func browser(_ path: String) async -> DirectoryBrowserScreenModel {
        let screen = DirectoryBrowserScreenModel(
            path: path, listing: listing, home: URL(fileURLWithPath: "/work", isDirectory: true)
        )
        await screen.load?.value
        return screen
    }

    private func select(_ title: String, in screen: DirectoryBrowserScreenModel) throws {
        screen.select(try #require(screen.results.firstIndex { $0.title == title }))
    }

    // MARK: Screen model

    @Test func startsAtHomeOrTheGivenPath() async {
        let screen = DirectoryBrowserScreenModel(
            path: "", listing: listing, home: URL(fileURLWithPath: "/work", isDirectory: true)
        )
        #expect(screen.load != nil)
        #expect(screen.notice == nil)
        #expect(screen.results.isEmpty)
        await screen.load?.value
        #expect(screen.load == nil)
        #expect(screen.directory.path == "/work")
        #expect(screen.sectionTitle == "/work")
        #expect(screen.results.map(\.title) == ["docs", "empty", "locked", "many", "src", "a.txt", "b.txt"])
        #expect(await browser("/work/src").directory.path == "/work/src")
    }

    @Test func rowActions() async throws {
        let screen = await browser("/work")
        let docs = try #require(screen.selectedResult)
        #expect(docs.id == "file:/work/docs")
        #expect(docs.kind == .folder && docs.subtitle.isEmpty)
        #expect(docs.actions.map(\.id) == ["enter", "open", "terminal", "reveal", "copy-path", "preview", "parent"])
        #expect(docs.actions.first?.effect == .screenCommand(DirectoryBrowserCommand.enter))
        #expect(screen.alternateAction?.title == "Finder")
        #expect(screen.alternateAction?.effect == .open(Self.entry("/work/docs", folder: true).url))
        #expect(screen.shortcuts.map(\.key) == ["t"])
        #expect(screen.shortcuts.first?.action.title == "Open in Terminal")

        try select("a.txt", in: screen)
        let file = try #require(screen.selectedResult)
        #expect(file.kind == .file)
        #expect(file.actions.map(\.id) == ["open", "reveal", "copy-path", "preview", "terminal", "parent"])
        #expect(file.actions.first?.title == "Open File")
        #expect(screen.alternateAction?.title == "Finder")
        #expect(screen.alternateAction?.effect == .revealInFinder(Self.entry("/work/a.txt").url))
        #expect(screen.shortcuts.first?.action.title == "Open Folder in Terminal")
        #expect(screen.shortcuts.first?.action.effect == .openInTerminal(screen.directory))
    }

    @Test(arguments: ["docs", "a.txt"])
    func footerFitsThePanel(row: String) async throws {
        let screen = await browser("/work")
        try select(row, in: screen)
        let footer = FooterBar(
            screenTitle: screen.title,
            primaryTitle: screen.selectedResult?.actions.first?.title,
            alternateTitle: screen.alternateAction?.title,
            shortcuts: screen.shortcuts
        )
        // The width at which no title is truncated.
        let width = NSHostingView(rootView: footer.fixedSize()).fittingSize.width
        #expect(width > 0 && width <= Theme.panelWidth)
    }

    @Test func enteringOpensFoldersOnly() async throws {
        let screen = await browser("/work")
        try select("src", in: screen)
        screen.perform(command: DirectoryBrowserCommand.enter)
        #expect(screen.directory.path == "/work")
        #expect(screen.results.count == 7)
        await screen.load?.value
        #expect(screen.directory.path == "/work/src")
        #expect(screen.results.map(\.title) == ["main.swift"])
        #expect(screen.selection == 0)
        screen.perform(command: ScreenCommand.tab)
        #expect(screen.load == nil)
        #expect(screen.directory.path == "/work/src")
    }

    @Test func goingUpSelectsTheFolderLeft() async {
        let screen = await browser("/work/src")
        screen.query = "main"
        screen.perform(command: DirectoryBrowserCommand.parent)
        await screen.load?.value
        #expect(screen.directory.path == "/work")
        #expect(screen.query.isEmpty)
        #expect(screen.selectedResult?.title == "src")

        screen.perform(command: ScreenCommand.backTab)
        await screen.load?.value
        #expect(screen.directory.path == "/")
        #expect(screen.selectedResult?.title == "work")
        #expect(screen.selectedResult?.actions.contains { $0.id == "parent" } == false)
        screen.perform(command: ScreenCommand.backTab)
        #expect(screen.load == nil)
        #expect(screen.directory.path == "/")
    }

    @Test(arguments: [
        ("/work/locked", "Cut and Run can’t read this folder."),
        ("/work/empty", "This folder is empty."),
    ])
    func noticesStillAllowGoingUp(path: String, notice: String) async {
        let screen = await browser(path)
        #expect(screen.notice == notice)
        #expect(screen.selectedResult == nil && screen.alternateAction == nil && screen.shortcuts.isEmpty)
        screen.perform(command: ScreenCommand.backTab)
        await screen.load?.value
        #expect(screen.notice == nil)
        #expect(screen.selectedResult?.id == "file:\(path)")
    }

    @Test func filterNarrowsAndResetsSelection() async {
        let screen = await browser("/work")
        screen.moveSelection(by: 100)
        #expect(screen.selection == 6)
        screen.query = "txt"
        #expect(screen.selection == 0)
        #expect(screen.results.map(\.title) == ["a.txt", "b.txt"])
        #expect(screen.notice == nil)
        screen.query = "qq"
        #expect(screen.results.isEmpty)
        #expect(screen.notice == "No matching items.")
        screen.moveSelection(by: 1)
        #expect(screen.selection == 0)
    }

    @Test func aFilterTypedDuringTheFirstListingIsKept() async {
        let screen = DirectoryBrowserScreenModel(path: "/work", listing: listing)
        screen.query = "src"
        #expect(screen.notice == nil)
        await screen.load?.value
        #expect(screen.query == "src")
        #expect(screen.results.map(\.title) == ["src"])
    }

    @Test func longFoldersAreCapped() async {
        let screen = await browser("/work/many")
        #expect(screen.results.count == DirectoryBrowser.rowLimit)
        #expect(screen.sectionTitle == "/work/many · 100 of 150")
        screen.query = "150"
        #expect(screen.results.map(\.title) == ["item 150"])
        #expect(screen.sectionTitle == "/work/many")
    }

    @Test func aSupersededListingIsDropped() async throws {
        let screen = await browser("/work")
        try select("src", in: screen)
        screen.perform(command: DirectoryBrowserCommand.enter)
        let superseded = screen.load
        try select("docs", in: screen)
        screen.perform(command: DirectoryBrowserCommand.enter)
        await superseded?.value
        await screen.load?.value
        #expect(screen.directory.path == "/work/docs")
        #expect(screen.results.map(\.title) == ["guide.md"])
    }

    @Test func teardownDropsTheListing() async throws {
        let screen = await browser("/work")
        screen.perform(command: DirectoryBrowserCommand.enter)
        let load = try #require(screen.load)
        screen.teardown()
        #expect(screen.load == nil)
        await load.value
        #expect(screen.directory.path == "/work")
    }

    // MARK: Through the launcher

    private final class Counter {
        var count = 0
    }

    private struct Launcher {
        let model: LauncherModel
        let performer: StubPerformer
        let usage: UsageStore
        let dismissals: Counter

        @MainActor var browser: DirectoryBrowserScreenModel? { model.top as? DirectoryBrowserScreenModel }
    }

    private func launcher() throws -> Launcher {
        let fixture = try Fixture(apps: [])
        let files = StubFiles(entries: [Self.entry("/work/docs", folder: true)])
        let usage = UsageStore(fileURL: fixture.usageURL)
        let performer = StubPerformer()
        let root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]), catalog: [], files: files, usage: usage
        )
        let listing = self.listing
        let model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            switch screen {
            case .fileSearch: FileSearchScreenModel(query: query, files: files)
            case .directoryBrowser: DirectoryBrowserScreenModel(path: query, listing: listing)
            default: nil
            }
        }
        let dismissals = Counter()
        model.onDismiss = { dismissals.count += 1 }
        return Launcher(model: model, performer: performer, usage: usage, dismissals: dismissals)
    }

    @Test func commandReturnBrowsesARootFolder() async throws {
        let launcher = try launcher()
        launcher.model.query = "/work/docs"
        #expect(launcher.model.root.alternateAction == nil)
        await launcher.model.root.fileLookup?.value
        #expect(launcher.model.root.selectedResult?.kind == .folder)
        #expect(launcher.model.root.alternateAction?.title == "Browse Folder")
        launcher.model.performAlternate()
        #expect(launcher.model.topScreenID == .directoryBrowser)
        #expect(launcher.browser?.directory.path == "/work/docs")
        #expect(launcher.usage.history.records.isEmpty)
        #expect(launcher.dismissals.count == 0)
        launcher.model.escape()
        #expect(launcher.model.top === launcher.model.root)
        #expect(launcher.model.query == "/work/docs")
    }

    @Test func commandReturnBrowsesASearchFilesFolder() async throws {
        let launcher = try launcher()
        launcher.model.push(.fileSearch, query: "docs")
        let search = try #require(launcher.model.top as? FileSearchScreenModel)
        await search.lookup?.value
        launcher.model.performAlternate()
        #expect(launcher.browser?.directory.path == "/work/docs")
        launcher.model.escape()
        #expect(launcher.model.top === search)
    }

    @Test func tabKeysMoveThroughFolders() async throws {
        let launcher = try launcher()
        launcher.model.push(.directoryBrowser, query: "/work")
        let screen = try #require(launcher.browser)
        await screen.load?.value
        launcher.model.handleTab()
        await screen.load?.value
        #expect(screen.directory.path == "/work/docs")

        launcher.model.actionsVisible = true
        launcher.model.handleBackTab()
        #expect(screen.load == nil)
        launcher.model.actionsVisible = false
        launcher.model.handleBackTab()
        await screen.load?.value
        #expect(screen.directory.path == "/work")

        launcher.model.performPrimary()
        await screen.load?.value
        #expect(screen.directory.path == "/work/docs")
        #expect(launcher.performer.effects.isEmpty && launcher.dismissals.count == 0)
    }

    @Test func commandReturnOpensABrowsedFolderInFinder() async throws {
        let launcher = try launcher()
        launcher.model.push(.directoryBrowser, query: "/work")
        await launcher.browser?.load?.value
        launcher.model.performAlternate()
        #expect(launcher.performer.effects == [.open(Self.entry("/work/docs", folder: true).url)])
        #expect(launcher.dismissals.count == 1)
    }

    @Test func terminalActionsDismissWithoutUsage() async throws {
        let launcher = try launcher()
        launcher.model.push(.directoryBrowser, query: "/work")
        await launcher.browser?.load?.value
        let docs = Self.entry("/work/docs", folder: true).url
        #expect(launcher.model.performShortcut("t"))
        #expect(launcher.performer.effects == [.openInTerminal(docs)])
        #expect(launcher.dismissals.count == 1)

        launcher.model.actionsVisible = true
        launcher.model.actionQuery = "Terminal"
        launcher.model.performPrimary()
        #expect(launcher.performer.effects == [.openInTerminal(docs), .openInTerminal(docs)])
        #expect(launcher.dismissals.count == 2)
        #expect(launcher.usage.history.records.isEmpty)
    }

    @Test func shiftTabIsHandledOnlyByTheBrowser() async throws {
        let launcher = try launcher()
        launcher.model.query = "docs"
        launcher.model.handleBackTab()
        #expect(launcher.model.top === launcher.model.root)
        #expect(launcher.model.query == "docs")

        let coordinator = SearchTextField.Coordinator(model: launcher.model)
        let backTab = #selector(NSResponder.insertBacktab(_:))
        #expect(!coordinator.control(NSTextField(), textView: NSTextView(), doCommandBy: backTab))
        launcher.model.push(.fileSearch, query: "")
        #expect(!coordinator.control(NSTextField(), textView: NSTextView(), doCommandBy: backTab))
        launcher.model.push(.directoryBrowser, query: "/work/docs")
        let screen = try #require(launcher.browser)
        await screen.load?.value
        #expect(coordinator.control(NSTextField(), textView: NSTextView(), doCommandBy: backTab))
        await screen.load?.value
        #expect(screen.directory.path == "/work")
    }

    // MARK: System listing

    /// Symlinks into /private, which `resolvingSymlinksInPath` handles specially.
    @Test(arguments: ["/tmp", "/var", "/etc"])
    func systemListingReadsSystemSymlinks(path: String) async throws {
        let entries = try #require(await SystemDirectoryListing().contents(of: URL(fileURLWithPath: path)))
        #expect(entries.allSatisfy { $0.url.path == "\(path)/\($0.name)" })
    }

    @Test func systemListingReadsVisibleItems() async throws {
        let manager = FileManager.default
        let base = manager.temporaryDirectory
            .appendingPathComponent("DirectoryBrowserTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: base) }
        for folder in ["real/inner", "Tool.app"] {
            try manager.createDirectory(at: base.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        for file in ["note.txt", ".hidden"] {
            try Data().write(to: base.appendingPathComponent(file))
        }
        let link = base.appendingPathComponent("link")
        try manager.createSymbolicLink(at: link, withDestinationURL: base.appendingPathComponent("real"))

        let listing = SystemDirectoryListing()
        let entries = try #require(await listing.contents(of: base))
        let folders = Dictionary(uniqueKeysWithValues: entries.map { ($0.name, $0.isDirectory) })
        #expect(folders == ["real": true, "Tool.app": false, "note.txt": false, "link": true])
        #expect(entries.allSatisfy { $0.url.path == base.appendingPathComponent($0.name).path })

        let linked = try #require(await listing.contents(of: link))
        #expect(linked.map(\.url.path) == [link.path + "/inner"])
        #expect(await listing.contents(of: base.appendingPathComponent("missing")) == nil)
        #expect(await listing.contents(of: base.appendingPathComponent("note.txt")) == nil)

        let typed = await SpotlightFileSearch().search(name: base.path, limit: 5)
        #expect(typed.map(\.isDirectory) == [true])
    }
}
