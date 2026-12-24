import Foundation
import MaceyCore
import Observation

/// `.screenCommand` and `.dismissingCommand` ids the snippet screens handle.
public enum SnippetCommand {
    public static let paste = "paste"
    public static let copy = "copy"
    public static let edit = "edit"
    public static let new = "new"
    public static let delete = "delete"
    public static let expansionOn = "expansion-on"
    public static let expansionOff = "expansion-off"
    public static let allowPaste = "allow-paste"
    public static let save = "save"
    public static let discard = "discard"
}

/// State of the pushed Search Snippets screen: query, selection and the paste target.
@MainActor
@Observable
public final class SnippetsScreenModel: ScreenModel {
    static let resultID = "macey.snippets"
    static let tintHex = "#6b4fc4"

    public let title = "Search Snippets"
    public let placeholder = "Search snippets by name or keyword"
    /// The app that was frontmost when the screen opened.
    public let target: FrontApp?

    @ObservationIgnored let store: SnippetStore
    @ObservationIgnored private let inserter: SnippetInserter
    @ObservationIgnored let expander: SnippetExpander
    @ObservationIgnored private let permission: any AccessibilityPermission
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let calendar: Calendar

    private var storedQuery: String
    private var selectedID: UUID?
    private var pasteAsked: Bool

    public init(
        query: String,
        store: SnippetStore,
        inserter: SnippetInserter,
        expander: SnippetExpander,
        frontApps: any FrontAppProviding,
        permission: any AccessibilityPermission,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current
    ) {
        self.store = store
        self.inserter = inserter
        self.expander = expander
        self.permission = permission
        self.defaults = defaults
        self.calendar = calendar
        self.target = frontApps.current
        self.storedQuery = query
        self.pasteAsked = defaults.bool(forKey: ClipboardScreenModel.pasteAskedDefaultsKey)
        selectFirst()
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selectFirst()
        }
    }

    public var sections: [SnippetSection] {
        store.library.sections(query: storedQuery)
    }

    /// The selected snippet, or the first one when the selected snippet is gone.
    public var selectedItem: Snippet? {
        let items = flatItems
        if let selectedID, let item = items.first(where: { $0.id == selectedID }) {
            return item
        }
        return items.first
    }

    public var selectedResult: SearchResult? {
        guard let item = selectedItem else {
            var actions = [newAction, expansionAction]
            if let allow = allowPasteAction {
                actions.append(allow)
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

        let copy = ResultAction(
            id: SnippetCommand.copy,
            title: "Copy to Clipboard",
            effect: .dismissingCommand(SnippetCommand.copy)
        )
        var actions: [ResultAction] = []
        if let target, permission.isGranted || !pasteAsked {
            actions.append(ResultAction(
                id: SnippetCommand.paste,
                title: "Paste to \(target.name)",
                effect: .dismissingCommand(SnippetCommand.paste)
            ))
        }
        actions.append(copy)
        actions.append(editAction(item))
        actions.append(newAction)
        actions.append(command(SnippetCommand.delete, "Delete Snippet"))
        actions.append(expansionAction)
        if let allow = allowPasteAction {
            actions.append(allow)
        }
        return SearchResult(
            id: "snippet:\(item.id.uuidString)",
            title: item.name,
            subtitle: item.folder,
            kind: .command,
            alias: nil,
            icon: .symbol(name: Snippet.symbol, tintHex: item.tintHex),
            actions: actions
        )
    }

    public var shortcuts: [ScreenShortcut] {
        var shortcuts: [ScreenShortcut] = []
        if let item = selectedItem {
            shortcuts.append(ScreenShortcut(key: "e", title: "Edit", action: editAction(item)))
        }
        shortcuts.append(ScreenShortcut(key: "n", title: "New", action: newAction))
        return shortcuts
    }

    public var notice: String? {
        guard expander.isEnabled, !permission.isGranted else { return nil }
        return "Keyword expansion needs Accessibility. Allow Cut and Run in System Settings > Privacy & Security."
    }

    /// Where the selected snippet's keyword expands.
    public var expansionLabel: String {
        if (selectedItem?.keyword ?? "").isEmpty {
            return "No keyword"
        }
        if !expander.isEnabled {
            return "Off"
        }
        if !permission.isGranted {
            return "Needs Accessibility"
        }
        return "All apps"
    }

    public func moveSelection(by delta: Int) {
        let items = flatItems
        guard !items.isEmpty else { return }
        let current = selectedItem.flatMap { item in items.firstIndex { $0.id == item.id } } ?? 0
        let next = min(max(current + delta, 0), items.count - 1)
        selectedID = items[next].id
    }

    public func select(id: UUID) {
        guard flatItems.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    public func perform(command: String) {
        switch command {
        case SnippetCommand.paste:
            guard let item = selectedItem else { return }
            if let target, permission.isGranted {
                inserter.insert(item, into: target, deleting: 0)
                return
            }
            inserter.copy(item)
            guard target != nil else { return }
            defaults.set(true, forKey: ClipboardScreenModel.pasteAskedDefaultsKey)
            pasteAsked = true
            permission.request()
        case SnippetCommand.copy:
            guard let item = selectedItem else { return }
            inserter.copy(item)
        case SnippetCommand.delete:
            delete()
        case SnippetCommand.expansionOn:
            expander.isEnabled = true
            if !permission.isGranted {
                permission.request()
            }
        case SnippetCommand.expansionOff:
            expander.isEnabled = false
        case SnippetCommand.allowPaste:
            permission.request()
        default:
            break
        }
    }

    // MARK: - Private

    private var flatItems: [Snippet] {
        sections.flatMap(\.items)
    }

    private var newAction: ResultAction {
        ResultAction(id: SnippetCommand.new, title: "New Snippet", effect: .pushScreen(.snippetEditor, query: ""))
    }

    private func editAction(_ item: Snippet) -> ResultAction {
        ResultAction(
            id: SnippetCommand.edit,
            title: "Edit Snippet",
            effect: .pushScreen(.snippetEditor, query: item.id.uuidString)
        )
    }

    private var expansionAction: ResultAction {
        expander.isEnabled
            ? command(SnippetCommand.expansionOff, "Turn Off Keyword Expansion")
            : command(SnippetCommand.expansionOn, "Turn On Keyword Expansion")
    }

    private var allowPasteAction: ResultAction? {
        guard !permission.isGranted else { return nil }
        return command(SnippetCommand.allowPaste, "Allow Paste to Apps")
    }

    private func selectFirst() {
        selectedID = flatItems.first?.id
    }

    private func delete() {
        guard let item = selectedItem else { return }
        let items = flatItems
        var replacement: UUID?
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            if items.indices.contains(index + 1) {
                replacement = items[index + 1].id
            } else if index > 0 {
                replacement = items[index - 1].id
            }
        }
        store.remove(id: item.id)
        selectedID = replacement
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
