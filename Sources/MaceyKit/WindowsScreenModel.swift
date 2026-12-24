import Foundation
import MaceyCore
import Observation

/// `.screenCommand` and `.dismissingCommand` ids the Window Management screen handles.
public enum WindowCommand {
    public static let apply = "apply"
    public static let setHotkey = "set-hotkey"
    public static let hotkeysOn = "hotkeys-on"
    public static let hotkeysOff = "hotkeys-off"
    public static let allowAccess = "allow-access"
}

/// State of the pushed Window Management screen: query, selected layout and the target app.
@MainActor
@Observable
public final class WindowsScreenModel: ScreenModel {
    static let tintHex = "#1f7a54"
    private static let screenName = "window management"

    public let title = "Window Management"
    public let placeholder = "Search window layouts"
    /// The app that was frontmost when the screen opened.
    public let target: FrontApp?
    /// The displays and the target window's display when the screen opened.
    public let context: WindowDisplayContext?

    @ObservationIgnored private let manager: WindowManager
    @ObservationIgnored let hotKeys: HotKeySettings
    @ObservationIgnored private let permission: any AccessibilityPermission

    private var storedQuery: String
    public private(set) var selectedLayout: WindowLayout?

    public init(
        query: String,
        manager: WindowManager,
        hotKeys: HotKeySettings,
        frontApps: any FrontAppProviding,
        permission: any AccessibilityPermission
    ) {
        self.manager = manager
        self.hotKeys = hotKeys
        self.permission = permission
        let target = frontApps.current
        self.target = target
        self.context = manager.displayContext(for: target)
        self.storedQuery = query
        selectedLayout = layouts.first
    }

    public var query: String {
        get { storedQuery }
        set {
            storedQuery = newValue
            selectedLayout = layouts.first
        }
    }

    public var layouts: [WindowLayout] {
        let lowered = storedQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowered.isEmpty || Self.screenName.hasPrefix(lowered) {
            return WindowLayout.allCases
        }
        return WindowLayout.allCases.filter { $0.title.lowercased().contains(lowered) }
    }

    public var selectedResult: SearchResult? {
        guard let layout = selectedLayout else { return nil }
        let applyEffect: ActionEffect = permission.isGranted && target != nil
            ? .dismissingCommand(WindowCommand.apply)
            : .screenCommand(WindowCommand.apply)
        var actions = [
            ResultAction(id: WindowCommand.apply, title: "Apply Layout", effect: applyEffect),
            ResultAction(
                id: WindowCommand.setHotkey,
                title: "Set Hotkey\u{2026}",
                effect: .configureHotKey(layout.commandID)
            ),
        ]
        actions.append(
            hotKeys.layoutDefaultsEnabled
                ? command(WindowCommand.hotkeysOff, "Turn Off Default Layout Hotkeys")
                : command(WindowCommand.hotkeysOn, "Turn On Default Layout Hotkeys")
        )
        if !permission.isGranted {
            actions.append(command(WindowCommand.allowAccess, "Allow Window Control"))
        }
        return SearchResult(
            id: "window:\(layout.rawValue)",
            title: layout.title,
            subtitle: layout.summary,
            kind: .command,
            alias: nil,
            icon: .symbol(name: layout.symbol, tintHex: Self.tintHex),
            actions: actions
        )
    }

    public var notice: String? {
        if target == nil {
            return "No window to arrange. Switch to an app, then open Cut and Run."
        }
        if !permission.isGranted {
            return "Window layouts need Accessibility. Allow Cut and Run in System Settings > Privacy & Security."
        }
        return nil
    }

    /// Where the selected layout puts the window.
    public var displayLabel: String {
        guard let selectedLayout else { return "Unknown" }
        return WindowGeometry.displayLabel(for: selectedLayout, context: context)
    }

    public var hotkeyStatus: String {
        guard let selectedLayout else { return "Off" }
        if hotKeys.unavailable.contains(.layout(selectedLayout)) {
            return "Unavailable"
        }
        return hotkeyLabel(for: selectedLayout) == nil ? "Off" : "On"
    }

    /// The label of the layout's hotkey in effect, nil when it has none.
    public func hotkeyLabel(for layout: WindowLayout) -> String? {
        hotKeys.hotKey(for: .layout(layout))?.label
    }

    public func moveSelection(by delta: Int) {
        let layouts = self.layouts
        guard !layouts.isEmpty else { return }
        let current = selectedLayout.flatMap { layouts.firstIndex(of: $0) } ?? 0
        let next = min(max(current + delta, 0), layouts.count - 1)
        selectedLayout = layouts[next]
    }

    public func select(_ layout: WindowLayout) {
        guard layouts.contains(layout) else { return }
        selectedLayout = layout
    }

    public func perform(command: String) {
        switch command {
        case WindowCommand.apply:
            guard let selectedLayout else { return }
            manager.perform(selectedLayout, on: target)
        case WindowCommand.hotkeysOn:
            hotKeys.layoutDefaultsEnabled = true
            if !permission.isGranted {
                permission.request()
            }
        case WindowCommand.hotkeysOff:
            hotKeys.layoutDefaultsEnabled = false
        case WindowCommand.allowAccess:
            permission.request()
        default:
            break
        }
    }

    private func command(_ id: String, _ title: String) -> ResultAction {
        ResultAction(id: id, title: title, effect: .screenCommand(id))
    }
}
