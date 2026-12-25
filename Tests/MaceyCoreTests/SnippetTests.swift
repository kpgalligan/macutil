import Foundation
import MaceyCore
import Testing

struct SnippetTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    let calendar = SnippetTests.calendar
    /// 15 Jan 2027 08:00 UTC.
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func snippet(
        _ name: String,
        keyword: String = "",
        folder: String = "General",
        body: String = "text",
        at date: Date? = nil
    ) -> Snippet {
        Snippet(name: name, keyword: keyword, folder: folder, body: body, modifiedAt: date ?? now)
    }

    private func library(_ snippets: [Snippet]) -> SnippetLibrary {
        var library = SnippetLibrary()
        for snippet in snippets {
            library.upsert(snippet)
        }
        return library
    }

    @Test func unresolvedLiteralForms() {
        let body = """
        {date} {cursor} {clipboard} {Date} {{time}} {argument name="client"}
        {date format="yyyy"} {time} { } {} {1} {unfinished
        } {outer {date}} {abc
        xyz}
        """
        #expect(SnippetTemplate.unresolvedPlaceholders(in: body) == [
            "{Date}", "{time}", #"{argument name="client"}"#, #"{date format="yyyy"}"#
        ])
    }

    @Test func portableJSON() throws {
        let data = Data(#"[{"name":" Hi ","text":" a\r\nb ","keyword":" ;hi ","folder":" Work ","id":3},{"name":"B","text":"b","folder":null,"keyword":null}]"#.utf8)
        let rows = try SnippetTransfer.decode(data, at: now)
        #expect(rows.allSatisfy { $0.included && $0.snippet.modifiedAt == now })
        #expect(rows[0].snippet.name == "Hi")
        #expect(rows[0].snippet.body == " a\nb ")
        #expect(rows[0].snippet.keyword == ";hi")
        #expect(rows[0].snippet.folder == "Work")
        #expect(rows[1].snippet.folder == "General")
        let merged = try #require(SnippetTransfer.review(rows, against: SnippetLibrary()).merged)
        let encoded = try SnippetTransfer.encode(merged)
        let objects = try #require(JSONSerialization.jsonObject(with: encoded) as? [[String: String]])
        #expect(objects == [
            ["name": "Hi", "text": " a\nb ", "keyword": ";hi", "folder": "Work"],
            ["name": "B", "text": "b", "folder": "General"]
        ])
        let again = try SnippetTransfer.decode(encoded, at: now)
        #expect(again.map(\.id) != rows.map(\.id))
        for invalid in ["{}", "[{}]", #"[{"name":"ok","text":"body"},{"name":"bad","text":3}]"#,
                        #"[{"name":"bad","text":"body","keyword":false}]"#] {
            #expect(throws: (any Error).self) { try SnippetTransfer.decode(Data(invalid.utf8), at: now) }
        }
    }

    @Test func reviewConflictsAndRepairs() throws {
        let existing = snippet("Existing", keyword: ";ab")
        let original = library([existing])
        var rows = [
            snippet("Existing keyword", keyword: ";ab"), snippet("Overlap", keyword: ";abc"),
            snippet("Case", keyword: ";AB"), snippet("Duplicate", keyword: " ;AB "),
            snippet(" ", keyword: "aa"), snippet("Blank", body: " \n"), existing
        ].map { SnippetImportRow(snippet: $0) }
        let review = SnippetTransfer.review(rows, against: original)
        #expect(review.merged == nil)
        #expect(Set(review.problems.keys) == Set(rows.map(\.id)).subtracting([rows[2].id]))
        rows[0].snippet.keyword = " "
        rows[1].included = false
        rows[2].included = false
        rows[4].included = false
        rows[5].included = false
        rows[6].included = false
        let merged = try #require(SnippetTransfer.review(rows, against: original).merged)
        #expect(merged.snippets.map(\.keyword) == [";ab", "", ";AB"])
        #expect(SnippetTransfer.review([], against: original).merged == nil)
    }

    // MARK: Template

    @Test func partsSplitTextAndTokens() {
        #expect(SnippetTemplate.parts("console.log('{clipboard}', {cursor});") == [
            .text("console.log('"),
            .token(.clipboard),
            .text("', "),
            .token(.cursor),
            .text(");"),
        ])
    }

    @Test func otherBracesStayText() {
        #expect(SnippetTemplate.parts("{Date} and {name}") == [.text("{Date} and {name}")])
        #expect(SnippetTemplate.parts("{{date}}") == [.text("{"), .token(.date), .text("}")])
        #expect(SnippetToken.date.text == "{date}")
    }

    @Test func linesKeepBlankLines() {
        #expect(SnippetTemplate.lines("a {date}\n\nb") == [
            [.text("a "), .token(.date)],
            [],
            [.text("b")],
        ])
        #expect(SnippetTemplate.uses(.clipboard, in: "x {clipboard}"))
        #expect(!SnippetTemplate.uses(.clipboard, in: "x {Clipboard}"))
    }

    @Test func expandFillsTokensAndCountsCursorMoves() {
        let body = "Hi {cursor},\n\nThanks for the time on {date}. Notes below:\n\n{clipboard}\n\nTalk soon,\nRowan"
        let expansion = SnippetTemplate.expand(body, date: "January 15, 2027", clipboard: "abc")
        #expect(expansion.text == "Hi ,\n\nThanks for the time on January 15, 2027. Notes below:\n\nabc\n\nTalk soon,\nRowan")
        #expect(expansion.leftMoves == expansion.text.count - 3)
    }

    @Test func expandWithoutCursorHasNoMoves() {
        let expansion = SnippetTemplate.expand("Today is {date}", date: "D", clipboard: "")
        #expect(expansion == SnippetExpansion(text: "Today is D", leftMoves: 0))
    }

    @Test func secondCursorIsRemoved() {
        let expansion = SnippetTemplate.expand("a{cursor}b{cursor}c", date: "", clipboard: "")
        #expect(expansion == SnippetExpansion(text: "abc", leftMoves: 2))
    }

    @Test func clipboardValueIsNotRescanned() {
        let expansion = SnippetTemplate.expand("x{clipboard}y", date: "", clipboard: "{cursor}")
        #expect(expansion == SnippetExpansion(text: "x{cursor}y", leftMoves: 0))
    }

    @Test func dateAndModifiedLabels() {
        #expect(SnippetTemplate.dateString(now, calendar: calendar) == "January 15, 2027")
        #expect(snippet("a").modifiedLabel(calendar: calendar) == "Jan 15, 2027")
    }

    // MARK: Library

    @Test func upsertNormalizesAndReplacesByID() throws {
        var library = SnippetLibrary()
        let original = Snippet(name: "  Sig ", keyword: " ;sig ", folder: "  ", body: "a\r\nb", modifiedAt: now)
        library.upsert(original)
        let stored = try #require(library.snippet(id: original.id))
        #expect(stored.name == "Sig")
        #expect(stored.keyword == ";sig")
        #expect(stored.folder == "General")
        #expect(stored.body == "a\nb")

        var changed = stored
        changed.name = "Signature"
        library.upsert(changed)
        #expect(library.snippets.count == 1)
        #expect(library.snippet(id: original.id)?.name == "Signature")
        #expect(library.snippet(keyword: ";sig")?.id == original.id)
        #expect(library.snippet(keyword: "") == nil)

        library.upsert(snippet("Other"))
        #expect(library.keywords == [";sig"])
        #expect(library.remove(id: original.id)?.name == "Signature")
        #expect(library.remove(id: original.id) == nil)
        #expect(library.snippets.map(\.name) == ["Other"])
    }

    @Test func sectionsOrderFoldersAndNames() {
        let library = library([
            snippet("zeta", folder: "email"),
            snippet("Alpha", keyword: ";al", folder: "Code"),
            snippet("beta", folder: "email"),
            snippet("Gamma", folder: "Code"),
        ])
        let sections = library.sections(query: "")
        #expect(sections.map(\.title) == ["Code", "email"])
        #expect(sections.map { $0.items.map(\.name) } == [["Alpha", "Gamma"], ["beta", "zeta"]])

        #expect(library.sections(query: " GAM ").flatMap(\.items).map(\.name) == ["Gamma"])
        #expect(library.sections(query: ";AL").flatMap(\.items).map(\.name) == ["Alpha"])
        #expect(library.sections(query: "Mail").map(\.title) == ["email"])
        #expect(library.sections(query: "zzqx").isEmpty)
    }

    @Test func keywordProblems() {
        let sign = snippet("Sign-off", keyword: ";sign")
        let library = library([sign, snippet("Plain", keyword: "sig2")])

        #expect(library.keywordProblem("", excluding: nil) == nil)
        #expect(library.keywordProblem("  ", excluding: nil) == nil)
        #expect(library.keywordProblem("a b", excluding: nil) == "A keyword cannot contain spaces.")
        #expect(library.keywordProblem(" x ", excluding: nil) == "A keyword needs at least 2 characters.")
        #expect(
            library.keywordProblem(String(repeating: "k", count: 33), excluding: nil)
                == "A keyword can have at most 32 characters."
        )
        #expect(library.keywordProblem(String(repeating: "k", count: 32), excluding: nil) == nil)
        #expect(library.keywordProblem(";sig", excluding: nil) == "This keyword clashes with ;sign (Sign-off).")
        #expect(library.keywordProblem(";sign", excluding: nil) == "This keyword clashes with ;sign (Sign-off).")
        #expect(library.keywordProblem(";signature", excluding: nil) == "This keyword clashes with ;sign (Sign-off).")
        #expect(library.keywordProblem(";sign", excluding: sign.id) == nil)
        #expect(library.keywordProblem(";sig", excluding: sign.id) == nil)

        let short = self.library([snippet("Short", keyword: "sig")])
        #expect(short.keywordProblem(";sig", excluding: nil) == nil)
    }

    @Test func suggestedFolderIsLatestModified() {
        #expect(SnippetLibrary().suggestedFolder == "General")
        let library = library([
            snippet("a", folder: "Code", at: now - 100),
            snippet("b", folder: "Email", at: now),
            snippet("c", folder: "Personal", at: now - 50),
        ])
        #expect(library.suggestedFolder == "Email")
    }

    @Test func tintIsStableAndInPalette() {
        let palette = ["#2f6fd0", "#1f7a54", "#6b4fc4", "#a8482a", "#2a7a8c", "#8a3f9c"]
        for folder in ["General", "Email", "Code", "Personal", ""] {
            let tint = snippet("a", folder: folder).tintHex
            #expect(palette.contains(tint))
            #expect(snippet("b", folder: folder.uppercased()).tintHex == tint)
        }
    }

    @Test func libraryRoundTrips() throws {
        let library = library([snippet("a", keyword: ";a1", body: "x {date}"), snippet("b", folder: "Code")])
        let data = try JSONEncoder().encode(library)
        #expect(try JSONDecoder().decode(SnippetLibrary.self, from: data) == library)
    }

    // MARK: Matcher

    private func type(_ text: String, into matcher: inout KeywordMatcher, keywords: [String]) -> [String?] {
        text.map { matcher.handle(.text(String($0)), keywords: keywords) }
    }

    @Test func matchesOnLastCharacterAndClears() {
        var matcher = KeywordMatcher()
        let results = type(";sig", into: &matcher, keywords: [";sig"])
        #expect(results == [nil, nil, nil, ";sig"])
        #expect(matcher.handle(.text("g"), keywords: [";sig"]) == nil)
        #expect(type(";sig", into: &matcher, keywords: [";sig"]).last == ";sig")
    }

    @Test func backspaceRemovesLastCharacter() {
        var matcher = KeywordMatcher()
        _ = type(";sx", into: &matcher, keywords: [";sig"])
        #expect(matcher.handle(.backspace, keywords: [";sig"]) == nil)
        #expect(type("ig", into: &matcher, keywords: [";sig"]) == [nil, ";sig"])
    }

    @Test func boundaryResets() {
        var matcher = KeywordMatcher()
        _ = type(";s", into: &matcher, keywords: [";sig"])
        #expect(matcher.handle(.boundary, keywords: [";sig"]) == nil)
        #expect(type("ig", into: &matcher, keywords: [";sig"]) == [nil, nil])
    }

    @Test func longestKeywordWins() {
        var matcher = KeywordMatcher()
        #expect(type(";sig", into: &matcher, keywords: ["sig", ";sig"]).last == ";sig")
    }

    @Test func keepsLast32Characters() {
        let long = String(repeating: "q", count: 8) + "abcdefghijklmnopqrstuvwxyz012345"
        let keep = String(long.suffix(32))
        let tooLong = String(long.suffix(33))
        var matcher = KeywordMatcher()
        #expect(type(long, into: &matcher, keywords: [tooLong]).allSatisfy { $0 == nil })
        var second = KeywordMatcher()
        #expect(type(long, into: &second, keywords: [keep]).last == keep)
    }

    // MARK: Catalog

    private func sections(_ content: RootContent) -> [ResultSection] {
        if case .sections(let sections) = content { return sections }
        Issue.record("expected sections, got \(content)")
        return []
    }

    @Test func aliasSNPutsSnippetsFirst() {
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: UsageHistory())
        let result = sections(search.content(for: "sn", files: [], now: now))
        #expect(result.first?.results.first?.id == "macey.snippets")

        let fallbacks = sections(search.content(for: "zzqx", files: [], now: now)).last
        #expect(fallbacks?.results.contains { $0.id == "macey.snippets" } == false)
    }
}
