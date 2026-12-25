import Darwin
import Foundation
@testable import MaceyKit
import Testing

struct ScriptFixture {
    let directory: URL

    init() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("Scripts \(UUID())", isDirectory: true).resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        directory = URL(fileURLWithPath: path.path, isDirectory: true)
    }

    func write(_ source: String, name: String = "Test.sh") throws -> ScriptEntry {
        let url = directory.appendingPathComponent(name)
        try source.write(to: url, atomically: true, encoding: .utf8)
        return ScriptEntry(url: url)
    }

    func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ScriptRunnerTests {
    @Test(arguments: ["", "  \"'; $(touch marker) & * \\ $HOME  "])
    func oneLiteralArgument(_ input: String) async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let entry = try fixture.write(#"printf '%s|%s|%s' "$#" "$(pwd -P)" "$1""#, name: "Two words.sh")
        let result = try await ScriptRunner().run(entry, in: fixture.directory, input: input)
        let physical = try #require(realpath(fixture.directory.path, nil))
        defer { free(physical) }
        #expect(result == ScriptOutput(text: "1|\(String(cString: physical))|\(input)", truncated: false, end: .exited(0)))
        #expect(!fixture.exists("marker"))
    }

    @Test func emptyOutputAndDiagnostics() async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let runner = ScriptRunner()
        let silent = try fixture.write("read value || exit 0")
        let result = try await runner.run(silent, in: fixture.directory, input: "")
        #expect(result == ScriptOutput(text: "", truncated: false, end: .exited(0)))
        let failed = try fixture.write("printf 'out'; printf 'err' >&2; exit 7")
        let diagnostic = try await runner.run(failed, in: fixture.directory, input: "")
        #expect(diagnostic == ScriptOutput(text: "outerr", truncated: false, end: .exited(7)))
        let killed = try fixture.write("kill -TERM $$")
        let signal = try await runner.run(killed, in: fixture.directory, input: "")
        #expect(signal.end == .signaled(SIGTERM))
    }

    @Test func boundedCapture() async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let large = try fixture.write("printf 'start'; /bin/dd if=/dev/zero bs=65536 count=32 2>/dev/null")
        let output = try await ScriptRunner(timeout: .seconds(5)).run(large, in: fixture.directory, input: "")
        #expect(output.end == .exited(0))
        #expect(output.truncated)
        #expect(output.text.utf8.count == 65_536)
        #expect(output.text.hasPrefix("start"))
        let invalid = try fixture.write(#"printf '\377abc'"#)
        let small = try await ScriptRunner(outputLimit: 2).run(invalid, in: fixture.directory, input: "")
        #expect(small == ScriptOutput(text: "�a", truncated: true, end: .exited(0)))
    }

    @Test func rejectsInvalidPathsAndInput() async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let other = try ScriptFixture()
        defer { other.remove() }
        let entry = try fixture.write("touch marker")
        let runner = ScriptRunner()
        await #expect(throws: (any Error).self) {
            try await runner.run(entry, in: other.directory, input: "")
        }
        await #expect(throws: (any Error).self) {
            try await runner.run(entry, in: fixture.directory, input: "bad\0input")
        }
        let target = try other.write("touch marker")
        try FileManager.default.removeItem(at: entry.url)
        try FileManager.default.createSymbolicLink(at: entry.url, withDestinationURL: target.url)
        await #expect(throws: (any Error).self) {
            try await runner.run(entry, in: fixture.directory, input: "")
        }
        #expect(!fixture.exists("marker"))
        #expect(!other.exists("marker"))
    }

    @Test func cancellationBeforeLaunch() async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let entry = try fixture.write("touch marker")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ScriptRunner().run(entry, in: fixture.directory, input: "")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!fixture.exists("marker"))
    }

    @Test func continuousOutputTimesOut() async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let entry = try fixture.write("/usr/bin/yes")
        let output = try await ScriptRunner(timeout: .milliseconds(300)).run(entry, in: fixture.directory, input: "")
        #expect(output.end == .timedOut)
        #expect(output.truncated)
    }

    @Test(arguments: [true, false])
    func stopsForegroundChild(cancel: Bool) async throws {
        let fixture = try ScriptFixture()
        defer { fixture.remove() }
        let entry = try fixture.write("""
            echo $$ > leader
            /bin/sh -c 'trap "" TERM; touch ready; sleep 3; touch delayed'
            touch finished
            """)
        let runner = ScriptRunner(timeout: .seconds(cancel ? 6 : 1))
        let start = ContinuousClock.now
        let task = Task { try await runner.run(entry, in: fixture.directory, input: "") }
        defer { task.cancel() }
        while !fixture.exists("ready"), ContinuousClock.now < start + .milliseconds(900) {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(fixture.exists("ready"))
        let ready = ContinuousClock.now
        if cancel {
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
        } else {
            let result = try await task.value
            #expect(result.end == .timedOut)
        }
        #expect(ContinuousClock.now < start + .seconds(2))
        let leader = try String(contentsOf: fixture.directory.appendingPathComponent("leader"), encoding: .utf8)
        let pid = try #require(Int32(leader.trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(pid, 0) == -1)
        #expect(errno == ESRCH)
        try await Task.sleep(until: ready + .milliseconds(3500), clock: .continuous)
        #expect(!fixture.exists("delayed"))
        #expect(!fixture.exists("finished"))
    }
}
