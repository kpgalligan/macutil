import Foundation
import MaceyCore
import Observation

@MainActor
@Observable
final class ScriptListScreenModel: ScreenModel {
    let title = "Script Commands"
    let placeholder = "Search scripts by name"
    private let store: ScriptStore
    private var index = 0
    var query = "" {
        didSet { index = 0 }
    }

    init(store: ScriptStore) {
        self.store = store
    }

    var results: [SearchResult] {
        let rows = store.entries.map(\.result)
        guard !query.isEmpty else { return rows }
        return rows.compactMap { row -> (row: SearchResult, score: Int)? in
            guard let score = FuzzyMatcher.score(query: query, candidate: row.title) else { return nil }
            return (row, score)
        }.sorted { $0.score > $1.score }.map(\.row)
    }

    var status: String? {
        if store.directory == nil { return "Choose a script folder in Settings → General." }
        if store.isLoading { return "Looking for scripts…" }
        if let notice = store.notice { return notice }
        if store.entries.isEmpty { return "No shell scripts in this folder." }
        return results.isEmpty ? "No matching scripts." : nil
    }

    var selection: Int { min(index, max(0, results.count - 1)) }

    var selectedResult: SearchResult? {
        let rows = results
        return rows.isEmpty ? nil : rows[min(index, rows.count - 1)]
    }

    func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        self.index = index
    }

    func moveSelection(by delta: Int) {
        index = min(max(0, selection + delta), max(0, results.count - 1))
    }
}

@MainActor
@Observable
final class ScriptInputScreenModel: ScreenModel {
    let title = "Script"
    let placeholder = "Enter one argument or leave blank"
    var query = ""
    private let store: ScriptStore
    private let runner: any ScriptRunning
    private let openedEntry: ScriptEntry?
    private var active = true
    private(set) var submittedInput: String?
    private(set) var isRunning = false
    private(set) var output: ScriptOutput?
    private(set) var errorMessage: String?
    @ObservationIgnored private(set) var runTask: Task<Void, Never>?

    init(scriptID: String, store: ScriptStore, runner: any ScriptRunning) {
        self.store = store
        self.runner = runner
        openedEntry = store.entries.first { $0.id == scriptID }
    }

    var entry: ScriptEntry? {
        guard let openedEntry, store.entries.contains(openedEntry) else { return nil }
        return openedEntry
    }

    var selectedResult: SearchResult? {
        guard active, !isRunning, let entry else { return nil }
        let row = entry.result
        return SearchResult(
            id: row.id, title: row.title, subtitle: row.subtitle, kind: row.kind, alias: nil, icon: row.icon,
            actions: [ResultAction(id: "run-script", title: "Run Script", effect: .screenCommand("run-script"))]
        )
    }

    func moveSelection(by delta: Int) {}

    func perform(command: String) {
        guard command == "run-script", active, !isRunning, let entry, let directory = store.directory else { return }
        output = nil
        errorMessage = nil
        submittedInput = nil
        let input = query
        guard !input.utf8.contains(0) else {
            errorMessage = "Remove the null character from the argument."
            return
        }
        submittedInput = input
        isRunning = true
        let runner = self.runner
        runTask = Task { [weak self] in
            do {
                let result = try await runner.run(entry, in: directory, input: input)
                guard let self, self.active else { return }
                self.output = result
            } catch {
                guard let self, self.active else { return }
                self.errorMessage = "Could not run the script. Check the file and folder permissions. \(error.localizedDescription)"
            }
            self?.isRunning = false
            self?.runTask = nil
        }
    }

    func teardown() {
        active = false
        runTask?.cancel()
        runTask = nil
        isRunning = false
    }
}
