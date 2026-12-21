import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct WindowsScreenTests {
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)
    let original = CGRect(x: 100, y: 100, width: 800, height: 600)
    let leftHalf = CGRect(x: 0, y: 25, width: 720, height: 875)

    let fixture: Fixture
    let access = FakeWindowAccess()
    let permission = FakePermission(granted: true)
    let frontApps: FakeFrontApps
    let registrar = FakeRegistrar()
    let manager: WindowManager
    let hotKeys: WindowHotKeys
    let performer = StubPerformer()
    let usage: UsageStore
    let root: RootScreenModel
    let model: LauncherModel
    let dismissCounter = LauncherModelTests.Counter()
    let window: WindowHandle

    init() throws {
        fixture = try Fixture(apps: [])
        frontApps = FakeFrontApps(safari)
        window = access.addWindow(pid: 42, id: "safari-1", frame: original)
        manager = WindowManager(access: access, permission: permission, alert: {})
        let registrar = self.registrar
        hotKeys = WindowHotKeys(
            manager: manager,
            frontApps: frontApps,
            defaults: UserDefaults(suiteName: "MaceyWindowsScreenTests-\(UUID().uuidString)")!
        ) { binding, handler in
            registrar.register(binding, handler)
        }
        usage = UsageStore(fileURL: fixture.usageURL)
        root = RootScreenModel(
            indexer: AppIndexer(roots: [fixture.appsRoot]),
            catalog: CommandCatalog.all,
            files: StubFiles(),
            usage: usage
        )
        let manager = self.manager
        let hotKeys = self.hotKeys
        let frontApps = self.frontApps
        let permission = self.permission
        model = LauncherModel(root: root, performer: performer, usage: usage) { screen, query in
            guard screen == .windowManagement else { return nil }
            return WindowsScreenModel(
                query: query,
                manager: manager,
                hotKeys: hotKeys,
                frontApps: frontApps,
                permission: permission
            )
        }
        let dismissCounter = self.dismissCounter
        model.onDismiss = { dismissCounter.count += 1 }
    }

    private var dismissals: Int { dismissCounter.count }

    private func open(_ query: String = "") throws -> WindowsScreenModel {
        model.push(.windowManagement, query: query)
        return try #require(model.top as? WindowsScreenModel)
    }

    private func actionIDs(_ screen: WindowsScreenModel) -> [String] {
        screen.selectedResult?.actions.map(\.id) ?? []
    }

    // MARK: Filtering

    @Test func queriesFilterLayouts() throws {
        let screen = try open()
        #expect(screen.layouts == WindowLayout.allCases)
        #expect(screen.selectedLayout == .leftHalf)

        model.query = "third"
        #expect(screen.layouts == [.firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds])
        #expect(screen.selectedLayout == .firstThird)

        model.query = "window"
        #expect(screen.layouts == WindowLayout.allCases)

        model.query = "ma"
        #expect(screen.layouts == [.maximize])

        model.query = "ent"
        #expect(screen.layouts == [.center, .centerThird])

        model.query = "zzqx"
        #expect(screen.layouts.isEmpty)
        #expect(screen.selectedLayout == nil)
        #expect(screen.selectedResult == nil)
    }

    @Test func selectionClamps() throws {
        let screen = try open("third")
        screen.moveSelection(by: -3)
        #expect(screen.selectedLayout == .firstThird)
        screen.moveSelection(by: 2)
        #expect(screen.selectedLayout == .lastThird)
        screen.moveSelection(by: 10)
        #expect(screen.selectedLayout == .lastTwoThirds)
        screen.select(.maximize)
        #expect(screen.selectedLayout == .lastTwoThirds)
        screen.select(.centerThird)
        #expect(screen.selectedLayout == .centerThird)
    }

    @Test func selectedResultDescribesLayout() throws {
        let screen = try open()
        let result = try #require(screen.selectedResult)
        #expect(result.id == "window:left-half")
        #expect(result.title == "Left Half")
        #expect(result.subtitle == "Fills the left half of the display")
        #expect(result.kind == .command)
        #expect(result.alias == nil)
        #expect(result.icon == .symbol(name: "rectangle.lefthalf.filled", tintHex: "#1f7a54"))
        #expect(screen.displayLabel == "Built-in Display")
    }

    // MARK: Apply

    @Test func grantedApplyDismisses() throws {
        _ = try open()
        model.performPrimary()
        #expect(access.frames[window] == leftHalf)
        #expect(dismissals == 1)
        #expect(performer.effects.isEmpty)
        #expect(usage.history.records.isEmpty)
    }

    @Test func untrustedApplyKeepsScreen() throws {
        permission.isGranted = false
        let screen = try open()
        model.performPrimary()
        #expect(model.top === screen)
        #expect(permission.requests == 1)
        #expect(screen.notice == "Window layouts need Accessibility. Allow Macey in System Settings > Privacy & Security.")
        #expect(access.setCalls.isEmpty)
        #expect(dismissals == 0)
    }

    @Test func noTargetNotice() throws {
        frontApps.current = nil
        let screen = try open()
        #expect(screen.notice == "No window to arrange. Switch to an app, then open Macey.")
        #expect(screen.selectedResult?.actions.first?.effect == .screenCommand(WindowCommand.apply))
        #expect(screen.displayLabel == "Unknown")
    }

    @Test func actionsFollowPermission() throws {
        let granted = try open()
        #expect(actionIDs(granted) == ["apply", "hotkeys-on"])
        #expect(granted.selectedResult?.actions.first?.effect == .dismissingCommand(WindowCommand.apply))
        #expect(granted.notice == nil)
        model.pop()

        permission.isGranted = false
        let untrusted = try open()
        #expect(actionIDs(untrusted) == ["apply", "hotkeys-on", "allow-access"])
        #expect(untrusted.selectedResult?.actions.first?.effect == .screenCommand(WindowCommand.apply))
        #expect(untrusted.selectedResult?.actions.last?.title == "Allow Window Control")
        untrusted.perform(command: WindowCommand.allowAccess)
        #expect(permission.requests == 1)
    }

    // MARK: Hotkeys

    @Test func hotkeysOnEnablesAndRequests() throws {
        permission.isGranted = false
        let screen = try open()
        screen.perform(command: WindowCommand.hotkeysOn)
        #expect(hotKeys.isEnabled)
        #expect(hotKeys.isRegistered)
        #expect(permission.requests == 1)
        #expect(actionIDs(screen) == ["apply", "hotkeys-off", "allow-access"])
        #expect(screen.selectedResult?.actions[1].title == "Turn Off Layout Hotkeys")

        screen.perform(command: WindowCommand.hotkeysOff)
        #expect(!hotKeys.isEnabled)
        #expect(!hotKeys.isRegistered)
    }

    @Test func hotkeyStatusStates() throws {
        registrar.refused = [WindowHotKeys.binding(for: .center)]
        let screen = try open()
        #expect(screen.hotkeyStatus == "Off")
        screen.perform(command: WindowCommand.hotkeysOn)
        #expect(screen.hotkeyStatus == "On")
        #expect(permission.requests == 0)
        screen.select(.center)
        #expect(screen.hotkeyStatus == "Unavailable")
    }

    // MARK: Root

    @Test func rootAliasRunsLayout() async throws {
        await root.refreshApps()
        model.query = "wl"
        await root.fileLookup?.value
        #expect(model.top.selectedResult?.id == "macey.window.left-half")
        model.performPrimary()
        #expect(performer.effects == [.windowLayout(.leftHalf)])
        #expect(dismissals == 1)
    }
}
