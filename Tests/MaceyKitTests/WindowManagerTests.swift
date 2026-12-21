import AppKit
import Carbon.HIToolbox
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

/// Windows by pid, their frames, and the displays; records every `setFrame`.
@MainActor
final class FakeWindowAccess: WindowAccessing {
    var windows: [Int32: WindowHandle] = [:]
    var frames: [WindowHandle: CGRect] = [:]
    var screens: [WindowDisplay] = FakeWindowAccess.standardDisplays
    var setFrameResult = true
    private(set) var setCalls: [(frame: CGRect, window: WindowHandle)] = []

    static let standardDisplays = [
        WindowDisplay(
            name: "Built-in Display",
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 25, width: 1440, height: 875)
        ),
        WindowDisplay(
            name: "Studio Display",
            frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        ),
    ]

    /// Adds a window for `pid` and makes it that app's focused window.
    @discardableResult
    func addWindow(pid: Int32, id: String, frame: CGRect) -> WindowHandle {
        let handle = WindowHandle(pid: pid, token: AnyHashable(id))
        windows[pid] = handle
        frames[handle] = frame
        return handle
    }

    func focusedWindow(pid: Int32) -> WindowHandle? {
        windows[pid]
    }

    func frame(of window: WindowHandle) -> CGRect? {
        frames[window]
    }

    func setFrame(_ frame: CGRect, of window: WindowHandle) -> Bool {
        setCalls.append((frame, window))
        if setFrameResult {
            frames[window] = frame
        }
        return setFrameResult
    }

    func displays() -> [WindowDisplay] {
        screens
    }
}

/// Records bindings, keeps their handlers and can refuse some of them.
@MainActor
final class FakeRegistrar {
    final class Token {}

    private(set) var bindings: [WindowHotKeyBinding] = []
    private(set) var handlers: [WindowHotKeyBinding: @MainActor () -> Void] = [:]
    var refused: Set<WindowHotKeyBinding> = []
    private var tokens: [Weak] = []

    private struct Weak {
        weak var token: Token?
    }

    var liveCount: Int {
        tokens.filter { $0.token != nil }.count
    }

    func register(_ binding: WindowHotKeyBinding, _ handler: @escaping @MainActor () -> Void) -> AnyObject? {
        bindings.append(binding)
        guard !refused.contains(binding) else { return nil }
        handlers[binding] = handler
        let token = Token()
        tokens.append(Weak(token: token))
        return token
    }
}

@MainActor
struct WindowManagerTests {
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)
    let original = CGRect(x: 100, y: 100, width: 800, height: 600)
    let leftHalf = CGRect(x: 0, y: 25, width: 720, height: 875)

    let access = FakeWindowAccess()
    let permission = FakePermission(granted: true)
    let alerts = LauncherModelTests.Counter()
    let manager: WindowManager
    let window: WindowHandle

    init() {
        let alerts = self.alerts
        manager = WindowManager(access: access, permission: permission) { alerts.count += 1 }
        window = access.addWindow(pid: 42, id: "safari-1", frame: original)
    }

    // MARK: Outcomes

    @Test func appliesLeftHalf() {
        #expect(manager.perform(.leftHalf, on: safari) == .applied)
        #expect(access.frames[window] == leftHalf)
        #expect(alerts.count == 0)
        #expect(permission.requests == 0)
    }

    @Test func noAppAlerts() {
        #expect(manager.perform(.leftHalf, on: nil) == .noApp)
        #expect(alerts.count == 1)
        #expect(permission.requests == 0)
        #expect(access.setCalls.isEmpty)
    }

    @Test func untrustedRequestsWithoutAlert() {
        permission.isGranted = false
        #expect(manager.perform(.leftHalf, on: safari) == .needsPermission)
        #expect(permission.requests == 1)
        #expect(alerts.count == 0)
        #expect(access.setCalls.isEmpty)
    }

    @Test func noWindowAlerts() {
        let other = FrontApp(name: "Finder", bundleID: "com.apple.finder", pid: 7)
        #expect(manager.perform(.leftHalf, on: other) == .noWindow)
        #expect(alerts.count == 1)

        access.frames[window] = nil
        #expect(manager.perform(.leftHalf, on: safari) == .noWindow)
        #expect(alerts.count == 2)
        #expect(permission.requests == 0)
    }

    @Test func nothingToRestoreAlerts() {
        #expect(manager.perform(.restore, on: safari) == .nothingToRestore)
        #expect(alerts.count == 1)
        #expect(access.setCalls.isEmpty)
    }

    @Test func noTargetDisplayAlerts() {
        access.screens = [FakeWindowAccess.standardDisplays[0]]
        #expect(manager.perform(.nextDisplay, on: safari) == .noTargetDisplay)
        #expect(alerts.count == 1)

        access.screens = []
        #expect(manager.perform(.maximize, on: safari) == .noTargetDisplay)
        #expect(alerts.count == 2)
        #expect(access.setCalls.isEmpty)
    }

    @Test func failedSetAlertsAndSavesNothing() {
        access.setFrameResult = false
        #expect(manager.perform(.leftHalf, on: safari) == .failed)
        #expect(alerts.count == 1)
        access.setFrameResult = true
        #expect(manager.perform(.restore, on: safari) == .nothingToRestore)
        #expect(alerts.count == 2)
    }

    @Test func failedRestoreKeepsEntry() {
        manager.perform(.leftHalf, on: safari)
        access.setFrameResult = false
        #expect(manager.perform(.restore, on: safari) == .failed)
        #expect(alerts.count == 1)
        access.setFrameResult = true
        #expect(manager.perform(.restore, on: safari) == .applied)
        #expect(access.frames[window] == original)
    }

    // MARK: Restore

    @Test func restoreReturnsOriginalOnce() {
        manager.perform(.leftHalf, on: safari)
        #expect(manager.perform(.restore, on: safari) == .applied)
        #expect(access.frames[window] == original)
        #expect(manager.perform(.restore, on: safari) == .nothingToRestore)
        #expect(alerts.count == 1)
    }

    @Test func repeatedLayoutKeepsSavedFrame() {
        manager.perform(.leftHalf, on: safari)
        #expect(manager.perform(.leftHalf, on: safari) == .applied)
        #expect(access.frames[window] == leftHalf)
        #expect(manager.perform(.restore, on: safari) == .applied)
        #expect(access.frames[window] == original)
    }

    @Test func secondLayoutRestoresToFirst() {
        manager.perform(.leftHalf, on: safari)
        manager.perform(.maximize, on: safari)
        manager.perform(.restore, on: safari)
        #expect(access.frames[window] == leftHalf)
    }

    @Test func restoreLimitEvictsOldest() {
        var handles: [WindowHandle] = []
        for index in 0...WindowManager.restoreLimit {
            let pid = Int32(1000 + index)
            handles.append(access.addWindow(pid: pid, id: "w\(index)", frame: original))
            manager.perform(.leftHalf, on: FrontApp(name: "App \(index)", bundleID: nil, pid: pid))
        }
        #expect(handles.count == 51)
        #expect(manager.perform(.restore, on: FrontApp(name: "App 0", bundleID: nil, pid: 1000)) == .nothingToRestore)
        #expect(manager.perform(.restore, on: FrontApp(name: "App 1", bundleID: nil, pid: 1001)) == .applied)
        #expect(manager.perform(.restore, on: FrontApp(name: "App 50", bundleID: nil, pid: 1050)) == .applied)
    }

    // MARK: Display context

    @Test func displayContextNeedsPermission() {
        #expect(manager.displayContext(for: safari) == WindowDisplayContext(
            displays: FakeWindowAccess.standardDisplays,
            currentIndex: 0
        ))
        #expect(manager.displayContext(for: nil) == nil)
        permission.isGranted = false
        #expect(manager.displayContext(for: safari) == nil)
        #expect(permission.requests == 0)
    }

    // MARK: Hotkeys

    private func makeHotKeys(_ registrar: FakeRegistrar, frontApps: FakeFrontApps, defaults: UserDefaults) -> WindowHotKeys {
        WindowHotKeys(manager: manager, frontApps: frontApps, defaults: defaults) { binding, handler in
            registrar.register(binding, handler)
        }
    }

    private func uniqueDefaults() -> UserDefaults {
        UserDefaults(suiteName: "MaceyWindowTests-\(UUID().uuidString)")!
    }

    @Test func hotkeysOffByDefault() {
        let registrar = FakeRegistrar()
        let hotKeys = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: uniqueDefaults())
        #expect(!hotKeys.isEnabled)
        hotKeys.refresh()
        #expect(registrar.bindings.isEmpty)
        #expect(!hotKeys.isRegistered)
    }

    @Test func enablingRegistersEveryLayout() {
        let registrar = FakeRegistrar()
        let hotKeys = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: uniqueDefaults())
        hotKeys.isEnabled = true
        #expect(registrar.bindings.count == 17)
        #expect(Set(registrar.bindings).count == 17)
        #expect(registrar.bindings.contains(WindowHotKeyBinding(keyCode: 123, modifiers: UInt32(controlKey | optionKey))))
        #expect(WindowHotKeys.binding(for: .leftHalf) == WindowHotKeyBinding(keyCode: 123, modifiers: UInt32(controlKey | optionKey)))
        #expect(WindowHotKeys.binding(for: .nextDisplay) == WindowHotKeyBinding(
            keyCode: 124,
            modifiers: UInt32(controlKey | optionKey | cmdKey)
        ))
        #expect(hotKeys.isRegistered)
        #expect(hotKeys.unavailable.isEmpty)
        #expect(permission.requests == 0)

        hotKeys.refresh()
        #expect(registrar.bindings.count == 17)
    }

    @Test func firedHotkeyMovesFrontWindow() throws {
        let registrar = FakeRegistrar()
        let hotKeys = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: uniqueDefaults())
        hotKeys.isEnabled = true
        let handler = try #require(registrar.handlers[WindowHotKeys.binding(for: .leftHalf)])
        handler()
        #expect(access.frames[window] == leftHalf)
    }

    @Test func refusedBindingsAreUnavailable() {
        let registrar = FakeRegistrar()
        registrar.refused = [WindowHotKeys.binding(for: .center), WindowHotKeys.binding(for: .restore)]
        let hotKeys = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: uniqueDefaults())
        hotKeys.isEnabled = true
        #expect(hotKeys.unavailable == [.center, .restore])
        #expect(registrar.liveCount == 15)
    }

    @Test func disablingReleases() {
        let registrar = FakeRegistrar()
        registrar.refused = [WindowHotKeys.binding(for: .center)]
        let hotKeys = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: uniqueDefaults())
        hotKeys.isEnabled = true
        #expect(registrar.liveCount == 16)
        hotKeys.isEnabled = false
        #expect(!hotKeys.isRegistered)
        #expect(registrar.liveCount == 0)
        #expect(hotKeys.unavailable.isEmpty)
    }

    @Test func enabledFlagReloads() {
        let defaults = uniqueDefaults()
        let first = makeHotKeys(FakeRegistrar(), frontApps: FakeFrontApps(safari), defaults: defaults)
        first.isEnabled = true
        #expect(defaults.bool(forKey: WindowHotKeys.enabledDefaultsKey))

        let registrar = FakeRegistrar()
        let second = makeHotKeys(registrar, frontApps: FakeFrontApps(safari), defaults: defaults)
        #expect(second.isEnabled)
        #expect(!second.isRegistered)
        second.refresh()
        #expect(registrar.bindings.count == 17)
    }

    // MARK: Performer and symbols

    @Test func performerForwardsWindowLayout() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var applied: [WindowLayout] = []
        let performer = SystemActionPerformer(pasteboard: pasteboard) { applied.append($0) }
        performer.perform(.windowLayout(.maximize))
        #expect(applied == [.maximize])
    }

    @Test func everySymbolResolves() {
        for layout in WindowLayout.allCases {
            #expect(NSImage(systemSymbolName: layout.symbol, accessibilityDescription: nil) != nil, "\(layout.symbol)")
        }
    }
}
