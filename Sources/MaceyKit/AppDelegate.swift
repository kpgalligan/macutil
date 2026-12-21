import AppKit
import Carbon.HIToolbox
import MaceyCore

/// Wires services, the launcher panel, the Option-Space hotkey, the main menu and the status item.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: LauncherModel?
    private var panelController: PanelController?
    private var hotKey: GlobalHotKey?
    private var statusItem: NSStatusItem?
    private var pasteboardWatcher: PasteboardWatcher?
    private var snippetExpander: SnippetExpander?
    private var windowHotKeys: WindowHotKeys?

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let usage = UsageStore()
        let files = SpotlightFileSearch()
        let keys = KeychainAPIKeyStore()
        let ai = SlaudeAIService()
        let clipboard = SystemClipboard()
        let clipboardStore = ClipboardStore()
        let frontApps = FrontAppTracker()
        let permission = SystemAccessibilityPermission()
        let windowManager = WindowManager(access: SystemWindowAccess(), permission: permission)
        let hotKeys = WindowHotKeys(manager: windowManager, frontApps: frontApps)
        hotKeys.refresh()
        windowHotKeys = hotKeys
        let performer = SystemActionPerformer(applyLayout: { layout in
            windowManager.perform(layout, on: frontApps.current)
        })
        let paster = SystemPaster()
        let watcher = PasteboardWatcher(clipboard: clipboard, store: clipboardStore, frontApps: frontApps)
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
        let root = RootScreenModel(
            indexer: AppIndexer(),
            catalog: CommandCatalog.all,
            files: files,
            usage: usage
        )
        weak var weakModel: LauncherModel?
        let model = LauncherModel(
            root: root,
            performer: performer,
            usage: usage
        ) { screen, query in
            switch screen {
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
                return SnippetEditorModel(snippetID: UUID(uuidString: query), store: snippetStore) { savedID in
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
            default:
                return nil
            }
        }
        weakModel = model
        model.onShow = { [weak expander] in
            expander?.handle(.boundary)
        }
        let panelController = PanelController(model: model)
        self.model = model
        self.panelController = panelController

        installMainMenu()
        installStatusItem()

        hotKey = GlobalHotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak panelController] in
            panelController?.toggle()
        }
        if hotKey == nil {
            NSLog("Macey: could not register Option-Space")
        }

        Task { await root.refreshApps() }
    }

    @objc private func showMacey(_ sender: Any?) {
        panelController?.show()
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Macey")
        appMenu.addItem(
            withTitle: "Quit Macey",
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

        NSApp.mainMenu = mainMenu
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Macey")

        let menu = NSMenu()
        let show = NSMenuItem(title: "Show Macey", action: #selector(showMacey(_:)), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit Macey",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        item.menu = menu
        statusItem = item
    }
}
