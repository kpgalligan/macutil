import AppKit
import CryptoKit
import Foundation
import MaceyCore
@testable import MaceyKit
import Testing

@MainActor
final class FakeClipboard: ClipboardAccess {
    var changeCount = 0
    var accessState: ClipboardAccessState = .allowed
    var next: ClipPayload?
    var onRead: (() -> Void)?
    private(set) var reads = 0
    private(set) var writes: [ClipPayload] = []

    func read() -> ClipPayload? {
        reads += 1
        onRead?()
        return next
    }

    func write(_ payload: ClipPayload) {
        writes.append(payload)
    }
}

@MainActor
final class FakeFrontApps: FrontAppProviding {
    var current: FrontApp?

    init(_ current: FrontApp? = nil) {
        self.current = current
    }
}

@MainActor
final class FakePermission: AccessibilityPermission {
    var isGranted: Bool
    private(set) var requests = 0

    init(granted: Bool) {
        isGranted = granted
    }

    func request() {
        requests += 1
    }
}

@MainActor
final class FakePaster: Pasting {
    private(set) var pasted: [FrontApp] = []

    func paste(into app: FrontApp) {
        pasted.append(app)
    }
}

/// A temp clipboard directory and a defaults suite unique to one test.
struct ClipFixture {
    let directory: URL
    let defaults: UserDefaults

    init() {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MaceyClipTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("Clipboard", isDirectory: true)
        defaults = UserDefaults(suiteName: "MaceyClipTests-\(UUID().uuidString)")!
    }

    var imagesDirectory: URL {
        directory.appendingPathComponent("Images", isDirectory: true)
    }

    static func png(width: Int = 3, height: Int = 2) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }

    static func sha(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
struct ClipboardStoreTests {
    let fixture = ClipFixture()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let safari = FrontApp(name: "Safari", bundleID: "com.apple.Safari", pid: 42)

    private func makeStore() -> ClipboardStore {
        ClipboardStore(directory: fixture.directory, defaults: fixture.defaults, now: { now })
    }

    // MARK: Store

    @Test func offByDefaultIgnoresRecord() {
        let store = makeStore()
        #expect(!store.isEnabled)
        store.record(.text("hello"), source: safari, at: now)
        #expect(store.history.items.isEmpty)
    }

    @Test func recordedTextReloads() {
        let store = makeStore()
        store.isEnabled = true
        store.record(.text("hello"), source: safari, at: now)

        let reloaded = makeStore()
        #expect(reloaded.isEnabled)
        #expect(reloaded.history.items.map(\.text) == ["hello"])
        #expect(reloaded.history.items.first?.sourceApp == "Safari")
        #expect(reloaded.history.items.first?.copiedAt == now)
    }

    @Test func imageFileIsSharedAndDeleted() throws {
        let store = makeStore()
        store.isEnabled = true
        let png = ClipFixture.png()
        let file = fixture.imagesDirectory.appendingPathComponent(ClipFixture.sha(png) + ".png")

        store.record(.image(png: png, width: 3, height: 2), source: nil, at: now)
        store.record(.image(png: png, width: 3, height: 2), source: nil, at: now + 1)

        #expect(store.history.items.count == 1)
        let item = try #require(store.history.items.first)
        #expect(item.imageFile == file.lastPathComponent)
        #expect(store.imageURL(for: item) == file)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.imagesDirectory.path).count == 1)
        #expect(store.payload(for: item) == .image(png: png, width: 3, height: 2))

        store.remove(id: item.id)
        #expect(store.history.items.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func unwritableImageIsNotInserted() throws {
        try FileManager.default.createDirectory(at: fixture.directory, withIntermediateDirectories: true)
        try Data("not a folder".utf8).write(to: fixture.imagesDirectory)
        let store = makeStore()
        store.isEnabled = true

        store.record(.image(png: ClipFixture.png(), width: 3, height: 2), source: nil, at: now)

        #expect(store.history.items.isEmpty)
    }

    @Test func blankAndOverlongTextIgnored() {
        let store = makeStore()
        store.isEnabled = true
        store.record(.text(" \n\t "), source: nil, at: now)
        store.record(.text(String(repeating: "x", count: ClipboardHistory.maxTextLength + 1)), source: nil, at: now)
        store.record(.files([]), source: nil, at: now)
        #expect(store.history.items.isEmpty)
    }

    @Test func clearUnpinnedKeepsPinned() throws {
        let store = makeStore()
        store.isEnabled = true
        store.record(.text("keep"), source: nil, at: now)
        store.record(.text("drop"), source: nil, at: now + 1)
        let keep = try #require(store.history.items.first { $0.text == "keep" })
        store.setPinned(true, id: keep.id)

        store.clearUnpinned()

        #expect(store.history.items.map(\.text) == ["keep"])
        #expect(makeStore().history.items.map(\.text) == ["keep"])
    }

    // MARK: Watcher

    @Test func pollWhileOffNeverReads() {
        let store = makeStore()
        let clipboard = FakeClipboard()
        let watcher = PasteboardWatcher(clipboard: clipboard, store: store, frontApps: FakeFrontApps(safari))
        clipboard.changeCount = 1
        clipboard.next = .text("secret")
        watcher.poll()
        #expect(clipboard.reads == 0)
        #expect(store.history.items.isEmpty)
    }

    @Test func copyBeforeTurningOnIsNotRecorded() {
        let store = makeStore()
        let clipboard = FakeClipboard()
        clipboard.changeCount = 5
        clipboard.next = .text("before")
        let watcher = PasteboardWatcher(clipboard: clipboard, store: store, frontApps: FakeFrontApps(safari))
        clipboard.changeCount = 6
        watcher.poll()

        store.isEnabled = true
        watcher.poll()

        #expect(clipboard.reads == 0)
        #expect(store.history.items.isEmpty)
    }

    @Test func oneChangeGivesOneItem() {
        let store = makeStore()
        store.isEnabled = true
        let clipboard = FakeClipboard()
        let watcher = PasteboardWatcher(clipboard: clipboard, store: store, frontApps: FakeFrontApps(safari))
        clipboard.changeCount = 1
        clipboard.next = .text("hello")

        watcher.poll()
        watcher.poll()

        #expect(clipboard.reads == 1)
        #expect(store.history.items.map(\.text) == ["hello"])
        #expect(store.history.items.first?.sourceApp == "Safari")
    }

    @Test func deniedIsNotRead() {
        let store = makeStore()
        store.isEnabled = true
        let clipboard = FakeClipboard()
        clipboard.accessState = .denied
        let watcher = PasteboardWatcher(clipboard: clipboard, store: store, frontApps: FakeFrontApps(safari))
        clipboard.changeCount = 1
        clipboard.next = .text("hello")

        watcher.poll()

        #expect(clipboard.reads == 0)
        #expect(store.history.items.isEmpty)
    }

    @Test func exclusionsAndSourceTransitions() {
        let store = makeStore()
        let board = FakeClipboard()
        let tracker = FrontAppTracker(ownPID: 1)
        let watcher = PasteboardWatcher(clipboard: board, store: store, frontApps: tracker)
        tracker.onWillChange = { watcher.sourceWillChange(from: $0, to: $1) }
        store.onCapturePolicyChange = { watcher.discardPendingChange() }
        store.isEnabled = true
        store.setExcluded(true, bundleID: "  COM.EXAMPLE.Private ")
        let blocked = FrontApp(name: "Private", bundleID: "com.example.private", pid: 2)
        tracker.didActivate(pid: safari.pid) { safari }
        tracker.didActivate(pid: 1) { blocked }
        #expect(tracker.current == safari)
        board.next = .text("test")
        board.changeCount += 1
        tracker.didActivate(pid: blocked.pid) { blocked }
        watcher.poll()
        board.changeCount += 1
        tracker.didActivate(pid: safari.pid) { safari }
        watcher.poll()
        board.changeCount += 1
        tracker.didActivate(pid: 3) { nil }
        #expect(tracker.current == nil)
        watcher.poll()
        board.changeCount += 1
        tracker.didActivate(pid: safari.pid) { safari }
        watcher.poll()
        tracker.didActivate(pid: nil) { safari }
        #expect(tracker.current == nil)
        let blank = FrontApp(name: "Unknown", bundleID: " ", pid: 4)
        tracker.didActivate(pid: blank.pid) { blank }
        board.changeCount += 1
        watcher.poll()
        let running = FakeFrontApps(safari)
        tracker.didActivate(pid: safari.pid) { running.current }
        running.current = nil
        #expect(tracker.current == nil)
        board.changeCount += 1
        watcher.poll()
        tracker.didActivate(pid: safari.pid) { safari }
        board.changeCount += 1
        store.setExcluded(true, bundleID: "com.apple.safari")
        store.setExcluded(false, bundleID: "com.apple.safari")
        watcher.poll()
        store.isEnabled = false
        board.changeCount += 1
        store.isEnabled = true
        watcher.poll()
        #expect(board.reads == 0)
        #expect(store.history.items.isEmpty)
        store.record(.image(png: ClipFixture.png(), width: 3, height: 2), source: blocked, at: now)
        #expect(!FileManager.default.fileExists(atPath: fixture.imagesDirectory.path))
        board.changeCount += 1
        board.onRead = { board.changeCount += 1 }
        watcher.poll()
        #expect(store.history.items.isEmpty)
        board.onRead = nil
        watcher.poll()
        #expect(board.reads == 2)
        #expect(store.history.items.first?.copiedAt == now)
        #expect(store.history.items.first?.sourceApp == safari.name)
    }

    @Test func expiryOnIdleReloadAndUnpin() throws {
        var clock = now
        let store = ClipboardStore(directory: fixture.directory, defaults: fixture.defaults, now: { clock })
        store.isEnabled = true
        store.retention = .oneDay
        store.record(.text("pin"), source: nil, at: now)
        let pin = try #require(store.history.items.first)
        store.setPinned(true, id: pin.id)
        store.record(.image(png: ClipFixture.png(), width: 3, height: 2), source: nil, at: now)
        let image = try #require(store.history.items.first.flatMap { store.imageURL(for: $0) })
        store.record(.text("later"), source: nil, at: now + 1)
        store.isEnabled = false
        clock += 86_400
        let board = FakeClipboard()
        PasteboardWatcher(clipboard: board, store: store, frontApps: FakeFrontApps()).poll()
        #expect(board.reads == 0)
        #expect(!FileManager.default.fileExists(atPath: image.path))
        #expect(store.history.items.map(\.text) == ["later", "pin"])
        clock += 1
        let reloaded = ClipboardStore(directory: fixture.directory, defaults: fixture.defaults, now: { clock })
        #expect(reloaded.history.items.map(\.text) == ["pin"])
        reloaded.setPinned(false, id: pin.id)
        #expect(reloaded.history.items.isEmpty)
        #expect(makeStore().history.items.isEmpty)
    }

    @Test func expirySkipsUnsafeImageNames() throws {
        let files = FileManager.default
        let store = makeStore()
        store.isEnabled = true
        store.record(.image(png: ClipFixture.png(), width: 3, height: 2), source: nil, at: now - 86_400)
        let pin = try #require(store.history.items.first)
        let pinnedFile = try #require(store.imageURL(for: pin))
        store.setPinned(true, id: pin.id)
        let name = String(repeating: "a", count: 64) + ".png"
        let sentinel = fixture.directory.appendingPathComponent(name)
        let bytes = Data("keep".utf8)
        try bytes.write(to: sentinel)
        let link = fixture.imagesDirectory.appendingPathComponent(name)
        try files.createSymbolicLink(at: link, withDestinationURL: sentinel)
        let folder = fixture.imagesDirectory.appendingPathComponent(String(repeating: "b", count: 64) + ".png")
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        var history = store.history
        for malformed in ["", "../" + name, name, folder.lastPathComponent, "bad.png"] {
            history.insert(ClipItem(kind: .image, text: "", imageFile: malformed, copiedAt: now - 86_400))
        }
        try JSONEncoder().encode(history).write(to: fixture.directory.appendingPathComponent("history.json"))
        let reloaded = makeStore()
        reloaded.retention = .oneDay
        #expect(reloaded.history == store.history)
        #expect(files.fileExists(atPath: pinnedFile.path))
        #expect(files.fileExists(atPath: link.path))
        #expect(files.fileExists(atPath: folder.path))
        #expect(try Data(contentsOf: sentinel) == bytes)
    }

    @Test func failedHistoryCommitRollsBackOnlyNewUnreferencedImages() throws {
        let files = FileManager.default
        let store = makeStore()
        store.isEnabled = true
        let png = ClipFixture.png()
        let original = ClipPayload.image(png: png, width: 3, height: 2)
        store.record(original, source: nil, at: now - 86_400)
        let before = store.history
        let pinnedFile = try #require(before.items.first.flatMap { store.imageURL(for: $0) })
        let file = fixture.directory.appendingPathComponent("history.json")
        try files.removeItem(at: file)
        try files.createDirectory(at: file, withIntermediateDirectories: false)
        store.retention = .oneDay
        #expect(files.fileExists(atPath: pinnedFile.path))
        try files.removeItem(at: pinnedFile)
        store.record(original, source: nil, at: now)
        #expect(try Data(contentsOf: pinnedFile) == png)
        let fresh = ClipFixture.png(width: 5)
        let payload = ClipPayload.image(png: fresh, width: 5, height: 2)
        let freshFile = fixture.imagesDirectory.appendingPathComponent(ClipFixture.sha(fresh) + ".png")
        store.record(payload, source: nil, at: now)
        #expect(!files.fileExists(atPath: freshFile.path))
        try fresh.write(to: freshFile)
        store.record(payload, source: nil, at: now)
        #expect(try Data(contentsOf: freshFile) == fresh)
        #expect(store.history == before)
        try files.removeItem(at: file)
        store.record(payload, source: nil, at: now)
        #expect(store.history.items.map(\.imageFile) == [freshFile.lastPathComponent])
        #expect(!files.fileExists(atPath: pinnedFile.path))
        #expect(makeStore().history == store.history)
    }

    @Test func refusesSymlinkedImagesDirectoryAndTarget() throws {
        let files = FileManager.default
        let store = makeStore()
        store.isEnabled = true
        let png = ClipFixture.png()
        let payload = ClipPayload.image(png: png, width: 3, height: 2)
        let name = ClipFixture.sha(png) + ".png"
        let outside = fixture.directory.appendingPathComponent("outside")
        try files.createDirectory(at: outside, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: fixture.imagesDirectory, withDestinationURL: outside)
        store.record(payload, source: nil, at: now)
        let target = outside.appendingPathComponent(name)
        #expect(!files.fileExists(atPath: target.path))
        try files.removeItem(at: fixture.imagesDirectory)
        try files.createDirectory(at: fixture.imagesDirectory, withIntermediateDirectories: false)
        try files.createSymbolicLink(at: fixture.imagesDirectory.appendingPathComponent(name), withDestinationURL: target)
        store.record(payload, source: nil, at: now)
        #expect(!files.fileExists(atPath: target.path))
        #expect(store.history.items.isEmpty)
    }

    // MARK: SystemClipboard

    private func withPasteboard(_ body: (NSPasteboard) throws -> Void) rethrows {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        try body(pasteboard)
    }

    @Test func ownWriteReadsBackNil() {
        withPasteboard { pasteboard in
            let clipboard = SystemClipboard(pasteboard: pasteboard)
            clipboard.write(.text("mine"))
            #expect(pasteboard.string(forType: .string) == "mine")
            #expect(clipboard.read() == nil)
        }
    }

    @Test func plainStringReadsAsText() {
        withPasteboard { pasteboard in
            pasteboard.clearContents()
            pasteboard.setString("hello", forType: .string)
            #expect(SystemClipboard(pasteboard: pasteboard).read() == .text("hello"))
        }
    }

    @Test func concealedStringIsSkipped() {
        withPasteboard { pasteboard in
            pasteboard.clearContents()
            pasteboard.setString("hunter2", forType: .string)
            pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            #expect(SystemClipboard(pasteboard: pasteboard).read() == nil)
        }
    }

    @Test func fileURLPlusStringReadsAsFiles() {
        withPasteboard { pasteboard in
            let item = NSPasteboardItem()
            item.setString(URL(fileURLWithPath: "/tmp/a.txt").absoluteString, forType: .fileURL)
            item.setString("a.txt", forType: .string)
            pasteboard.clearContents()
            pasteboard.writeObjects([item])
            #expect(SystemClipboard(pasteboard: pasteboard).read() == .files(["/tmp/a.txt"]))
        }
    }

    @Test func pngOnlyReadsAsImage() {
        withPasteboard { pasteboard in
            pasteboard.clearContents()
            pasteboard.setData(ClipFixture.png(width: 5, height: 4), forType: .png)
            guard case .image(let png, let width, let height)? = SystemClipboard(pasteboard: pasteboard).read() else {
                Issue.record("expected an image")
                return
            }
            #expect(width == 5)
            #expect(height == 4)
            #expect(NSBitmapImageRep(data: png)?.pixelsWide == 5)
        }
    }

    @Test func performerCopyIsMarkedOwnWrite() {
        withPasteboard { pasteboard in
            SystemActionPerformer(pasteboard: pasteboard).perform(.copyText("42"))
            #expect(pasteboard.string(forType: .string) == "42")
            #expect(SystemClipboard(pasteboard: pasteboard).read() == nil)
        }
    }
}
