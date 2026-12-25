import Foundation

public struct SnippetImportRow: Identifiable, Sendable {
    public var snippet: Snippet
    public var included: Bool
    public var id: UUID { snippet.id }

    public init(snippet: Snippet, included: Bool = true) {
        self.snippet = snippet
        self.included = included
    }
}

public struct SnippetImportReview: Sendable {
    public let problems: [UUID: String]
    public let merged: SnippetLibrary?
}

public enum SnippetTransfer {
    private struct Record: Codable {
        let name: String
        let text: String
        let keyword: String?
        let folder: String?
    }

    public static func decode(_ data: Data, at date: Date) throws -> [SnippetImportRow] {
        guard String(data: data, encoding: .utf8) != nil else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        let records = try JSONDecoder().decode([Record].self, from: data)
        return records.map { record in
            let snippet = Snippet(
                name: record.name,
                keyword: record.keyword ?? "",
                folder: record.folder ?? Snippet.defaultFolder,
                body: record.text,
                modifiedAt: date
            )
            return SnippetImportRow(snippet: snippet.normalized())
        }
    }

    public static func review(_ rows: [SnippetImportRow], against library: SnippetLibrary) -> SnippetImportReview {
        var candidate = library
        var problems: [UUID: String] = [:]
        for row in rows where row.included {
            let snippet = row.snippet.normalized()
            if candidate.snippet(id: snippet.id) != nil {
                problems[row.id] = "This snippet ID is already in use."
            } else if snippet.name.isEmpty {
                problems[row.id] = "Give the snippet a name."
            } else if snippet.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems[row.id] = "Add the text this snippet inserts."
            } else if let problem = candidate.keywordProblem(snippet.keyword, excluding: nil) {
                problems[row.id] = problem
            } else {
                candidate.upsert(snippet)
            }
        }
        let valid = problems.isEmpty && candidate.snippets.count > library.snippets.count
        return SnippetImportReview(problems: problems, merged: valid ? candidate : nil)
    }

    public static func encode(_ library: SnippetLibrary) throws -> Data {
        let records = library.snippets.map { snippet in
            Record(
                name: snippet.name,
                text: snippet.body,
                keyword: snippet.keyword.isEmpty ? nil : snippet.keyword,
                folder: snippet.folder
            )
        }
        return try JSONEncoder().encode(records)
    }
}
