import CoreGraphics
import Foundation
import MaceyCore

@MainActor
final class SystemCommandRunner {
    enum Failure: Equatable {
        case permission, shortcutUnavailable, postingUnavailable, sleepFailed
    }

    private let permission: any AccessibilityPermission
    private let commandCharacter: @MainActor (UInt32) -> String?
    private let isBound: @MainActor (HotKey) -> Bool
    private let canPost: @MainActor () -> Bool
    private let post: @MainActor (CGEvent) -> Void
    private let runProcess: @MainActor (URL, [String]) async throws -> Bool
    private let report: @MainActor (SystemCommand, Failure) -> Bool

    init(
        permission: any AccessibilityPermission,
        commandCharacter: @escaping @MainActor (UInt32) -> String?,
        isBound: @escaping @MainActor (HotKey) -> Bool,
        canPost: @escaping @MainActor () -> Bool,
        post: @escaping @MainActor (CGEvent) -> Void,
        runProcess: @escaping @MainActor (URL, [String]) async throws -> Bool,
        report: @escaping @MainActor (SystemCommand, Failure) -> Bool
    ) {
        self.permission = permission
        self.commandCharacter = commandCharacter
        self.isBound = isBound
        self.canPost = canPost
        self.post = post
        self.runProcess = runProcess
        self.report = report
    }

    func perform(_ command: SystemCommand) async {
        switch command {
        case .lockScreen:
            lockScreen()
        case .sleepDisplays, .sleepMac:
            let argument = command == .sleepDisplays ? "displaysleepnow" : "sleepnow"
            let executable = URL(fileURLWithPath: "/usr/bin/pmset")
            if (try? await runProcess(executable, [argument])) != true {
                _ = report(command, .sleepFailed)
            }
        }
    }

    private func lockScreen() {
        guard permission.isGranted else {
            if report(.lockScreen, .permission) { permission.request() }
            return
        }
        guard let code = (UInt32(0)...127).first(where: {
            let character = commandCharacter($0)
            return character == "q" || character == "Q"
        }), !isBound(HotKey(keyCode: code, modifiers: [.control, .command], keyLabel: "Q")) else {
            _ = report(.lockScreen, .shortcutUnavailable)
            return
        }
        guard canPost(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false)
        else {
            _ = report(.lockScreen, .postingUnavailable)
            return
        }
        for event in [down, up] {
            event.flags = [.maskControl, .maskCommand]
            event.setIntegerValueField(.eventSourceUserData, value: SystemPaster.syntheticEventTag)
        }
        post(down)
        post(up)
    }

    static func runProcess(_ executable: URL, _ arguments: [String]) async throws -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationReason == .exit && finished.terminationStatus == 0)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
