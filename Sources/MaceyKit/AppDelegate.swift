import AppKit
import MaceyCore

/// Wires services, the launcher panel, the action hotkeys, the Settings window, the main menu and the status item.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: LauncherModel?
    private var panelController: PanelController?
    private var hotKeySettings: HotKeySettings?
    private var settingsModel: SettingsModel?
    private var settingsWindow: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var pasteboardWatcher: PasteboardWatcher?
    private var snippetExpander: SnippetExpander?

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        AppSupport.migrateFromMacey()
        let usage = UsageStore()
        let preferences = LauncherPreferencesStore()
        let files = SpotlightFileSearch()
        let directories = SystemDirectoryListing()
        let keys = KeychainAPIKeyStore()
        let ai = SlaudeAIService()
        let clipboard = SystemClipboard()
        let clipboardStore = ClipboardStore()
        let frontApps = FrontAppTracker()
        let permission = SystemAccessibilityPermission()
        let windowSettings = WindowSettings()
        let windowAccess = SystemWindowAccess()
        let windowManager = WindowManager(
            access: windowAccess,
            permission: permission,
            tiling: { windowSettings.tiling }
        )
        let savedLayoutStore = SavedLayoutStore()
        let windowArranger = WindowArranger(listing: windowAccess, access: windowAccess)
        let hotKeys = HotKeySettings(character: KeyboardLayout.character(for:))
        hotKeySettings = hotKeys
        let systemCommands = SystemCommandRunner(
            permission: permission,
            commandCharacter: KeyboardLayout.commandCharacter(for:),
            isBound: { [weak hotKeys] key in hotKeys?.action(holding: key) != nil },
            canPost: { CGPreflightPostEventAccess() },
            post: { $0.post(tap: .cghidEventTap) },
            runProcess: SystemCommandRunner.runProcess,
            report: Self.reportSystemFailure
        )
        let performer = SystemActionPerformer(
            applyLayout: { layout in
                windowManager.perform(layout, on: frontApps.current)
            },
            openSettings: { [weak self] in
                self?.settingsWindow?.show()
            },
            configureHotKey: { [weak self] id in
                guard let action = self?.hotKeySettings?.action(id: id) else { return }
                self?.settingsWindow?.show(configuring: action)
            },
            quitApplication: { url in
                Self.runningApplication(at: url)?.terminate()
            },
            runSystemCommand: { command in
                Task { @MainActor in await systemCommands.perform(command) }
            }
        )
        let paster = SystemPaster()
        let watcher = PasteboardWatcher(clipboard: clipboard, store: clipboardStore, frontApps: frontApps)
        frontApps.onWillChange = { [weak watcher] previous, next in
            watcher?.sourceWillChange(from: previous, to: next)
        }
        clipboardStore.onCapturePolicyChange = { [weak watcher] in
            watcher?.discardPendingChange()
        }
        watcher.start()
        pasteboardWatcher = watcher
        let snippetStore = SnippetStore()
        let inserter = SnippetInserter(clipboard: clipboard, typer: paster)
        let expander = SnippetExpander(
            store: snippetStore,
            inserter: inserter,
            monitor: SystemKeystrokeMonitor(),
            permission: permission
        )
        expander.refresh()
        snippetExpander = expander
        let scripts = ScriptStore()
        let scriptRunner = ScriptRunner()
        let settingsModel = SettingsModel(
            hotKeys: hotKeys,
            clipboardStore: clipboardStore,
            snippetStore: snippetStore,
            expander: expander,
            permission: permission,
            keys: keys,
            systemShortcuts: SystemShortcutReader(),
            preferences: preferences,
            scripts: scripts,
            loginItem: SystemLoginItem(),
            usage: usage,
            windowSettings: windowSettings,
            openKeyboardSettings: {
                NSWorkspace.shared.open(SettingsModel.keyboardSettingsURL)
            }
        )
        self.settingsModel = settingsModel
        settingsWindow = SettingsWindowController(model: settingsModel)
        let root = RootScreenModel(
            indexer: AppIndexer(),
            catalog: CommandCatalog.all,
            files: files,
            usage: usage,
            preferences: preferences
        )
        usage.onReset = { [weak root] in root?.rankingDidReset() }
        scripts.onChange = { [weak root] in root?.updateScriptResults($0) }
        preferences.onChange = { [weak root] in root?.preferencesDidChange() }
        root.onAppsChanged = { [weak hotKeys] in hotKeys?.updateApps($0) }
        weak var weakModel: LauncherModel?
        let model = LauncherModel(
            root: root,
            performer: performer,
            usage: usage,
            canQuit: { Self.runningApplication(at: $0) != nil }
        ) { screen, query in
            switch screen {
            case .scriptCommands:
                return ScriptListScreenModel(store: scripts)
            case .scriptInput:
                return ScriptInputScreenModel(scriptID: query, store: scripts, runner: scriptRunner)
            case .fileSearch:
                return FileSearchScreenModel(query: query, files: files)
            case .askAI:
                return AskAIScreenModel(query: query, service: ai, keys: keys, performer: performer)
            case .clipboardHistory:
                return ClipboardScreenModel(
                    query: query,
                    store: clipboardStore,
                    clipboard: clipboard,
                    frontApps: frontApps,
                    permission: permission,
                    paster: paster
                )
            case .snippets:
                return SnippetsScreenModel(
                    query: query,
                    store: snippetStore,
                    inserter: inserter,
                    expander: expander,
                    frontApps: frontApps,
                    permission: permission
                )
            case .snippetEditor:
                return SnippetEditorModel.make(
                    query: query, clipboardStore: clipboardStore, store: snippetStore
                ) { savedID in
                    guard let model = weakModel else { return }
                    model.pop()
                    if let savedID, let list = model.top as? SnippetsScreenModel {
                        list.select(id: savedID)
                    }
                }
            case .windowManagement:
                return WindowsScreenModel(
                    query: query,
                    manager: windowManager,
                    hotKeys: hotKeys,
                    frontApps: frontApps,
                    permission: permission
                )
            case .windowSwitcher:
                return WindowSwitcherScreenModel(
                    query: query,
                    windows: windowAccess,
                    frontApps: frontApps,
                    permission: permission
                )
            case .savedLayouts:
                return SavedLayoutsScreenModel(
                    query: query,
                    store: savedLayoutStore,
                    arranger: windowArranger,
                    permission: permission
                )
            case .directoryBrowser:
                return DirectoryBrowserScreenModel(path: query, listing: directories)
            default:
                return nil
            }
        }
        weakModel = model
        model.onShow = { [weak expander] in
            expander?.handle(.boundary)
            scripts.refresh()
        }
        let panelController = PanelController(model: model)
        self.model = model
        self.panelController = panelController

        installMainMenu()
        installStatusItem()

        hotKeys.onFire = { [weak self, weak panelController] action in
            if let url = action.appURL {
                guard self?.hotKeySettings?.action(id: action.id) != nil else { return }
                performer.perform(.open(url))
                return
            }
            switch action.target {
            case nil:
                panelController?.toggle()
            case .screen(let screen):
                panelController?.toggle(screen: screen)
            case .windowLayout(let layout):
                windowManager.perform(layout, on: frontApps.current)
            case .system(let command):
                performer.perform(.system(command))
            case .settings:
                self?.settingsWindow?.show()
            case .webSearch:
                break
            }
        }
        hotKeys.refresh()
        for action in HotKeyAction.allCases where hotKeys.unavailable.contains(action) {
            NSLog("Cut and Run: could not register the \(action.title) hotkey")
        }

        Task { await root.refreshApps() }
    }

    private static func reportSystemFailure(_ command: SystemCommand, _ failure: SystemCommandRunner.Failure) -> Bool {
        let alert = NSAlert()
        let title = CommandCatalog.systemCommands.first { $0.target == .system(command) }?.title
        alert.messageText = "Couldn’t run \(title ?? "system command")"
        switch failure {
        case .permission:
            alert.informativeText = "Enable Cut and Run in System Settings under Privacy & Security → Accessibility, then try Lock Screen again."
            alert.addButton(withTitle: "Request Access")
            alert.addButton(withTitle: "Cancel")
        case .shortcutUnavailable:
            alert.informativeText = "Control-Command-Q is unavailable. Check your keyboard layout and Cut and Run hotkeys."
        case .postingUnavailable:
            alert.informativeText = "Cut and Run couldn’t send the Control-Command-Q shortcut."
        case .sleepFailed:
            alert.informativeText = "macOS couldn’t complete the sleep request."
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        return failure == .permission && response == .alertFirstButtonReturn
    }

    private static func runningApplication(at url: URL) -> NSRunningApplication? {
        let path = url.resolvingSymlinksInPath().path
        return NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated
                && $0.activationPolicy == .regular && $0.bundleURL?.resolvingSymlinksInPath().path == path
        }
    }

    @objc private func showLauncher(_ sender: Any?) {
        panelController?.show()
    }

    @objc private func showSettings(_ sender: Any?) {
        settingsWindow?.show()
    }

    private func settingsMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Settings\u{2026}", action: #selector(showSettings(_:)), keyEquivalent: ",")
        item.target = self
        return item
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Cut and Run")
        appMenu.addItem(settingsMenuItem())
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Quit Cut and Run",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for item in editMenu.items {
            item.target = nil
        }
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        let close = windowMenu.addItem(
            withTitle: "Close Window",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        close.target = nil
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        image?.accessibilityDescription = "Cut and Run"
        item.button?.image = image

        let menu = NSMenu()
        let show = NSMenuItem(title: "Show Cut and Run", action: #selector(showLauncher(_:)), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        menu.addItem(settingsMenuItem())
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Cut and Run",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        item.menu = menu
        statusItem = item
    }
}
