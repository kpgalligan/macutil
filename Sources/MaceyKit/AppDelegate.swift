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

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let usage = UsageStore()
        let files = SpotlightFileSearch()
        let performer = SystemActionPerformer()
        let keys = KeychainAPIKeyStore()
        let ai = SlaudeAIService()
        let root = RootScreenModel(
            indexer: AppIndexer(),
            catalog: CommandCatalog.all,
            files: files,
            usage: usage
        )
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
            default:
                return nil
            }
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
