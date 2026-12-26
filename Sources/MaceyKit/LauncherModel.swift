import Foundation
import MaceyCore
import Observation

/// Carries out every effect except `.pushScreen`, which `LauncherModel` handles itself.
@MainActor
public protocol ActionPerforming: AnyObject {
    func perform(_ effect: ActionEffect)
}

/// One screen on the launcher's navigation stack.
@MainActor
public protocol ScreenModel: AnyObject, Observable {
    var title: String { get }
    var placeholder: String { get }
    var query: String { get set }
    var selectedResult: SearchResult? { get }
    func moveSelection(by delta: Int)
    /// The action Cmd Return performs on `selectedResult`, nil when there is none.
    var alternateAction: ResultAction? { get }
    /// Runs a `.screenCommand` id or a `ScreenCommand` sent by `LauncherModel`.
    func perform(command: String)
    /// Called once when the screen leaves the stack.
    func teardown()
    /// Cmd-letter shortcuts for actions on `selectedResult`, shown in the footer.
    var shortcuts: [ScreenShortcut] { get }
}

/// A Cmd-letter key that performs `action` on the top screen's selected result.
public struct ScreenShortcut: Hashable, Sendable {
    /// One lowercase letter, pressed with Command.
    public let key: String
    public let title: String
    public let action: ResultAction

    public init(key: String, title: String, action: ResultAction) {
        self.key = key
        self.title = title
        self.action = action
    }
}

extension ScreenModel {
    public var shortcuts: [ScreenShortcut] { [] }
    public var alternateAction: ResultAction? { nil }
    public func perform(command: String) {}
    public func teardown() {}
}

/// Commands `LauncherModel` sends to the top screen.
public enum ScreenCommand {
    public static let tab = "tab"
    public static let backTab = "backtab"
}

@MainActor
@Observable
public final class LauncherModel {
    public let root: RootScreenModel
    @ObservationIgnored private let performer: any ActionPerforming
    @ObservationIgnored private let usage: UsageStore
    @ObservationIgnored private let makeScreen: @MainActor (ScreenID, String) -> (any ScreenModel)?

    public private(set) var stack: [any ScreenModel]
    public private(set) var actionSelection = 0
    @ObservationIgnored public var onDismiss: (@MainActor () -> Void)?
    /// Called at the start of every `prepareForShow(opening:)`.
    @ObservationIgnored public var onShow: (@MainActor () -> Void)?

    @ObservationIgnored private let canQuit: @MainActor (URL) -> Bool
    private var menuResult: SearchResult?
    @ObservationIgnored private var observingMenuSelection = false
    private var menuActions: [ResultAction] = []
    public var actionQuery = "" {
        didSet { actionSelection = 0 }
    }
    private var preview: (url: URL, result: SearchResult)?
    public var previewURL: URL? {
        guard let preview, preview.result == top.selectedResult else { return nil }
        return preview.url
    }

    public var filteredActions: [ResultAction] {
        guard actionsVisible else { return [] }
        if actionQuery.isEmpty { return menuActions }
        return menuActions.filter { $0.title.localizedCaseInsensitiveContains(actionQuery) }
    }

    public var inputText: String {
        get { actionsVisible ? actionQuery : query }
        set {
            if actionsVisible { actionQuery = newValue }
            else { query = newValue }
        }
    }

    /// The id of each screen above the root, in `stack` order.
    private var pushedIDs: [ScreenID] = []

    public init(
        root: RootScreenModel,
        performer: any ActionPerforming,
        usage: UsageStore,
        canQuit: @escaping @MainActor (URL) -> Bool = { _ in false },
        makeScreen: @escaping @MainActor (ScreenID, String) -> (any ScreenModel)?
    ) {
        self.root = root
        self.performer = performer
        self.usage = usage
        self.canQuit = canQuit
        self.makeScreen = makeScreen
        self.stack = [root]
    }

    public var top: any ScreenModel {
        stack.last ?? root
    }

    /// The top screen's id, nil on the root.
    public var topScreenID: ScreenID? {
        pushedIDs.last
    }

    /// Whether the Cmd K action list is shown. Every change resets `actionSelection`;
    /// it cannot become true while the top screen has no selected result.
    public var actionsVisible: Bool {
        get { menuResult != nil && menuResult == top.selectedResult }
        set {
            actionQuery = ""
            menuResult = newValue ? top.selectedResult : nil
            menuActions = menuResult?.actions ?? []
            guard let result = menuResult else { return }
            preview = nil
            if top === root { root.select(root.selection) }
            observeMenuSelection()
            if result.kind == .app, case .open(let url) = result.actions.first?.effect, canQuit(url) {
                menuActions.append(ResultAction(id: "quit", title: "Quit", effect: .quitApplication(url)))
            }
        }
    }

    /// Selection and actions can change asynchronously, for example when a stream finishes.
    private func observeMenuSelection() {
        guard !observingMenuSelection else { return }
        observingMenuSelection = true
        withObservationTracking {
            _ = top.selectedResult
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observingMenuSelection = false
                guard self.menuResult != nil else { return }
                if self.actionsVisible {
                    self.observeMenuSelection()
                } else {
                    self.actionsVisible = false
                }
            }
        }
    }

    /// The top screen's query. Changing it hides the action list.
    public var query: String {
        get { top.query }
        set {
            guard newValue != top.query else { return }
            actionsVisible = false
            preview = nil
            top.query = newValue
        }
    }

    public func moveSelection(by delta: Int) {
        preview = nil
        if actionsVisible {
            let last = max(filteredActions.count - 1, 0)
            actionSelection = min(max(actionSelection + delta, 0), last)
        } else {
            top.moveSelection(by: delta)
        }
    }

    public func performPrimary() {
        guard previewURL == nil, let result = top.selectedResult else { return }
        let actions = menuResult != nil ? filteredActions : result.actions
        let index = menuResult != nil ? actionSelection : 0
        guard actions.indices.contains(index) else { return }
        perform(actions[index], on: result)
    }

    public func perform(_ action: ResultAction, on result: SearchResult) {
        guard result == top.selectedResult else { return }
        if menuResult != nil {
            guard filteredActions.contains(action) else { return }
        } else {
            guard result.actions.contains(action) || top.alternateAction == action
                || top.shortcuts.contains(where: { $0.action == action }) else { return }
        }
        let rootQuery = top === root && action == result.actions.first && action.id != "fallback" ? root.query : nil
        actionsVisible = false
        preview = nil
        switch action.effect {
        case .enterQuery(let terms):
            query = terms
        case .previewFile(let url):
            preview = (url, result)
        case .quitApplication(let url):
            guard result.kind == .app, result == top.selectedResult, canQuit(url) else { return }
            performer.perform(action.effect)
            onDismiss?()
        case .pushScreen(let screen, let query):
            push(screen, query: query)
            if let rootQuery, top !== root {
                root.recordPrimary(result, query: rootQuery, usage: usage)
            }
        case .screenCommand(let id):
            top.perform(command: id)
        case .dismissingCommand(let id):
            top.perform(command: id)
            onDismiss?()
        case .configureHotKey:
            performer.perform(action.effect)
            onDismiss?()
        default:
            performer.perform(action.effect)
            if let rootQuery {
                root.recordPrimary(result, query: rootQuery, usage: usage)
            }
            onDismiss?()
        }
    }

    /// Cmd-letter: performs the top screen's shortcut for `key` on its selected result.
    @discardableResult
    public func performShortcut(_ key: String) -> Bool {
        guard !actionsVisible, let result = top.selectedResult,
              let shortcut = top.shortcuts.first(where: { $0.key == key })
        else { return false }
        perform(shortcut.action, on: result)
        return true
    }

    /// Hides the action list and removes the top screen unless it is the root.
    public func pop() {
        preview = nil
        actionsVisible = false
        guard stack.count > 1 else { return }
        let removed = stack.removeLast()
        pushedIDs.removeLast()
        removed.teardown()
    }

    public func escape() {
        if previewURL != nil {
            preview = nil
        } else if actionsVisible {
            actionsVisible = false
        } else if stack.count > 1 {
            pop()
        } else if !top.query.isEmpty {
            top.query = ""
        } else {
            onDismiss?()
        }
    }

    public func push(_ screen: ScreenID, query: String) {
        preview = nil
        actionsVisible = false
        if let model = makeScreen(screen, query) {
            stack.append(model)
            pushedIDs.append(screen)
        }
    }

    /// Tab: on the root, asks AI with the root query; elsewhere the top screen handles it.
    public func handleTab() {
        guard menuResult == nil else { return }
        preview = nil
        if stack.count == 1 {
            let question = root.query.trimmingCharacters(in: .whitespacesAndNewlines)
            push(.askAI, query: question)
        } else {
            top.perform(command: ScreenCommand.tab)
        }
    }

    /// Shift Tab: sends `ScreenCommand.backTab` to the top screen. No-op on the root or while the action list is open.
    public func handleBackTab() {
        guard menuResult == nil, stack.count > 1 else { return }
        preview = nil
        top.perform(command: ScreenCommand.backTab)
    }

    /// Cmd Return: performs the top screen's alternate action on its selected result.
    public func performAlternate() {
        guard !actionsVisible, let result = top.selectedResult, let action = top.alternateAction else { return }
        perform(action, on: result)
    }

    public func panelDidHide() {
        preview = nil
        actionsVisible = false
        popToRoot()
    }

    /// Resets to an empty root, then pushes `screen` when given.
    public func prepareForShow(opening screen: ScreenID? = nil) {
        preview = nil
        onShow?()
        popToRoot()
        root.query = ""
        actionsVisible = false
        let root = self.root
        Task { await root.refreshApps() }
        if let screen {
            push(screen, query: "")
        }
    }

    private func popToRoot() {
        let removed = stack.dropFirst()
        stack = [root]
        pushedIDs = []
        for screen in removed.reversed() {
            screen.teardown()
        }
    }
}
