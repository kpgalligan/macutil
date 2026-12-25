import AppKit
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
struct SystemCommandTests {
    @MainActor
    private final class Probe {
        let permission = FakePermission(granted: true)
        var qCode: UInt32? = 12
        var bound: HotKey?
        var postAllowed = true
        var wantsAccess = false
        var processResult = true
        var throwsOnLaunch = false
        var events: [CGEvent] = []
        var processes: [(URL, [String])] = []
        var reports: [(SystemCommand, SystemCommandRunner.Failure)] = []

        func runner() -> SystemCommandRunner {
            SystemCommandRunner(
                permission: permission,
                commandCharacter: { $0 == self.qCode ? "Q" : nil },
                isBound: { $0 == self.bound },
                canPost: { self.postAllowed },
                post: { self.events.append($0) },
                runProcess: { url, arguments in
                    self.processes.append((url, arguments))
                    if self.throwsOnLaunch { throw CocoaError(.fileReadNoSuchFile) }
                    return self.processResult
                },
                report: { command, failure in
                    self.reports.append((command, failure))
                    return self.wantsAccess
                }
            )
        }
    }

    @Test(arguments: [true, false])
    func deniedLockOnlyRequestsAccessWhenChosen(request: Bool) async {
        let probe = Probe()
        probe.permission.isGranted = false
        probe.wantsAccess = request
        await probe.runner().perform(.lockScreen)
        #expect(probe.permission.requests == (request ? 1 : 0))
        #expect(probe.reports.count == 1)
        #expect(probe.reports.first?.0 == .lockScreen)
        #expect(probe.reports.first?.1 == .permission)
        #expect(probe.events.isEmpty && probe.processes.isEmpty)
    }

    @Test func lockFailsClosed() async {
        let probe = Probe()
        let runner = probe.runner()
        probe.qCode = nil
        await runner.perform(.lockScreen)
        probe.qCode = 12
        probe.bound = HotKey(keyCode: 12, modifiers: [.command, .control], keyLabel: "Q")
        await runner.perform(.lockScreen)
        probe.bound = nil
        probe.postAllowed = false
        await runner.perform(.lockScreen)
        #expect(probe.reports.map { $0.1 } == [.shortcutUnavailable, .shortcutUnavailable, .postingUnavailable])
        #expect(probe.reports.allSatisfy { $0.0 == .lockScreen })
        #expect(probe.events.isEmpty && probe.processes.isEmpty)
        #expect(probe.permission.requests == 0)
    }

    @Test func lockUsesTranslatedKeyAndTagsBothEvents() async {
        let probe = Probe()
        probe.qCode = 37
        await probe.runner().perform(.lockScreen)
        #expect(probe.events.map(\.type) == [.keyDown, .keyUp])
        for event in probe.events {
            #expect(event.flags == [.maskControl, .maskCommand])
            #expect(event.getIntegerValueField(.keyboardEventKeycode) == 37)
            #expect(event.getIntegerValueField(.eventSourceUserData) == SystemPaster.syntheticEventTag)
        }
        #expect(probe.reports.isEmpty && probe.processes.isEmpty)
        #expect(probe.permission.requests == 0)
    }

    @Test func sleepUsesOnlyFixedProcessesWithoutPermission() async {
        let probe = Probe()
        probe.permission.isGranted = false
        let runner = probe.runner()
        await runner.perform(.sleepDisplays)
        await runner.perform(.sleepMac)
        #expect(probe.processes.map { $0.0.path } == ["/usr/bin/pmset", "/usr/bin/pmset"])
        #expect(probe.processes.map { $0.1 } == [["displaysleepnow"], ["sleepnow"]])
        #expect(probe.permission.requests == 0)
        #expect(probe.events.isEmpty && probe.reports.isEmpty)
    }

    @Test func sleepReportsLaunchAndExitFailures() async {
        let probe = Probe()
        let runner = probe.runner()
        probe.throwsOnLaunch = true
        await runner.perform(.sleepDisplays)
        probe.throwsOnLaunch = false
        probe.processResult = false
        await runner.perform(.sleepMac)
        #expect(probe.processes.count == 2)
        #expect(probe.reports.map { $0.0 } == [.sleepDisplays, .sleepMac])
        #expect(probe.reports.map { $0.1 } == [.sleepFailed, .sleepFailed])
        #expect(probe.events.isEmpty && probe.permission.requests == 0)
    }

    @Test func performerForwardsOnlySystemEffects() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        var commands: [SystemCommand] = []
        var configured: [String] = []
        var layouts: [WindowLayout] = []
        let performer = SystemActionPerformer(
            pasteboard: pasteboard,
            applyLayout: { layouts.append($0) },
            configureHotKey: { configured.append($0) },
            runSystemCommand: { commands.append($0) }
        )
        performer.perform(.configureHotKey("macey.system.lock-screen"))
        #expect(commands.isEmpty)
        for command in SystemCommand.allCases {
            performer.perform(.system(command))
        }
        #expect(commands == SystemCommand.allCases)
        #expect(configured == ["macey.system.lock-screen"])
        #expect(layouts.isEmpty)
    }

    @Test func lockBindingSurvivesReloadAndIgnoresStaleCallbacks() throws {
        let defaults = try #require(UserDefaults(suiteName: "SystemCommands-\(UUID().uuidString)"))
        let lock = try #require(HotKeyAction.command(id: "macey.system.lock-screen"))
        let key = HotKey(keyCode: 37, modifiers: [.command, .shift], keyLabel: "L")
        let registrar = FakeRegistrar()
        let settings = HotKeySettings(defaults: defaults, register: registrar.register)
        let conflict = try #require(HotKeyAction.launcher.defaultHotKey)
        #expect(settings.assign(conflict, to: lock) == .conflict(.launcher))
        #expect(settings.assign(key, to: lock) == .assigned)
        let reloaded = FakeRegistrar()
        let restored = HotKeySettings(defaults: defaults, register: reloaded.register)
        let performer = StubPerformer()
        restored.onFire = { action in
            if case .system(let command) = action.target { performer.perform(.system(command)) }
        }
        restored.refresh()
        #expect(restored.action(holding: key) == lock)
        #expect(performer.effects.isEmpty)
        let fire = try #require(reloaded.handlers[WindowHotKeyBinding(key)])
        fire()
        #expect(performer.effects == [.system(.lockScreen)])
        #expect(restored.assign(nil, to: lock) == .assigned)
        #expect(restored.action(holding: key) == nil)
        fire()
        #expect(performer.effects == [.system(.lockScreen)])
    }
}
