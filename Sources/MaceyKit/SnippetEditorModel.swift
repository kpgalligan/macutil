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

/// The editor retains unsaved fields in memory across Esc and panel dismissal.
/// Clip drafts are separate from ordinary snippet drafts.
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

    @ObservationIgnored private let clipID: UUID?

    private var name: String
    private var storedKeyword: String
    private var storedFolder: String
    private var storedBody: String
    public private(set) var focus: SnippetEditorFocus
    public private(set) var problem: String?

    public static func make(
        query: String,
        clipboardStore: ClipboardStore,
        store: SnippetStore,
        now: @escaping @MainActor () -> Date = { Date() },
        onClose: @escaping @MainActor (UUID?) -> Void
    ) -> SnippetEditorModel? {
        if query.hasPrefix("clip:") {
            guard clipboardStore.isEnabled,
                  let id = UUID(uuidString: String(query.dropFirst(5))),
                  let text = clipboardStore.history.items.first(where: { $0.id == id })?.snippetText
            else { return nil }
            return SnippetEditorModel(snippetID: nil, clip: (id, text), store: store, now: now, onClose: onClose)
        }
        return SnippetEditorModel(snippetID: UUID(uuidString: query), store: store, now: now, onClose: onClose)
    }

    public convenience init(
        snippetID: UUID?,
        store: SnippetStore,
        now: @escaping @MainActor () -> Date = { Date() },
        onClose: @escaping @MainActor (UUID?) -> Void
    ) {
        self.init(snippetID: snippetID, clip: nil, store: store, now: now, onClose: onClose)
    }

    private init(
        snippetID: UUID?,
        clip: (id: UUID, text: String)?,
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
        clipID = clip?.id
        let draft: SnippetDraft?
        if let clip {
            draft = store.clipDraft?.clipID == clip.id ? store.clipDraft?.draft : nil
        } else {
            draft = store.draft
        }
        if let draft, draft.snippetID == existing?.id {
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
            storedBody = clip?.text ?? ""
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
            clearDraft()
            onClose(nil)
        case SnippetCommand.delete:
            guard let snippetID else { return }
            guard store.remove(id: snippetID) else {
                problem = "Could not delete the snippet. Check the snippet library and try again."
                return
            }
            clearDraft()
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
        let draft = SnippetDraft(
            snippetID: snippetID,
            name: name,
            keyword: storedKeyword,
            folder: storedFolder,
            body: storedBody
        )
        if let clipID {
            store.clipDraft = (clipID, draft)
        } else {
            store.draft = draft
        }
    }

    private func clearDraft() {
        if let clipID {
            if store.clipDraft?.clipID == clipID { store.clipDraft = nil }
        } else {
            store.draft = nil
        }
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
        guard store.save(Snippet(
            id: id,
            name: name,
            keyword: storedKeyword,
            folder: storedFolder,
            body: storedBody,
            modifiedAt: now()
        )) else {
            problem = "Could not save the snippet. Check the snippet library and try again."
            return
        }
        clearDraft()
        onClose(id)
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
