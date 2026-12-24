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

    private var overlayVisible = false
    /// The id of each screen above the root, in `stack` order.
    private var pushedIDs: [ScreenID] = []

    public init(
        root: RootScreenModel,
        performer: any ActionPerforming,
        usage: UsageStore,
        makeScreen: @escaping @MainActor (ScreenID, String) -> (any ScreenModel)?
    ) {
        self.root = root
        self.performer = performer
        self.usage = usage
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
        get { overlayVisible }
        set {
            actionSelection = 0
            overlayVisible = newValue && top.selectedResult != nil
        }
    }

    /// The top screen's query. Changing it hides the action list.
    public var query: String {
        get { top.query }
        set {
            guard newValue != top.query else { return }
            actionsVisible = false
            top.query = newValue
        }
    }

    public func moveSelection(by delta: Int) {
        if actionsVisible, let result = top.selectedResult {
            let last = max(result.actions.count - 1, 0)
            actionSelection = min(max(actionSelection + delta, 0), last)
        } else {
            top.moveSelection(by: delta)
        }
    }

    public func performPrimary() {
        guard let result = top.selectedResult else { return }
        let index = actionsVisible ? actionSelection : 0
        guard result.actions.indices.contains(index) else { return }
        perform(result.actions[index], on: result)
    }

    public func perform(_ action: ResultAction, on result: SearchResult) {
        actionsVisible = false
        switch action.effect {
        case .pushScreen(let screen, let query):
            push(screen, query: query)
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
            if result.id != SearchResult.calculatorID {
                usage.record(id: result.id)
            }
            onDismiss?()
        }
    }

    /// Cmd-letter: performs the top screen's shortcut for `key` on its selected result.
    @discardableResult
    public func performShortcut(_ key: String) -> Bool {
        guard let result = top.selectedResult,
              let shortcut = top.shortcuts.first(where: { $0.key == key })
        else { return false }
        perform(shortcut.action, on: result)
        return true
    }

    /// Hides the action list and removes the top screen unless it is the root.
    public func pop() {
        actionsVisible = false
        guard stack.count > 1 else { return }
        let removed = stack.removeLast()
        pushedIDs.removeLast()
        removed.teardown()
    }

    public func escape() {
        if actionsVisible {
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
        actionsVisible = false
        if let model = makeScreen(screen, query) {
            stack.append(model)
            pushedIDs.append(screen)
        }
    }

    /// Tab: on the root, asks AI with the root query; elsewhere the top screen handles it.
    public func handleTab() {
        if stack.count == 1 {
            let question = root.query.trimmingCharacters(in: .whitespacesAndNewlines)
            push(.askAI, query: question)
        } else {
            actionsVisible = false
            top.perform(command: ScreenCommand.tab)
        }
    }

    /// Cmd Return: performs the top screen's alternate action on its selected result.
    public func performAlternate() {
        guard let result = top.selectedResult, let action = top.alternateAction else { return }
        perform(action, on: result)
    }

    public func panelDidHide() {
        actionsVisible = false
        popToRoot()
    }

    /// Resets to an empty root, then pushes `screen` when given.
    public func prepareForShow(opening screen: ScreenID? = nil) {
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
