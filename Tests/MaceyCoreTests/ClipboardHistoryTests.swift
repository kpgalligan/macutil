import Foundation
import MaceyCore
import Testing

struct ClipboardHistoryTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    let calendar = ClipboardHistoryTests.calendar
    /// 15 Jan 2027 08:00 UTC.
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let day: TimeInterval = 86_400

    private func text(_ text: String, at date: Date, app: String? = nil, kind: ClipKind = .text, pinned: Bool = false) -> ClipItem {
        ClipItem(kind: kind, text: text, sourceApp: app, copiedAt: date, pinned: pinned)
    }

    @Test func elapsedRetention() {
        var history = ClipboardHistory()
        let pinned = text("pinned", at: now - day * 100, pinned: true)
        let exact = text("exact", at: now - day)
        let future = text("future", at: now + 1)
        let recent = text("recent", at: now - day + 0.5)
        for item in [pinned, exact, recent, future] { history.insert(item) }
        #expect(history.removeExpired(retention: .noAgeLimit, now: now).isEmpty)
        #expect(history.removeExpired(retention: .oneDay, now: now) == [exact])
        #expect(history.items == [future, recent, pinned])
        for kind in ClipKind.allCases {
            let item = text("  body  ", at: now, kind: kind)
            #expect(item.snippetText == (kind == .file || kind == .image ? nil : item.text))
        }
        #expect(text(" \n", at: now).snippetText == nil)
    }

    // MARK: Classifier

    @Test func classifierCases() {
        #expect(ClipClassifier.kind(of: "#E8A33D", sourceBundleID: nil) == .color)
        #expect(ClipClassifier.kind(of: "#fff", sourceBundleID: nil) == .color)
        #expect(ClipClassifier.colorHex("#fff") == "#FFFFFF")
        #expect(ClipClassifier.kind(of: "E8A33D", sourceBundleID: nil) == .text)
        #expect(ClipClassifier.kind(of: "https://developer.apple.com/documentation/appkit/nspanel", sourceBundleID: nil) == .link)
        #expect(ClipClassifier.kind(of: "see https://a.b", sourceBundleID: nil) == .text)

        let snippet = "let panel = NSPanel(\n  contentRect: frame,\n  styleMask: [.nonactivatingPanel],\n  backing: .buffered,\n  defer: false\n)"
        #expect(ClipClassifier.kind(of: snippet, sourceBundleID: nil) == .code)

        let rebase = "git rebase --onto main a b"
        #expect(ClipClassifier.kind(of: rebase, sourceBundleID: "com.apple.Terminal") == .code)
        #expect(ClipClassifier.kind(of: rebase, sourceBundleID: nil) == .text)

        let mail = "Thanks for the update. I will review the draft and reply by Friday.\n\nBest,\nSam"
        #expect(ClipClassifier.kind(of: mail, sourceBundleID: "com.apple.mail") == .text)
    }

    // MARK: Insert

    @Test func insertPutsNewestFirst() {
        var history = ClipboardHistory()
        history.insert(text("a", at: now))
        history.insert(text("b", at: now))
        #expect(history.items.map(\.text) == ["b", "a"])
    }

    @Test func duplicateKeepsIDAndPin() {
        var history = ClipboardHistory()
        let first = text("a", at: now - 100)
        history.insert(first)
        history.insert(text("b", at: now - 50))
        history.setPinned(true, id: first.id)

        let again = text("a", at: now)
        history.insert(again)

        #expect(history.items.count == 2)
        #expect(history.items[0].id == first.id)
        #expect(history.items[0].pinned)
        #expect(history.items[0].copiedAt == now)
    }

    @Test func evictsOldestUnpinnedBeyondLimit() {
        var history = ClipboardHistory()
        let pinned = text("pinned", at: now - 10_000, pinned: true)
        history.insert(pinned)
        var evicted: [ClipItem] = []
        for index in 0...ClipboardHistory.unpinnedLimit {
            evicted += history.insert(text("item \(index)", at: now + Double(index)))
        }
        #expect(evicted.map(\.text) == ["item 0"])
        #expect(history.items.count == ClipboardHistory.unpinnedLimit + 1)
        #expect(history.items.contains { $0.id == pinned.id })
        #expect(history.items.filter { !$0.pinned }.count == ClipboardHistory.unpinnedLimit)
    }

    // MARK: Sections

    private func sampleHistory() -> ClipboardHistory {
        var history = ClipboardHistory()
        history.insert(text("old note", at: now - 3 * day, app: "Notes"))
        history.insert(text("let x = 1;\nlet y = 2;", at: now - day, app: "Xcode", kind: .code))
        history.insert(text("https://a.example", at: now - 60, app: "Safari", kind: .link))
        history.insert(text("pinned text", at: now - 120, app: "Mail", pinned: true))
        return history
    }

    @Test func sectionsGroupByPinnedAndDay() {
        let sections = sampleHistory().sections(query: "", filter: .all, now: now, calendar: calendar)
        #expect(sections.map(\.title) == ["Pinned", "Today", "Yesterday", "Earlier"])
        #expect(sections.map { $0.items.map(\.text) } == [
            ["pinned text"], ["https://a.example"], ["let x = 1;\nlet y = 2;"], ["old note"],
        ])
    }

    @Test func textFilterKeepsTextAndCode() {
        let sections = sampleHistory().sections(query: "", filter: .text, now: now, calendar: calendar)
        #expect(sections.map(\.title) == ["Pinned", "Yesterday", "Earlier"])
        #expect(sections.flatMap(\.items).map(\.kind) == [.text, .code, .text])
    }

    @Test func queryMatchesTextAppAndLabel() {
        let history = sampleHistory()
        let byText = history.sections(query: "  OLD ", filter: .all, now: now, calendar: calendar)
        #expect(byText.flatMap(\.items).map(\.text) == ["old note"])
        #expect(byText.map(\.title) == ["Earlier"])

        let byApp = history.sections(query: "safari", filter: .all, now: now, calendar: calendar)
        #expect(byApp.flatMap(\.items).map(\.text) == ["https://a.example"])

        let byLabel = history.sections(query: "code", filter: .all, now: now, calendar: calendar)
        #expect(byLabel.flatMap(\.items).map(\.kind) == [.code])

        #expect(history.sections(query: "zzqx", filter: .all, now: now, calendar: calendar).isEmpty)
    }

    // MARK: Display strings

    @Test func rowTitles() {
        #expect(text("  a\n\n  b\t c ", at: now).rowTitle == "a b c")
        #expect(text(String(repeating: "x", count: 300), at: now).rowTitle.count == 120)

        let home = NSHomeDirectory()
        let files = ClipItem(kind: .file, text: "\(home)/Documents/Roadmap.md\n/tmp/b.txt\n/tmp/c.txt", copiedAt: now)
        #expect(files.rowTitle == "~/Documents/Roadmap.md and 2 more")
        #expect(files.filePaths.count == 3)
        let one = ClipItem(kind: .file, text: "/tmp/b.txt", copiedAt: now)
        #expect(one.rowTitle == "/tmp/b.txt")

        let image = ClipItem(kind: .image, text: "", imageFile: "x.png", pixelWidth: 1440, pixelHeight: 900, copiedAt: now)
        #expect(image.rowTitle == "Image 1440 x 900")
    }

    @Test func timeAndColorLabels() {
        #expect(text("a", at: now + 9 * 60).timeLabel(calendar: calendar) == "08:09")
        let color = text("#E8A33D", at: now, kind: .color)
        #expect(color.colorHex == "#E8A33D")
        #expect(color.rgbLabel == "rgb(232, 163, 61)")
        #expect(text("#E8A33D", at: now).rgbLabel == nil)
    }

    @Test func detailsForTextItem() {
        let item = text("hello", at: now - 3 * day, app: "Notes")
        #expect(item.details(now: now, calendar: calendar) == [
            ClipDetail(label: "Source app", value: "Notes"),
            ClipDetail(label: "Copied at", value: "12 Jan 2027, 08:00"),
            ClipDetail(label: "Type", value: "Text"),
            ClipDetail(label: "Characters", value: "5"),
        ])
        #expect(text("a", at: now - 60).details(now: now, calendar: calendar)[1].value == "Today, 07:59")
        #expect(text("a", at: now - day).details(now: now, calendar: calendar)[1].value == "Yesterday, 08:00")
    }

    @Test func detailsForImageItem() {
        let item = ClipItem(kind: .image, text: "", imageFile: "x.png", pixelWidth: 1440, pixelHeight: 900, copiedAt: now)
        #expect(item.details(now: now, calendar: calendar) == [
            ClipDetail(label: "Source app", value: "Unknown"),
            ClipDetail(label: "Copied at", value: "Today, 08:00"),
            ClipDetail(label: "Type", value: "Image"),
            ClipDetail(label: "Dimensions", value: "1440 x 900"),
        ])
    }

    @Test func codableRoundTrip() throws {
        var history = sampleHistory()
        history.insert(ClipItem(kind: .image, text: "", imageFile: "x.png", pixelWidth: 2, pixelHeight: 3, copiedAt: now))
        let data = try JSONEncoder().encode(history)
        let decoded = try JSONDecoder().decode(ClipboardHistory.self, from: data)
        #expect(decoded == history)
    }

    // MARK: Catalog

    private func sections(_ content: RootContent) -> [ResultSection] {
        if case .sections(let sections) = content { return sections }
        Issue.record("expected sections, got \(content)")
        return []
    }

    @Test func aliasCBPutsClipboardHistoryFirst() {
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: UsageHistory())
        let result = sections(search.content(for: "cb", files: [], now: now))
        #expect(result.first?.results.first?.id == "macey.clipboard-history")

        let fallbacks = sections(search.content(for: "zzqx", files: [], now: now)).last
        #expect(fallbacks?.results.contains { $0.id == "macey.clipboard-history" } == false)
    }
}
