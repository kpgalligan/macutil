import AppKit
import MaceyCore
import SwiftUI
import UniformTypeIdentifiers

struct SnippetSettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        let review = model.snippetReview
        VStack(alignment: .leading, spacing: 12) {
            Text("Import a JSON array of snippets with name and text. Keyword and folder are optional. Exports contain saved snippets in plain text.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Import JSON…") { openFile() }
                    .disabled(!model.snippetRows.isEmpty)
                Button("Export JSON…") { saveFile() }
                Spacer()
            }
            if let notice = model.snippetNotice {
                Text(notice).fixedSize(horizontal: false, vertical: true)
            }
            if !model.snippetRows.isEmpty {
                Text("Edit or clear conflicting keywords, or uncheck snippets to skip them.")
                    .font(.caption)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach($model.snippetRows) { $row in
                            VStack(alignment: .leading, spacing: 6) {
                                Toggle(row.snippet.name.isEmpty ? "Unnamed snippet" : row.snippet.name, isOn: $row.included)
                                    .font(.headline)
                                Text(row.snippet.folder).foregroundStyle(.secondary)
                                TextField("Keyword", text: $row.snippet.keyword)
                                    .disabled(!row.included)
                                if let problem = review.problems[row.id] {
                                    Text(problem).foregroundStyle(.red)
                                }
                                let warnings = SnippetTemplate.unresolvedPlaceholders(in: row.snippet.body)
                                if !warnings.isEmpty {
                                    Text("These placeholders stay as literal text.\n" + warnings.joined(separator: "\n"))
                                        .foregroundStyle(.orange)
                                }
                                Text(row.snippet.body)
                                    .font(.system(.body, design: .monospaced))
                                    .textSelection(.enabled)
                                Divider()
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Cancel") { model.cancelSnippetImport() }
                    Button("Import Selected") { model.confirmSnippetImport() }
                        .disabled(review.merged == nil)
                }
            } else {
                Spacer()
            }
        }
        .padding(20)
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.previewSnippets(from: url)
    }

    private func saveFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Snippets.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.exportSnippets(to: url)
    }
}
