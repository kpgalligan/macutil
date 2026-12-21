import Foundation
import MaceyCore
import Observation

/// The editor field that has the keyboard; the name is the search field.
public enum SnippetEditorFocus: Sendable, CaseIterable {
    case name
    case keyword
    case folder
    case body
}

/// State of the pushed snippet editor. Unsaved fields live in `SnippetStore.draft`, so leaving the
/// screen with Esc or by hiding the panel keeps them.
@MainActor
@Observable
public final class SnippetEditorModel: ScreenModel {
    static let resultID = "macey.snippet-editor"
    static let tintHex = "#6b4fc4"

    public let title: String
    public let placeholder = "Snippet name"

    @ObservationIgnored private let store: SnippetStore
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let onClose: @MainActor (UUID?) -> Void
    /// The stored snippet being edited, nil for a new one.
    @ObservationIgnored private let snippetID: UUID?

    private var name: String
    private var storedKeyword: String
    private var storedFolder: String
    private var storedBody: String
    public private(set) var focus: SnippetEditorFocus
    public private(set) var problem: String?

    public init(
        snippetID: UUID?,
        store: SnippetStore,
        now: @escaping @MainActor () -> Date = { Date() },
        onClose: @escaping @MainActor (UUID?) -> Void
    ) {
        let existing = snippetID.flatMap { store.library.snippet(id: $0) }
        self.store = store
        self.now = now
        self.onClose = onClose
        self.snippetID = existing?.id
        self.title = existing == nil ? "New Snippet" : "Edit Snippet"
        if let draft = store.draft, draft.snippetID == existing?.id {
            name = draft.name
            storedKeyword = draft.keyword
            storedFolder = draft.folder
            storedBody = draft.body
        } else if let existing {
            name = existing.name
            storedKeyword = existing.keyword
            storedFolder = existing.folder
            storedBody = existing.body
        } else {
            name = ""
            storedKeyword = ""
            storedFolder = store.library.suggestedFolder
            storedBody = ""
        }
        focus = existing == nil ? .name : .body
    }

    /// The snippet's name, typed in the search field.
    public var query: String {
        get { name }
        set {
            name = newValue
            fieldChanged()
        }
    }

    public var keyword: String {
        get { storedKeyword }
        set {
            storedKeyword = newValue
            fieldChanged()
        }
    }

    public var folder: String {
        get { storedFolder }
        set {
            storedFolder = newValue
            fieldChanged()
        }
    }

    public var body: String {
        get { storedBody }
        set {
            storedBody = newValue
            fieldChanged()
        }
    }

    public var selectedResult: SearchResult? {
        var actions = [
            command(SnippetCommand.save, "Save Snippet"),
            command(SnippetCommand.discard, "Discard Changes"),
        ]
        if snippetID != nil {
            actions.append(command(SnippetCommand.delete, "Delete Snippet"))
        }
        return SearchResult(
            id: Self.resultID,
            title: title,
            subtitle: "",
            kind: .command,
            alias: nil,
            icon: .symbol(name: Snippet.symbol, tintHex: Self.tintHex),
            actions: actions
        )
    }

    public var shortcuts: [ScreenShortcut] {
        [ScreenShortcut(key: "s", title: "Save", action: command(SnippetCommand.save, "Save Snippet"))]
    }

    public func moveSelection(by delta: Int) {}

    public func perform(command: String) {
        switch command {
        case SnippetCommand.save:
            save()
        case SnippetCommand.discard:
            store.draft = nil
            onClose(nil)
        case SnippetCommand.delete:
            guard let snippetID else { return }
            store.remove(id: snippetID)
            store.draft = nil
            onClose(nil)
        case ScreenCommand.tab:
            let all = SnippetEditorFocus.allCases
            let index = all.firstIndex(of: focus) ?? 0
            focus = all[(index + 1) % all.count]
        default:
            break
        }
    }

    // MARK: - Private

    private func fieldChanged() {
        problem = nil
        store.draft = SnippetDraft(
            snippetID: snippetID,
            name: name,
            keyword: storedKeyword,
            folder: storedFolder,
            body: storedBody
        )
    }

    private func save() {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problem = "Give the snippet a name."
            return
        }
        if storedBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problem = "Add the text this snippet inserts."
            return
        }
        if let keywordProblem = store.library.keywordProblem(storedKeyword, excluding: snippetID) {
            problem = keywordProblem
            return
        }
        let id = snippetID ?? UUID()
        store.save(Snippet(
            id: id,
            name: name,
            keyword: storedKeyword,
            folder: storedFolder,
            body: storedBody,
            modifiedAt: now()
        ))
        store.draft = nil
        onClose(id)
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
