import Foundation
import MaceyCore
import Testing

struct RootSearchTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let apps = [
        AppEntry(name: "Calendar", url: URL(fileURLWithPath: "/Applications/Calendar.app")),
        AppEntry(name: "Notes", url: URL(fileURLWithPath: "/System/Applications/Notes.app")),
        AppEntry(name: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app")),
        AppEntry(name: "Terminal", url: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")),
        AppEntry(name: "TextEdit", url: URL(fileURLWithPath: "/System/Applications/TextEdit.app")),
    ]
    let files = [
        FileEntry(name: "zzqx notes.md", url: URL(fileURLWithPath: "/Users/me/Documents/zzqx notes.md")),
        FileEntry(name: "zzqx.txt", url: URL(fileURLWithPath: "/Users/me/zzqx.txt")),
    ]

    private func search(usage: UsageHistory = UsageHistory()) -> RootSearch {
        RootSearch(apps: apps, commands: CommandCatalog.phase1, usage: usage)
    }

    private func sections(_ content: RootContent) -> [ResultSection] {
        if case .sections(let sections) = content { return sections }
        Issue.record("expected sections, got \(content)")
        return []
    }

    @Test func preferredOnlyReordersMatchesBehindAliases() {
        let id = SearchResult.app(apps[4]).id
        let prefs = LauncherPreferences(aliasOverrides: [SearchResult.app(apps[0]).id: "te"])
        let root = RootSearch(apps: apps, commands: CommandCatalog.all, usage: .init(), preferences: prefs)
        let results = sections(root.content(for: "te", files: files, now: now, preferredID: id)).flatMap(\.results)
        #expect(results.prefix(3).map(\.title) == ["Calendar", "TextEdit", "Terminal"])
        #expect(results.last?.kind == .file)
        let unmatched = sections(root.content(for: "zzqx", files: [], now: now, preferredID: id))
        #expect(!unmatched.flatMap(\.results).contains { $0.id == id })
    }

    @Test func hiddenAppsAndCommandsLeaveAliasesFavoritesAndSuggestions() {
        let id = SearchResult.app(apps[4]).id
        let command = CommandCatalog.askAI.id
        var usage = UsageHistory()
        usage.record(id: id, at: now)
        let prefs = LauncherPreferences(aliasOverrides: [id: "ed"], favorites: [id, command], hiddenResultIDs: [id, command])
        let root = RootSearch(apps: apps, commands: CommandCatalog.all, usage: usage, preferences: prefs)
        for query in ["", "te", "ed", "ai", "zzqx"] {
            let rows = sections(root.content(for: query, files: [], now: now, preferredID: id)).flatMap(\.results)
            #expect(!rows.contains { $0.id == id || $0.id == command })
        }
        #expect(root.content(for: "2+2", files: [], now: now, preferredID: id) == .calculator(expression: "2+2", result: "4"))
        #expect(sections(root.content(for: "https://example.com", files: [], now: now, preferredID: id)).first?.results.first?.id == "direct-url")
    }

    @Test func emptyQueryShowsFirstAppsAndListedCommands() {
        let result = sections(search().content(for: "  ", files: [], now: now))
        #expect(result.map(\.title) == ["Suggestions", "Commands"])
        #expect(result[0].results.map(\.title) == ["Calendar", "Notes", "Safari", "Terminal"])
        #expect(result[1].results.map(\.id) == ["macey.file-search"])
        #expect(result[1].results[0].alias == "f")
        #expect(result[1].results[0].actions.map(\.title) == ["Open Command", "Set Hotkey\u{2026}"])
    }

    @Test func emptyQuerySuggestsRecentIndexedApps() {
        var usage = UsageHistory()
        usage.record(id: "app:/Applications/Gone.app", at: now)
        usage.record(id: "app:/System/Applications/TextEdit.app", at: now.addingTimeInterval(-10))
        usage.record(id: "app:/Applications/Safari.app", at: now.addingTimeInterval(-20))
        let result = sections(search(usage: usage).content(for: "", files: [], now: now))
        #expect(result[0].title == "Suggestions")
        #expect(result[0].results.map(\.title) == ["TextEdit", "Safari"])
    }

    @Test func calculatorQuery() {
        #expect(search().content(for: " 2+2 ", files: files, now: now) == .calculator(expression: "2+2", result: "4"))
    }

    @Test func completeCalculationsEclipseFiles() {
        let search = search()
        for (expression, result) in [
            ("15% of 240", "36"), ("sqrt(81)", "9"), ("8 km in miles", "4.97097 mi"),
            ("now in UTC", "2027-01-15 08:00 UTC"),
        ] {
            let query = "  " + expression + " "
            #expect(search.content(for: query, files: files, now: now) == .calculator(expression: expression, result: result))
            #expect(!search.shouldSearchFiles(for: query, now: now))
            #expect(!search.shouldSearchFiles(for: query))
        }
        for query in ["15% of", "sqrt(81", "8 km in", "now in PST", "2^"] {
            #expect(search.shouldSearchFiles(for: query, now: now))
            let results = sections(search.content(for: query, files: files, now: now))
            #expect(results.flatMap(\.results).contains { $0.kind == .file })
        }
    }

    @Test func templateAndExplicitDestinationsTakePriority() {
        let link = Quicklink(name: "Search", destination: "https://example.org/?q={query}", alias: "now")
        let preferences = LauncherPreferences(quicklinks: [link])
        let search = RootSearch(apps: apps, commands: CommandCatalog.all, usage: UsageHistory(), preferences: preferences)
        let rows = sections(search.content(for: "now in UTC", files: files, now: now))
        #expect(rows.flatMap(\.results).map(\.id) == [link.resultID])
        #expect(!search.shouldSearchFiles(for: "now in UTC", now: now))
        let path = sections(search.content(for: "/tmp/8 km in miles", files: files, now: now))
        #expect(path.first?.title == "Path")
        let web = sections(search.content(for: "https://example.org/2%5E3", files: files, now: now))
        #expect(web.flatMap(\.results).map(\.id) == ["direct-url"])
    }

    @Test func systemCommandsSupportFavoritesAndAliases() {
        let id = "macey.system.lock-screen"
        let preferences = LauncherPreferences(aliasOverrides: [id: "lock"], favorites: [id], fallbackOrder: [id])
        let search = RootSearch(apps: apps, commands: CommandCatalog.all, usage: UsageHistory(), preferences: preferences)
        for query in ["", "LOCK"] {
            let rows = sections(search.content(for: query, files: [], now: now))
            #expect(rows.first?.results.first?.id == id)
            #expect(rows.first?.results.first?.actions.first?.effect == .system(.lockScreen))
        }
        let fallback = sections(search.content(for: "zzqx", files: [], now: now))
        #expect(!fallback.flatMap(\.results).contains { $0.id == id })
    }

    @Test func aliasMatchComesFirst() {
        let result = sections(search().content(for: "F", files: [], now: now))
        #expect(result.first?.title == "Results")
        #expect(result.first?.results.first?.id == "macey.file-search")
        #expect(result.count == 1)
    }

    @Test func appResultsCarryIdsAndActions() throws {
        let result = sections(search().content(for: "saf", files: [], now: now))
        let first = try #require(result.first?.results.first)
        #expect(first.id == "app:/Applications/Safari.app")
        #expect(first.kind == .app)
        #expect(first.actions.map(\.title) == ["Open Application", "Reveal in Finder", "Copy Path", "Set Hotkey…"])
        #expect(first.actions.map(\.effect) == [
            .open(URL(fileURLWithPath: "/Applications/Safari.app")),
            .revealInFinder(URL(fileURLWithPath: "/Applications/Safari.app")),
            .copyText("/Applications/Safari.app"),
            .configureHotKey("app:/Applications/Safari.app"),
        ])
    }

    @Test func usageBoostReordersEqualMatches() {
        var usage = UsageHistory()
        usage.record(id: "app:/System/Applications/TextEdit.app", at: now)
        let plain = sections(search().content(for: "te", files: [], now: now))
        let boosted = sections(search(usage: usage).content(for: "te", files: [], now: now))
        #expect(plain[0].results.first?.title == "Terminal")
        #expect(boosted[0].results.first?.title == "TextEdit")
    }

    @Test func appMatchWithFilesHasNoFallback() {
        let result = sections(search().content(for: "notes", files: files, now: now))
        #expect(result.map(\.title) == ["Results"])
        #expect(result[0].results.map(\.kind) == [.app, .file, .file])
        #expect(result[0].results.first?.title == "Notes")
    }

    @Test func noMatchWithFilesShowsFilesThenFallback() {
        let result = sections(search().content(for: " zzqx ", files: files, now: now))
        #expect(result.map(\.title) == ["Results", "Use \"zzqx\" with"])
        #expect(result[0].results.map(\.id) == files.map { "file:\($0.url.path)" })
        #expect(result[0].results.map(\.kind) == [.file, .file])
        #expect(result[0].results[0].subtitle.hasSuffix("/Documents"))
        #expect(result[1].results.map(\.id) == ["macey.file-search", "macey.web-search"])
    }

    @Test func noMatchWithoutFilesShowsOnlyFallback() throws {
        let result = sections(search().content(for: "zz qx&", files: [], now: now))
        #expect(result.map(\.title) == ["Use \"zz qx&\" with"])
        let rows = result[0].results
        #expect(rows.map(\.title) == ["Search Files", "Search the Web"])
        #expect(rows.allSatisfy { $0.subtitle == "zz qx&" })
        #expect(rows[0].actions.map(\.title) == ["Search Files"])
        #expect(rows[0].actions[0].effect == .pushScreen(.fileSearch, query: "zz qx&"))
        #expect(rows[1].actions.map(\.title) == ["Search the Web"])
        #expect(rows[1].actions[0].effect == .open(try #require(URL(string: "https://www.google.com/search?q=zz%20qx%26"))))
    }

    @Test func resultsCapAtFifty() {
        let many = (0..<80).map { AppEntry(name: "App \($0)", url: URL(fileURLWithPath: "/Applications/App \($0).app")) }
        let search = RootSearch(apps: many, commands: CommandCatalog.phase1, usage: UsageHistory())
        let result = sections(search.content(for: "app", files: [], now: now))
        #expect(result[0].results.count == 50)
    }
}

extension RootSearchTests {
    @Test func favoritesAliasesAndFallbackOrder() {
        let appID = SearchResult.app(apps[2]).id
        let link = Quicklink(name: "Work", destination: "/tmp/My Projects", alias: "pj")
        let settings = LauncherPreferences(
            aliasOverrides: [appID: "te", "macey.file-search": ""],
            favorites: [link.resultID, "missing", appID, appID, "macey.file-search"],
            fallbackOrder: ["invalid", "macey.web-search", "macey.web-search"],
            quicklinks: [link]
        )
        var usage = UsageHistory()
        for _ in 0..<50 { usage.record(id: SearchResult.app(apps[4]).id, at: now) }
        let search = RootSearch(apps: apps, commands: CommandCatalog.phase1, usage: usage, preferences: settings)
        let empty = sections(search.content(for: "", files: [], now: now))
        #expect(empty.map(\.title) == ["Favorites", "Suggestions"])
        #expect(empty.first?.results.map(\.title) == ["Work", "Safari", "Search Files"])
        #expect(empty.first?.results.last?.alias == nil)
        #expect(empty.last?.results.contains { $0.id == appID } == false)
        let exact = sections(search.content(for: "TE", files: files, now: now))
        #expect(exact.first?.results.first?.id == appID)
        let unmatched = sections(search.content(for: "zzqx", files: [], now: now))
        #expect(unmatched.first?.results.map(\.id) == ["macey.web-search", "macey.file-search"])
        let local = sections(search.content(for: "pj", files: [], now: now))
        #expect(local.first?.results.first?.actions.map(\.title) == ["Open File", "Reveal in Finder", "Copy Path", "Preview"])
        #expect(local.first?.results.first?.actions.last?.effect == .previewFile(URL(fileURLWithPath: "/tmp/My Projects")))
    }

    @Test func webAndLocalLookupPolicy() {
        let search = search()
        for query in ["https://example.com", "example.com/notes", "example.com:443", "example.com?q=test", "example.com#x"] {
            #expect(!search.shouldSearchFiles(for: query))
            let matches = sections(search.content(for: query, files: files, now: now))
            #expect(matches.flatMap(\.results).map(\.id) == ["direct-url"])
        }
        #expect(search.shouldSearchFiles(for: "example.com"))
        let domain = sections(search.content(for: "example.com", files: [], now: now))
        #expect(domain.first?.results.first?.title == "https://example.com")
        #expect(domain.last?.results.first?.id == "macey.file-search")
        #expect(search.shouldSearchFiles(for: "~"))
        #expect(search.shouldSearchFiles(for: "/"))
        #expect(sections(search.content(for: "/tmp/missing", files: [], now: now)).isEmpty)
    }
}
