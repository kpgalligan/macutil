import AppKit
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
    /// Changes the frame a window ends up with, like an app with a minimum size.
    var adjust: (CGRect) -> CGRect = { $0 }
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
            frames[window] = adjust(frame)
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

    // MARK: Tiling

    private func tilingManager(gap: Int = 0, cyclesSizes: Bool = true) -> WindowManager {
        let alerts = self.alerts
        return WindowManager(
            access: access,
            permission: permission,
            alert: { alerts.count += 1 },
            tiling: { WindowTiling(gap: gap, cyclesSizes: cyclesSizes) }
        )
    }

    private let twoThirds = CGRect(x: 0, y: 25, width: 960, height: 875)
    private let oneThird = CGRect(x: 0, y: 25, width: 480, height: 875)

    @Test func repeatedHalfCyclesSizes() {
        let manager = tilingManager()
        for expected in [leftHalf, twoThirds, oneThird, leftHalf, twoThirds] {
            #expect(manager.perform(.leftHalf, on: safari) == .applied)
            #expect(access.frames[window] == expected)
        }
        #expect(alerts.count == 0)
    }

    @Test func cyclingOffRepeatsTheSameSize() {
        let manager = tilingManager(cyclesSizes: false)
        manager.perform(.leftHalf, on: safari)
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == leftHalf)
    }

    @Test func movedWindowOrOtherLayoutStartsTheCycleOver() {
        let manager = tilingManager()
        manager.perform(.leftHalf, on: safari)
        manager.perform(.leftHalf, on: safari)
        access.frames[window] = original
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == leftHalf)

        manager.perform(.rightHalf, on: safari)
        #expect(access.frames[window] == CGRect(x: 720, y: 25, width: 720, height: 875))
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == leftHalf)
    }

    @Test func cycleContinuesWhenTheAppAdjustsTheFrame() {
        let manager = tilingManager()
        access.adjust = { CGRect(x: $0.minX, y: $0.minY, width: max($0.width, 800), height: $0.height) }
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window]?.width == 800)
        manager.perform(.leftHalf, on: safari)
        #expect(access.setCalls.last?.frame == twoThirds)
        manager.perform(.leftHalf, on: safari)
        #expect(access.setCalls.last?.frame == oneThird)
        manager.perform(.restore, on: safari)
        #expect(access.setCalls.last?.frame == original)
    }

    @Test func windowsCycleSeparately() {
        let manager = tilingManager()
        let notes = FrontApp(name: "Notes", bundleID: nil, pid: 7)
        let other = access.addWindow(pid: 7, id: "notes-1", frame: original)
        manager.perform(.leftHalf, on: safari)
        manager.perform(.leftHalf, on: notes)
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == twoThirds)
        #expect(access.frames[other] == leftHalf)
    }

    @Test func restoreAfterACycleReturnsTheOriginal() {
        let manager = tilingManager()
        for _ in 0..<3 { manager.perform(.leftHalf, on: safari) }
        #expect(manager.perform(.restore, on: safari) == .applied)
        #expect(access.frames[window] == original)

        // Restore ends the cycle, even when the window is back on its last target.
        access.frames[window] = oneThird
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == leftHalf)
    }

    @Test func gapReachesTheGeometry() {
        let manager = tilingManager(gap: 10, cyclesSizes: false)
        manager.perform(.leftHalf, on: safari)
        #expect(access.frames[window] == CGRect(x: 10, y: 35, width: 705, height: 855))
    }

    @Test func windowSettingsPersistAndClamp() throws {
        let suite = "MaceyWindowSettingsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = WindowSettings(defaults: defaults)
        #expect(settings.tiling == WindowTiling())

        settings.gap = 12
        settings.cyclesSizes = true
        #expect(settings.tiling == WindowTiling(gap: 12, cyclesSizes: true))
        #expect(WindowSettings(defaults: defaults).tiling == WindowTiling(gap: 12, cyclesSizes: true))

        settings.gap = 1000
        #expect(settings.gap == WindowTiling.maxGap)
        #expect(defaults.integer(forKey: WindowSettings.gapKey) == WindowTiling.maxGap)
        settings.gap = -4
        #expect(settings.gap == 0)

        defaults.set(900, forKey: WindowSettings.gapKey)
        #expect(WindowSettings(defaults: defaults).gap == WindowTiling.maxGap)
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
