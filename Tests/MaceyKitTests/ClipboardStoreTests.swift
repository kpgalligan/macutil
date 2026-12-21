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
    private(set) var reads = 0
    private(set) var writes: [ClipPayload] = []

    func read() -> ClipPayload? {
        reads += 1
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
        ClipboardStore(directory: fixture.directory, defaults: fixture.defaults)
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
