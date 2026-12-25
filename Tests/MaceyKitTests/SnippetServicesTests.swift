import AppKit
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
final class FakeTyper: SnippetTyping {
    struct Call: Equatable {
        let app: FrontApp?
        let deleting: Int
        let leftMoves: Int
    }

    private(set) var calls: [Call] = []

    func insert(into app: FrontApp?, deleting: Int, leftMoves: Int) {
        calls.append(Call(app: app, deleting: deleting, leftMoves: leftMoves))
    }
}

@MainActor
final class FakeMonitor: KeystrokeMonitoring {
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var handler: (@MainActor (Keystroke) -> Void)?

    func start(_ handler: @escaping @MainActor (Keystroke) -> Void) {
        starts += 1
        self.handler = handler
    }

    func stop() {
        stops += 1
        handler = nil
    }
}

/// A temp snippets file and a defaults suite unique to one test.
struct SnippetFixture {
    let fileURL: URL
    let defaults: UserDefaults

    init() {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("MaceySnippetTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Snippets", isDirectory: true)
            .appendingPathComponent("snippets.json")
        defaults = UserDefaults(suiteName: "MaceySnippetTests-\(UUID().uuidString)")!
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    static let now = Date(timeIntervalSince1970: 1_800_000_000)
}

@MainActor
struct SnippetServicesTests {
    let fixture = SnippetFixture()
    let now = SnippetFixture.now
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)

    private func snippet(_ name: String, keyword: String = "", body: String = "text") -> Snippet {
        Snippet(name: name, keyword: keyword, folder: "General", body: body, modifiedAt: now)
    }

    private func makeInserter(clipboard: FakeClipboard, typer: FakeTyper) -> SnippetInserter {
        let now = self.now
        return SnippetInserter(clipboard: clipboard, typer: typer, calendar: SnippetFixture.calendar, now: { now })
    }

    // MARK: Store

    @Test func missingFileIsEmpty() {
        #expect(SnippetStore(fileURL: fixture.fileURL).library.snippets.isEmpty)
    }

    @Test func saveReloadsAndRemove() {
        let store = SnippetStore(fileURL: fixture.fileURL)
        let sig = snippet("Sig", keyword: ";sig")
        store.save(sig)
        store.save(snippet("Other"))

        let reloaded = SnippetStore(fileURL: fixture.fileURL)
        #expect(reloaded.library.snippets.map(\.name) == ["Sig", "Other"])
        #expect(reloaded.library.snippet(id: sig.id)?.keyword == ";sig")

        store.remove(id: sig.id)
        #expect(store.library.snippets.map(\.name) == ["Other"])
        #expect(SnippetStore(fileURL: fixture.fileURL).library.snippets.map(\.name) == ["Other"])
    }

    @Test func draftIsNotWritten() throws {
        let store = SnippetStore(fileURL: fixture.fileURL)
        store.draft = SnippetDraft(snippetID: nil, name: "secret", keyword: "", folder: "", body: "draft")
        store.save(snippet("Saved"))
        let data = try Data(contentsOf: fixture.fileURL)
        #expect(String(decoding: data, as: UTF8.self).contains("secret") == false)
        #expect(SnippetStore(fileURL: fixture.fileURL).draft == nil)
    }

    @Test func atomicImportAndRoundTrip() throws {
        let store = SnippetStore(fileURL: fixture.fileURL)
        let original = snippet("Original", keyword: ";sig")
        #expect(store.save(original))
        let draft = SnippetDraft(snippetID: nil, name: "draft", keyword: "", folder: "", body: "draft")
        store.draft = draft
        store.clipDraft = (UUID(), draft)
        let backup = fixture.fileURL.deletingLastPathComponent().appendingPathComponent("backup.json")
        let bytes = try Data(contentsOf: fixture.fileURL)
        let rows = [SnippetImportRow(snippet: snippet("One")), SnippetImportRow(snippet: snippet("Two", keyword: ";sig"))]
        #expect(throws: (any Error).self) { try store.importRows(rows) }
        #expect(throws: (any Error).self) { try store.importRows([]) }
        #expect(try Data(contentsOf: fixture.fileURL) == bytes)
        #expect(try store.importRows([rows[0]]) == 1)
        #expect(store.library.snippets == [original, rows[0].snippet])
        #expect(store.draft == draft && store.clipDraft?.draft == draft)
        #expect(SnippetStore(fileURL: fixture.fileURL).library == store.library)
        try store.exportSnippets(to: backup)
        let fresh = SnippetStore(fileURL: SnippetFixture().fileURL)
        let imported = try fresh.previewImport(from: backup)
        #expect(try fresh.importRows(imported) == 2)
        #expect(fresh.library.snippets.map(\.name) == store.library.snippets.map(\.name))
        #expect(fresh.library.snippets.map(\.keyword) == store.library.snippets.map(\.keyword))
        #expect(fresh.library.snippets.map(\.body) == store.library.snippets.map(\.body))
        let alias = backup.deletingLastPathComponent().appendingPathComponent("alias.json")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.fileURL)
        let saved = try Data(contentsOf: fixture.fileURL)
        let variant = backup.deletingLastPathComponent().appendingPathComponent("SNIPPETS.json")
        var destinations = [fixture.fileURL, alias]
        if FileManager.default.fileExists(atPath: variant.path) {
            destinations.append(variant)
        }
        for url in destinations {
            #expect(throws: (any Error).self) { try store.exportSnippets(to: url) }
        }
        #expect(try Data(contentsOf: fixture.fileURL) == saved)
    }

    @Test func corruptStorageProtectsBackupAndNewLibraryExportsEmpty() throws {
        let files = FileManager.default
        let directory = fixture.fileURL.deletingLastPathComponent()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let backup = directory.appendingPathComponent("backup.json")
        try SnippetStore(fileURL: fixture.fileURL).exportSnippets(to: backup)
        #expect(try Data(contentsOf: backup) == Data("[]".utf8))
        let bytes = Data("existing backup".utf8)
        let corrupt = Data("invalid".utf8)
        try bytes.write(to: backup)
        try corrupt.write(to: fixture.fileURL)
        let store = SnippetStore(fileURL: fixture.fileURL)
        #expect(!store.save(snippet("New")))
        #expect(throws: (any Error).self) { try store.importRows([SnippetImportRow(snippet: snippet("One"))]) }
        #expect(throws: (any Error).self) { try store.exportSnippets(to: backup) }
        #expect(try Data(contentsOf: backup) == bytes)
        #expect(try Data(contentsOf: fixture.fileURL) == corrupt)
    }

    @Test func editorAndImportKeepChangesOnWriteFailure() throws {
        let store = SnippetStore(fileURL: fixture.fileURL)
        #expect(store.save(snippet("Existing")))
        let before = store.library
        try FileManager.default.removeItem(at: fixture.fileURL)
        try FileManager.default.createDirectory(at: fixture.fileURL, withIntermediateDirectories: false)
        var closed = false
        let editor = SnippetEditorModel(snippetID: nil, store: store) { _ in closed = true }
        editor.query = "New"
        editor.body = "example"
        editor.perform(command: SnippetCommand.save)
        #expect(!closed && editor.problem != nil && store.draft?.body == "example")
        let existing = try #require(before.snippets.first)
        let editing = SnippetEditorModel(snippetID: existing.id, store: store) { _ in closed = true }
        editing.body = "edited"
        let draft = try #require(store.draft)
        editing.perform(command: SnippetCommand.delete)
        #expect(!closed && editing.problem != nil && store.draft == draft)
        #expect(store.library == before)
        #expect(throws: (any Error).self) { try store.importRows([SnippetImportRow(snippet: snippet("One"))]) }
        #expect(store.library == before)
    }

    // MARK: Inserter

    @Test func noClipboardTokenAndAsksNeverReads() {
        let clipboard = FakeClipboard()
        clipboard.accessState = .asks
        clipboard.next = .text("user")
        let typer = FakeTyper()
        let inserter = makeInserter(clipboard: clipboard, typer: typer)
        let plain = snippet("Plain", body: "On {date}")

        #expect(inserter.expansion(of: plain).text == "On January 15, 2027")
        inserter.copy(plain)
        inserter.insert(plain, into: safari, deleting: 0)

        #expect(clipboard.reads == 0)
        #expect(clipboard.writes == [.text("On January 15, 2027"), .text("On January 15, 2027")])
    }

    @Test func insertWritesAndTypes() {
        let clipboard = FakeClipboard()
        let typer = FakeTyper()
        let inserter = makeInserter(clipboard: clipboard, typer: typer)

        inserter.insert(snippet("Log", body: "log({cursor});"), into: safari, deleting: 4)

        #expect(clipboard.writes == [.text("log();")])
        #expect(typer.calls == [FakeTyper.Call(app: safari, deleting: 4, leftMoves: 2)])
    }

    @Test func copyDoesNotType() {
        let clipboard = FakeClipboard()
        let typer = FakeTyper()
        makeInserter(clipboard: clipboard, typer: typer).copy(snippet("a", body: "hello"))
        #expect(clipboard.writes == [.text("hello")])
        #expect(typer.calls.isEmpty)
    }

    @Test func ownWriteIsNotTakenForUserCopy() {
        let clipboard = FakeClipboard()
        clipboard.next = .text("first")
        let typer = FakeTyper()
        let inserter = makeInserter(clipboard: clipboard, typer: typer)
        let quote = snippet("Quote", body: "> {clipboard}")

        inserter.insert(quote, into: nil, deleting: 0)
        #expect(clipboard.writes == [.text("> first")])

        clipboard.next = .text("> first")
        #expect(inserter.expansion(of: quote).text == "> first")

        clipboard.next = .text("second")
        clipboard.changeCount += 1
        #expect(inserter.expansion(of: quote).text == "> second")
    }

    // MARK: SystemClipboard

    @Test func currentTextIncludesOwnWrites() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let clipboard = SystemClipboard(pasteboard: pasteboard)
        clipboard.write(.text("x"))
        #expect(clipboard.currentText() == "x")
        #expect(clipboard.read() == nil)
    }

    @Test func currentTextSkipsConcealed() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("hunter2", forType: .string)
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        #expect(SystemClipboard(pasteboard: pasteboard).currentText() == nil)
    }

    // MARK: Expander

    private struct ExpanderRig {
        let store: SnippetStore
        let clipboard: FakeClipboard
        let typer: FakeTyper
        let monitor: FakeMonitor
        let permission: FakePermission
        let expander: SnippetExpander
    }

    private func makeExpander(granted: Bool, keywords: [String: String] = [:]) -> ExpanderRig {
        let store = SnippetStore(fileURL: fixture.fileURL)
        for (keyword, body) in keywords.sorted(by: { $0.key < $1.key }) {
            store.save(snippet("Snippet \(keyword)", keyword: keyword, body: body))
        }
        let clipboard = FakeClipboard()
        let typer = FakeTyper()
        let monitor = FakeMonitor()
        let permission = FakePermission(granted: granted)
        let now = self.now
        let inserter = SnippetInserter(clipboard: clipboard, typer: typer, calendar: SnippetFixture.calendar, now: { now })
        let expander = SnippetExpander(
            store: store,
            inserter: inserter,
            monitor: monitor,
            permission: permission,
            defaults: fixture.defaults,
            retryInterval: 0
        )
        return ExpanderRig(
            store: store,
            clipboard: clipboard,
            typer: typer,
            monitor: monitor,
            permission: permission,
            expander: expander
        )
    }

    private func type(_ text: String, _ expander: SnippetExpander) {
        for character in text {
            expander.handle(.text(String(character)))
        }
    }

    @Test func offByDefault() {
        let rig = makeExpander(granted: true)
        #expect(!rig.expander.isEnabled)
        rig.expander.refresh()
        #expect(rig.monitor.starts == 0)
        #expect(!rig.expander.isRunning)
    }

    @Test func enabledWithoutPermissionWaits() {
        let rig = makeExpander(granted: false)
        rig.expander.isEnabled = true
        rig.expander.refresh()
        #expect(rig.monitor.starts == 0)
        #expect(!rig.expander.isRunning)
        #expect(rig.permission.requests == 0)

        rig.permission.isGranted = true
        rig.expander.refresh()
        rig.expander.refresh()
        #expect(rig.monitor.starts == 1)
        #expect(rig.expander.isRunning)
    }

    @Test func typedKeywordInserts() {
        let rig = makeExpander(granted: true, keywords: [";clog": "console.log({cursor});"])
        rig.expander.isEnabled = true
        #expect(rig.monitor.starts == 1)

        type(";clog", rig.expander)

        #expect(rig.clipboard.writes == [.text("console.log();")])
        #expect(rig.typer.calls == [FakeTyper.Call(app: nil, deleting: 5, leftMoves: 2)])
    }

    @Test func monitorHandlerFeedsExpander() throws {
        let rig = makeExpander(granted: true, keywords: [";a1": "A"])
        rig.expander.isEnabled = true
        let handler = try #require(rig.monitor.handler)
        for character in ";a1" {
            handler(.text(String(character)))
        }
        #expect(rig.typer.calls == [FakeTyper.Call(app: nil, deleting: 3, leftMoves: 0)])
    }

    @Test func unknownWordDoesNothing() {
        let rig = makeExpander(granted: true, keywords: [";sig": "Best"])
        rig.expander.isEnabled = true
        type("hello ;si", rig.expander)
        #expect(rig.typer.calls.isEmpty)
        #expect(rig.clipboard.writes.isEmpty)
    }

    @Test func boundaryBreaksKeyword() {
        let rig = makeExpander(granted: true, keywords: ["ty": "thank you"])
        rig.expander.isEnabled = true
        type("that", rig.expander)
        rig.expander.handle(.boundary)
        type("you", rig.expander)
        #expect(rig.typer.calls.isEmpty)
    }

    @Test func turningOffStops() {
        let rig = makeExpander(granted: true)
        rig.expander.isEnabled = true
        #expect(rig.expander.isRunning)
        rig.expander.isEnabled = false
        #expect(rig.monitor.stops == 1)
        #expect(!rig.expander.isRunning)
    }

    @Test func flagReloadsFromDefaults() {
        let rig = makeExpander(granted: false)
        rig.expander.isEnabled = true
        let again = makeExpander(granted: false)
        #expect(again.expander.isEnabled)
        #expect(fixture.defaults.bool(forKey: SnippetExpander.enabledDefaultsKey))
    }

    // MARK: Keystroke

    @Test func keystrokeMapping() {
        func stroke(_ keyCode: UInt16, _ characters: String?, command: Bool = false, control: Bool = false, option: Bool = false) -> Keystroke {
            SystemKeystrokeMonitor.keystroke(
                keyCode: keyCode,
                characters: characters,
                command: command,
                control: control,
                option: option
            )
        }
        #expect(stroke(51, "\u{7F}") == .backspace)
        #expect(stroke(51, "\u{7F}", option: true) == .boundary)
        #expect(stroke(0, "a") == .text("a"))
        #expect(stroke(49, " ") == .text(" "))
        #expect(stroke(0, "å", option: true) == .text("å"))
        #expect(stroke(0, "a", command: true) == .boundary)
        #expect(stroke(0, "a", control: true) == .boundary)
        #expect(stroke(36, "\r") == .boundary)
        #expect(stroke(48, "\t") == .boundary)
        #expect(stroke(124, "\u{F702}") == .boundary)
        #expect(stroke(0, nil) == .boundary)
        #expect(stroke(0, "") == .boundary)
    }
}
