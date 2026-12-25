import Darwin
import Foundation
import os

protocol ScriptRunning: Sendable {
    func run(_ entry: ScriptEntry, in directory: URL, input: String) async throws -> ScriptOutput
}

struct ScriptOutput: Equatable, Sendable {
    enum End: Equatable, Sendable {
        case exited(Int32)
        case signaled(Int32)
        case timedOut
    }

    let text: String
    let truncated: Bool
    let end: End
}

struct ScriptRunner: ScriptRunning {
    private let timeout: Duration
    private let outputLimit: Int

    init(timeout: Duration = .seconds(30), outputLimit: Int = 65_536) {
        self.timeout = timeout
        self.outputLimit = max(0, outputLimit)
    }

    func run(_ entry: ScriptEntry, in directory: URL, input: String) async throws -> ScriptOutput {
        guard !input.utf8.contains(0) else { throw CocoaError(.fileReadInvalidFileName) }
        let child = try await launch(entry, in: directory, input: input)
        defer { close(child.pipe) }

        let deadline = ContinuousClock.now + timeout
        var capture = Capture(limit: outputLimit)
        var owned = true
        do {
            while true {
                try Task.checkCancellation()
                if ContinuousClock.now >= deadline {
                    await terminate(child.pid)
                    owned = false
                    try Task.checkCancellation()
                    return capture.output(.timedOut)
                }
                let busy = try capture.readBatch(child.pipe)
                var status: Int32 = 0
                let result = waitpid(child.pid, &status, WNOHANG)
                if result == child.pid {
                    owned = false
                    // A descendant may still hold the pipe open. Drain buffered data without waiting for EOF.
                    for _ in 0..<16 {
                        try Task.checkCancellation()
                        if try !capture.readBatch(child.pipe) { break }
                    }
                    let signal = status & 0x7f
                    return capture.output(signal == 0 ? .exited((status >> 8) & 0xff) : .signaled(signal))
                }
                if result == -1 && errno != EINTR {
                    let code = errno
                    if code == ECHILD { owned = false }
                    throw Self.error(code)
                }
                if !busy { try await Task.sleep(for: .milliseconds(10)) }
            }
        } catch {
            if owned { await terminate(child.pid) }
            throw error
        }
    }

    private typealias Child = (pid: pid_t, pipe: Int32)

    // Filesystem validation and spawn may block on a volume. Cancellation only sets a flag;
    // the supervisor remains the sole owner of the PID and descriptors.
    private func launch(_ entry: ScriptEntry, in directory: URL, input: String) async throws -> Child {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global().async {
                    continuation.resume(with: Result {
                        try spawn(entry, in: directory, input: input, cancelled: cancelled)
                    })
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private func spawn(
        _ entry: ScriptEntry, in directory: URL, input: String, cancelled: OSAllocatedUnfairLock<Bool>
    ) throws -> Child {
        var actions: posix_spawn_file_actions_t?
        try Self.check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(flags)))
        var signals = sigset_t()
        sigemptyset(&signals)
        try Self.check(posix_spawnattr_setsigmask(&attributes, &signals))
        sigaddset(&signals, SIGTERM)
        try Self.check(posix_spawnattr_setsigdefault(&attributes, &signals))
        try Self.check(posix_spawnattr_setpgroup(&attributes, 0))
        if #available(macOS 26, *) {
            try Self.check(posix_spawn_file_actions_addchdir(&actions, directory.path))
        } else {
            try Self.check(posix_spawn_file_actions_addchdir_np(&actions, directory.path))
        }

        var descriptors = [Int32](repeating: -1, count: 2)
        guard pipe(&descriptors) == 0 else { throw Self.error(errno) }
        let reader = descriptors[0]
        let writer = descriptors[1]
        defer { close(writer) }
        var spawned = false
        defer { if !spawned { close(reader) } }
        guard reader > STDERR_FILENO, writer > STDERR_FILENO else { throw Self.error(EBADF) }
        guard fcntl(reader, F_SETFD, FD_CLOEXEC) != -1, fcntl(writer, F_SETFD, FD_CLOEXEC) != -1,
              fcntl(reader, F_SETFL, O_NONBLOCK) != -1 else { throw Self.error(errno) }
        try Self.check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, writer, STDOUT_FILENO))
        try Self.check(posix_spawn_file_actions_adddup2(&actions, writer, STDERR_FILENO))
        try Self.check(posix_spawn_file_actions_addclose(&actions, reader))
        try Self.check(posix_spawn_file_actions_addclose(&actions, writer))

        let strings: [String] = ["/bin/sh", entry.url.path, input]
        let arguments = strings.map { strdup($0) }
        let environment = ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") }
        defer {
            arguments.forEach { free($0) }
            environment.forEach { free($0) }
        }
        guard arguments.allSatisfy({ $0 != nil }), environment.allSatisfy({ $0 != nil }) else {
            throw Self.error(ENOMEM)
        }
        var envp = environment + [nil]
        var argv = arguments + [nil]
        var pid: pid_t = 0
        try ScriptDiscovery.validate(entry.url, in: directory)
        if cancelled.withLock({ $0 }) { throw CancellationError() }
        try Self.check(posix_spawn(&pid, "/bin/sh", &actions, &attributes, &argv, &envp))
        spawned = true
        return (pid, reader)
    }

    /// Keep the leader unreaped until both signals have been sent, even if it exits on SIGTERM.
    private func terminate(_ pid: pid_t) async {
        guard pid > 1, pid != getpgrp() else { return }
        kill(-pid, SIGTERM)
        // Cleanup must complete even when the task is cancelled. Keep blocking waitpid off the cooperative pool.
        await withCheckedContinuation { continuation in
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(150)) {
                kill(-pid, SIGKILL)
                while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
                continuation.resume()
            }
        }
    }

    private static func check(_ code: Int32) throws {
        if code != 0 { throw error(code) }
    }

    private static func error(_ code: Int32) -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }

    private struct Capture {
        let limit: Int
        var bytes: [UInt8] = []
        var truncated = false
        var buffer = [UInt8](repeating: 0, count: 8192)

        /// Return whether the whole batch was busy, so continuous output cannot defer cancellation or timeout.
        mutating func readBatch(_ pipe: Int32) throws -> Bool {
            for _ in 0..<8 {
                let count = read(pipe, &buffer, buffer.count)
                if count == 0 { return false }
                if count < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN { return false }
                    throw ScriptRunner.error(errno)
                }
                let keep = min(count, limit - bytes.count)
                bytes.append(contentsOf: buffer.prefix(keep))
                if keep < count { truncated = true }
            }
            return true
        }

        func output(_ end: ScriptOutput.End) -> ScriptOutput {
            ScriptOutput(text: String(decoding: bytes, as: UTF8.self), truncated: truncated, end: end)
        }
    }
}
