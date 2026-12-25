import Foundation
import MaceyCore
import Testing

struct QuicklinkTests {
    let template = Quicklink(name: "Documentation", destination: "https://example.com/?q={query}&lang=en", alias: "docs")

    @Test func webURLsAndPaths() {
        #expect(LauncherDestination.webURL("example.com:443/a%20b?q=c#d")?.absoluteString == "https://example.com:443/a%20b?q=c#d")
        #expect(LauncherDestination.webURL("http://localhost:8080")?.absoluteString == "http://localhost:8080")
        for text in ["~", "~/Downloads", "/", "/tmp/a b"] { #expect(LauncherDestination.isPath(text)) }
        for text in ["~user", "./a", "example.com/a", "file:///tmp"] { #expect(!LauncherDestination.isPath(text)) }
    }

    @Test func rejectAmbiguousAndMalformedURLs() {
        for text in ["example", "ftp://example.com", "mailto:abc@example.org", "example.com:bad",
                     "user@example.com", "https://:pass@example.com", "example.com:", "example.com:99999", "example.com:999999999999999999999", "example.com:0",
                     "example..com", "-example.com", "example.c0m", "https://", "https:///foo",
                     "https://example.com/a b", "https://example.com/a\\b", "https://example.com/\n",
                     "javascript:alert(1)", "file:///tmp", "https://999.2.2.2", "https://a.com/%zz"] {
            #expect(LauncherDestination.webURL(text) == nil, "\(text)")
        }
    }

    @Test func singleEncodedValue() {
        #expect(template.url(argument: nil) == nil)
        #expect(template.url(argument: " \t ") == nil)
        #expect(template.url(argument: " A&B +雪%20 ")?.absoluteString ==
            "https://example.com/?q=A%26B%20%2B%E9%9B%AA%2520&lang=en")
    }

    @Test func templatesRequireFixedAuthorityAndOneParameterValue() {
        for text in ["https://{query}.com", "https://example.com/{query}", "/tmp/{query}",
                     "https://example.com/?{query}=foo", "https://example.com/?q=hi#{query}",
                     "https://example.com/?q={query}&b={query}", "https://example.com/?q={other}",
                     "https://example.com/?q={query}&b={other}", "https://bad host/?q={query}"] {
            let link = Quicklink(name: "Docs", destination: text, alias: "docs")
            #expect(link.url(argument: "hello") == nil, "\(text)")
        }
        #expect(Quicklink(name: "Search", destination: template.destination).url(argument: "hello") == nil)
    }

    @Test func titleAndAliasRequireTermsBeforeOpening() {
        let search = RootSearch(apps: [], commands: CommandCatalog.all, usage: .init(),
                                preferences: .init(quicklinks: [template]))
        for term in ["Documentation", "docs", "docs "] {
            guard case .sections(let rows) = search.content(for: term, files: [], now: Date()) else {
                Issue.record("Expected a Quicklink")
                return
            }
            #expect(rows.first?.results.first?.actions.map(\.effect) == [.enterQuery("docs ")])
        }
        let query = "DOCS  A&B "
        #expect(!search.shouldSearchFiles(for: query))
        guard case .sections(let rows) = search.content(for: query, files: [], now: Date()) else {
            Issue.record("Expected a Quicklink search")
            return
        }
        #expect(rows.flatMap(\.results).map(\.id) == [template.resultID])
        #expect(rows.first?.results.first?.actions.map(\.title) == ["Open URL", "Copy URL"])
        #expect(rows.first?.results.first?.actions.first?.effect == .open(URL(string: "https://example.com/?q=A%26B&lang=en")!))
    }
}
