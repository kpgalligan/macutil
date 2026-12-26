import Foundation
import MaceyCore
import Observation

/// `.screenCommand` ids the Browse Folders screen handles.
public enum DirectoryBrowserCommand {
    public static let enter = "enter"
    public static let parent = "parent"
}

/// State of the pushed Browse Folders screen: one folder's items, a filter and the selection.
@MainActor
@Observable
public final class DirectoryBrowserScreenModel: ScreenModel {
    public let title = "Browse Folders"
    public let placeholder = "Filter this folder. Tab opens, Shift Tab goes up"

    @ObservationIgnored private let listing: any DirectoryListing
    /// The in-flight listing, nil when there is none.
    private(set) var load: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration = 0

    public private(set) var directory: URL
    /// The sorted items of `directory`: nil before the first listing returns.
    private var entries: [FileEntry]?
    private var unreadable = false
    private var storedQuery = ""
    /// The entries matching the query; `results` shows the first of them.
    private var matches: [FileEntry] = []
    /// The first `DirectoryBrowser.rowLimit` items matching the query.
    public private(set) var results: [SearchResult] = []
    public private(set) var selection = 0

    public init(
        path: String,
        listing: any DirectoryListing,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.listing = listing
        directory = DirectoryBrowser.start(path: path, home: home)
        open(directory)
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selection = 0
            updateResults()
        }
    }

    public var selectedResult: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    public var sectionTitle: String {
        let path = DirectoryBrowser.displayPath(directory)
        guard matches.count > DirectoryBrowser.rowLimit else { return path }
        return "\(path) · \(DirectoryBrowser.rowLimit) of \(matches.count)"
    }

    public var notice: String? {
        guard let entries, results.isEmpty else { return nil }
        if unreadable { return "Cut and Run can’t read this folder." }
        return entries.isEmpty ? "This folder is empty." : "No matching items."
    }

    /// Opens a folder in Finder or reveals a file there. The short title keeps the footer within the panel.
    public var alternateAction: ResultAction? {
        guard let result = selectedResult else { return nil }
        let id = result.kind == .folder ? "open" : "reveal"
        return result.actions.first { $0.id == id }
            .map { ResultAction(id: $0.id, title: "Finder", effect: $0.effect) }
    }

    public var shortcuts: [ScreenShortcut] {
        guard let action = selectedResult?.actions.first(where: { $0.id == "terminal" }) else { return [] }
        return [ScreenShortcut(key: "t", title: "Terminal", action: action)]
    }

    public func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + delta, 0), results.count - 1)
    }

    public func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selection = index
    }

    public func perform(command: String) {
        switch command {
        case DirectoryBrowserCommand.enter, ScreenCommand.tab:
            guard results.indices.contains(selection), matches[selection].isDirectory else { return }
            open(matches[selection].url)
        case DirectoryBrowserCommand.parent, ScreenCommand.backTab:
            guard let parent = DirectoryBrowser.parent(of: directory) else { return }
            open(parent, leaving: directory)
        default:
            break
        }
    }

    public func teardown() {
        loadGeneration += 1
        load?.cancel()
        load = nil
    }

    /// Lists `target`, then shows it. The current folder stays until the listing returns.
    /// `child` is the folder to select when going up.
    private func open(_ target: URL, leaving child: URL? = nil) {
        load?.cancel()
        loadGeneration += 1
        let generation = loadGeneration
        let listing = self.listing
        load = Task { [weak self] in
            let found = await Self.sortedContents(of: target, listing: listing)
            guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
            // The first listing fills the folder already on screen, so it keeps a filter typed meanwhile.
            if self.entries != nil || target.path != self.directory.path { self.storedQuery = "" }
            self.directory = target
            self.entries = found ?? []
            self.unreadable = found == nil
            self.updateResults()
            self.selection = child.flatMap { child in
                self.results.firstIndex { $0.id == Self.rowID(child) }
            } ?? 0
            self.load = nil
        }
    }

    private nonisolated static func sortedContents(
        of directory: URL, listing: any DirectoryListing
    ) async -> [FileEntry]? {
        await listing.contents(of: directory).map(DirectoryBrowser.sorted)
    }

    private func updateResults() {
        matches = DirectoryBrowser.filtered(entries ?? [], query: storedQuery)
        results = matches.prefix(DirectoryBrowser.rowLimit).map(row(for:))
    }

    private static func rowID(_ url: URL) -> String {
        "file:\(url.path)"
    }

    private func row(for entry: FileEntry) -> SearchResult {
        let url = entry.url
        let reveal = ResultAction(id: "reveal", title: "Reveal in Finder", effect: .revealInFinder(url))
        let copyPath = ResultAction(id: "copy-path", title: "Copy Path", effect: .copyText(url.path))
        let preview = ResultAction(id: "preview", title: "Preview", effect: .previewFile(url))
        var actions: [ResultAction]
        if entry.isDirectory {
            actions = [
                Self.command(DirectoryBrowserCommand.enter, "Open Folder"),
                ResultAction(id: "open", title: "Open in Finder", effect: .open(url)),
                ResultAction(id: "terminal", title: "Open in Terminal", effect: .openInTerminal(url)),
                reveal,
                copyPath,
                preview,
            ]
        } else {
            actions = [
                ResultAction(id: "open", title: "Open File", effect: .open(url)),
                reveal,
                copyPath,
                preview,
                ResultAction(id: "terminal", title: "Open Folder in Terminal", effect: .openInTerminal(directory)),
            ]
        }
        if DirectoryBrowser.parent(of: directory) != nil {
            actions.append(Self.command(DirectoryBrowserCommand.parent, "Go to Enclosing Folder"))
        }
        return SearchResult(
            id: Self.rowID(url),
            title: entry.name,
            subtitle: "",
            kind: entry.isDirectory ? .folder : .file,
            alias: nil,
            icon: .fileIcon(url),
            actions: actions
        )
    }

    private static func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
