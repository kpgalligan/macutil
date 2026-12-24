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
    @ObservationIgnored private let usage: UsageStore
    @ObservationIgnored private var apps: [AppEntry] = []
    @ObservationIgnored private var fileEntries: [FileEntry] = []
    @ObservationIgnored private var lookupGeneration = 0

    private var storedQuery = ""
    public private(set) var content: RootContent = .sections([])
    public private(set) var selection = 0
    /// The in-flight debounced file lookup for the current query, nil when there is none.
    @ObservationIgnored public private(set) var fileLookup: Task<Void, Never>?

    public init(indexer: AppIndexer, catalog: [CommandDescriptor], files: any FileSearching, usage: UsageStore) {
        self.indexer = indexer
        self.catalog = catalog
        self.files = files
        self.usage = usage
        recompute()
    }

    public var query: String {
        get { storedQuery }
        set {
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

    public func moveSelection(by delta: Int) {
        let count = flatResults.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    public func select(_ index: Int) {
        guard flatResults.indices.contains(index) else { return }
        selection = index
    }

    /// Rescans applications off the main thread and recomputes content, keeping the selection by id.
    public func refreshApps() async {
        let indexer = self.indexer
        let scanned = await Task.detached { indexer.scan() }.value
        apps = scanned
        recomputeKeepingSelection()
    }

    private func recompute() {
        let search = RootSearch(apps: apps, commands: catalog, usage: usage.history)
        content = search.content(for: storedQuery, files: fileEntries, now: Date())
    }

    private func recomputeKeepingSelection() {
        let previousID = selectedResult?.id
        recompute()
        if let previousID, let index = flatResults.firstIndex(where: { $0.id == previousID }) {
            selection = index
        } else {
            selection = 0
        }
    }

    private func scheduleFileLookup() {
        fileLookup?.cancel()
        fileLookup = nil
        lookupGeneration += 1

        let trimmed = storedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, Calculator.evaluate(trimmed) == nil else { return }

        let generation = lookupGeneration
        let requested = storedQuery
        let files = self.files
        fileLookup = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            let found = await files.search(name: trimmed, limit: Self.fileLimit)
            guard let self, !Task.isCancelled, self.storedQuery == requested,
                  self.lookupGeneration == generation
            else { return }
            self.fileEntries = found
            self.recomputeKeepingSelection()
            self.fileLookup = nil
        }
    }
}
