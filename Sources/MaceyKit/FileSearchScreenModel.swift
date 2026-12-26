import Foundation
import MaceyCore
import Observation

/// State of the pushed Search Files screen.
@MainActor
@Observable
public final class FileSearchScreenModel: ScreenModel {
    public static let fileLimit = 50

    public let title = "Search Files"
    public let placeholder = "Search files by name"

    @ObservationIgnored private let files: any FileSearching
    private(set) var lookup: Task<Void, Never>?
    @ObservationIgnored private var lookupGeneration = 0

    private var storedQuery: String
    public private(set) var results: [SearchResult] = []
    public private(set) var selection = 0

    public init(query: String, files: any FileSearching) {
        self.files = files
        self.storedQuery = query
        scheduleLookup()
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            results = []
            selection = 0
            scheduleLookup()
        }
    }

    public var selectedResult: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    /// Browses the selected folder.
    public var alternateAction: ResultAction? {
        selectedResult?.actions.first { $0.id == SearchResult.browseActionID }
    }

    public func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + delta, 0), results.count - 1)
    }

    public func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selection = index
    }

    public func teardown() {
        lookupGeneration += 1
        lookup?.cancel()
        lookup = nil
    }

    private func scheduleLookup() {
        lookup?.cancel()
        lookup = nil
        lookupGeneration += 1

        let name = LauncherDestination.searchText(storedQuery)
        guard name.count >= 2 || LauncherDestination.isPath(name) else { return }

        let generation = lookupGeneration
        let requested = storedQuery
        let files = self.files
        lookup = Task { [weak self] in
            try? await Task.sleep(for: RootScreenModel.debounce)
            guard !Task.isCancelled else { return }
            let found = await files.search(name: name, limit: Self.fileLimit)
            guard let self, !Task.isCancelled, self.storedQuery == requested,
                  self.lookupGeneration == generation
            else { return }
            let previousID = self.selectedResult?.id
            self.results = found.map(SearchResult.file)
            self.selection = previousID.flatMap { id in self.results.firstIndex { $0.id == id } } ?? 0
            self.lookup = nil
        }
    }
}
