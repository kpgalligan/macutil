import Foundation
import MaceyCore
import Observation

/// State of the root search screen: apps, listed commands, files, calculator and fallbacks.
@MainActor
@Observable
public final class RootScreenModel: ScreenModel {
    public static let fileLimit = 5
    public static let debounce: Duration = .milliseconds(150)

    public let title = "Cut and Run"
    public let placeholder = "Search apps, files and commands"

    @ObservationIgnored private let indexer: AppIndexer
    @ObservationIgnored private let catalog: [CommandDescriptor]
    @ObservationIgnored private let files: any FileSearching
    @ObservationIgnored private let preferences: LauncherPreferencesStore?
    @ObservationIgnored public var onAppsChanged: (@MainActor ([AppEntry]) -> Void)?
    @ObservationIgnored private var scanGeneration = 0
    @ObservationIgnored private var explicitlySelected = false
    @ObservationIgnored private let usage: UsageStore
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var evaluationDate: Date
    @ObservationIgnored private var apps: [AppEntry] = []
    @ObservationIgnored private var scriptResults: [SearchResult] = []
    @ObservationIgnored private var fileEntries: [FileEntry] = []
    @ObservationIgnored private var lookupGeneration = 0

    private var storedQuery = ""
    public private(set) var content: RootContent = .sections([])
    public private(set) var selection = 0
    /// The in-flight debounced file lookup for the current query, nil when there is none.
    public private(set) var fileLookup: Task<Void, Never>?

    public init(
        indexer: AppIndexer, catalog: [CommandDescriptor], files: any FileSearching, usage: UsageStore,
        preferences: LauncherPreferencesStore? = nil,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.now = now
        evaluationDate = now()
        self.preferences = preferences
        self.indexer = indexer
        self.catalog = catalog
        self.files = files
        self.usage = usage
        recompute()
    }

    public var query: String {
        get { storedQuery }
        set {
            evaluationDate = now()
            explicitlySelected = false
            storedQuery = newValue
            fileEntries = []
            recompute()
            selection = 0
            scheduleFileLookup()
        }
    }

    /// Results in display order, flattened across sections.
    public var flatResults: [SearchResult] {
        switch content {
        case .calculator(let expression, let result):
            return [.calculator(expression: expression, result: result)]
        case .sections(let sections):
            return sections.flatMap(\.results)
        }
    }

    public var selectedResult: SearchResult? {
        let results = flatResults
        return results.indices.contains(selection) ? results[selection] : nil
    }

    /// Browses the selected folder.
    public var alternateAction: ResultAction? {
        selectedResult?.actions.first { $0.id == SearchResult.browseActionID }
    }

    public func moveSelection(by delta: Int) {
        let count = flatResults.count
        guard count > 0 else { return }
        explicitlySelected = true
        selection = min(max(selection + delta, 0), count - 1)
    }

    public func select(_ index: Int) {
        guard flatResults.indices.contains(index) else { return }
        explicitlySelected = true
        selection = index
    }

    /// Rescans applications off the main thread and recomputes content, keeping the selection by id.
    public func refreshApps() async {
        scanGeneration += 1
        let generation = scanGeneration
        let indexer = self.indexer
        let scanned = await Task.detached { indexer.scan() }.value
        guard scanGeneration == generation, !Task.isCancelled else { return }
        apps = scanned
        preferences?.updateApps(scanned)
        onAppsChanged?(scanned)
        recomputeKeepingSelection(catalogChanged: true)
    }

    public func preferencesDidChange() {
        evaluationDate = now()
        if !search.shouldSearchFiles(for: storedQuery, now: evaluationDate) { fileEntries = [] }
        recomputeKeepingSelection(catalogChanged: true)
        scheduleFileLookup()
    }

    func updateScriptResults(_ rows: [SearchResult]) {
        scriptResults = rows
        recomputeKeepingSelection(catalogChanged: true)
    }

    private var search: RootSearch {
        RootSearch(
            apps: apps, commands: catalog, usage: usage.history,
            preferences: preferences?.value ?? .init(), scriptResults: scriptResults
        )
    }

    public func rankingDidReset() {
        let previousID = selectedResult?.id
        recompute()
        if explicitlySelected, let index = flatResults.firstIndex(where: { $0.id == previousID }) {
            selection = index
        } else {
            explicitlySelected = false
            selection = 0
        }
    }

    func recordPrimary(_ result: SearchResult, query: String, usage: UsageStore) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.kind == .quicklink && !search.canLearn(result) {
            usage.record(id: result.id)
        } else if search.canLearn(result) {
            let alias = result.alias?.lowercased() == trimmed.lowercased()
            usage.record(id: result.id, query: alias ? nil : trimmed)
        }
    }

    private func recompute() {
        content = search.content(for: storedQuery, files: fileEntries, now: evaluationDate,
                                 preferredID: usage.preferredID(for: storedQuery))
    }

    private func recomputeKeepingSelection(catalogChanged: Bool = false) {
        let previousID = selectedResult?.id
        recompute()
        let trimmed = storedQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let first = flatResults.first
        if catalogChanged && !explicitlySelected && (trimmed.isEmpty || first?.alias == trimmed
            || first?.id == usage.preferredID(for: storedQuery)) {
            selection = 0
        } else if let previousID, let index = flatResults.firstIndex(where: { $0.id == previousID }) {
            selection = index
        } else {
            explicitlySelected = false
            selection = 0
        }
    }

    private func scheduleFileLookup() {
        fileLookup?.cancel()
        fileLookup = nil
        lookupGeneration += 1

        let name = LauncherDestination.searchText(storedQuery)
        guard search.shouldSearchFiles(for: name, now: evaluationDate) else { return }

        let generation = lookupGeneration
        let requested = storedQuery
        let files = self.files
        fileLookup = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            let found = await files.search(name: name, limit: Self.fileLimit)
            guard let self, !Task.isCancelled, self.storedQuery == requested,
                  self.lookupGeneration == generation
            else { return }
            self.fileEntries = found
            self.recomputeKeepingSelection()
            self.fileLookup = nil
        }
    }
}
