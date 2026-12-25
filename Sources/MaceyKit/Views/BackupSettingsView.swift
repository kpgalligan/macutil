import AppKit
import MaceyCore
import SwiftUI
import UniformTypeIdentifiers

struct BackupSettingsView: View {
    let model: SettingsModel

    static let webWarning = "With no earlier result, pressing Return on unmatched input sends it to Google."

    var body: some View {
        Section("Launcher backup") {
            Text("Includes aliases, favorites, fallbacks, hidden results, Quicklinks and shortcuts. Plaintext files can contain private paths and tokens in links. Use Snippets for separate transfers.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Export JSON…") {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.json]
                    panel.nameFieldStringValue = "Launcher.json"
                    if panel.runModal() == .OK, let url = panel.url { model.exportBackup(to: url) }
                }
                Button("Review Backup…") {
                    model.cancelBackupRestore()
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url { model.previewBackup(from: url) }
                }
            }
            if let notice = model.backupNotice { Text(notice).font(.callout) }
        }
        .sheet(isPresented: Binding(
            get: { model.pendingBackup != nil },
            set: { if !$0 && model.pendingBackup != nil { model.cancelBackupRestore() } }
        )) {
            if let backup = model.pendingBackup {
                review(backup)
            }
        }
    }

    private func title(_ id: String) -> String {
        guard let action = model.hotKeys.action(id: id) else { return id }
        guard id.hasPrefix("app:") else { return action.title }
        return "\(action.title) (\(id.dropFirst(4)))"
    }

    private func unavailable(_ backup: ConfigurationBackup) -> [String] {
        let ids = backup.aliases.map(\.id) + backup.favorites + backup.hiddenResultIDs
            + backup.hotKeys.map(\.id) + backup.removedHotKeys
        return Set(ids.filter { $0.hasPrefix("app:") && model.hotKeys.action(id: $0) == nil }).sorted()
    }

    private func review(_ backup: ConfigurationBackup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Replace launcher settings?").font(.title2)
            Text("Restore only trusted files. This replaces your launcher preferences and all shortcut overrides. Unspecified shortcuts revert to inheritance.")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    Text("\(backup.aliases.count) aliases, \(backup.favorites.count) favorites, \(backup.hiddenResultIDs.count) hidden results, \(backup.quicklinks.count) Quicklinks")
                    Text("Fallbacks").font(.headline)
                    Text(model.pendingFallbacks.map(\.title).joined(separator: " → "))
                    if model.pendingWebSearchFirst {
                        Text(Self.webWarning).foregroundStyle(.orange)
                    }
                    Text("Quicklinks").font(.headline)
                    ForEach(backup.quicklinks) { link in
                        Text(link.name + (link.alias.map { " (\($0))" } ?? ""))
                        Text(link.destination).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Text("Global shortcuts").font(.headline)
                    Text("Shortcuts can run system commands, including Sleep Mac, or move windows. The current default layout shortcut setting applies.")
                    ForEach(backup.hotKeys, id: \.id) { key in
                        let label = HotKey(keyCode: key.keyCode, modifiers: .init(rawValue: key.modifiers),
                                           keyLabel: key.keyLabel).label
                        Text("\(title(key.id)) — \(label) (code \(key.keyCode))")
                    }
                    ForEach(backup.removedHotKeys, id: \.self) { id in
                        Text("\(title(id)) — Removed")
                    }
                    let missing = unavailable(backup)
                    if !missing.isEmpty {
                        Text("Unavailable apps").font(.headline)
                        Text("Their shortcuts stay reserved until the apps are indexed.")
                        ForEach(missing, id: \.self) { id in Text(String(id.dropFirst(4))) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.cancelBackupRestore() }.keyboardShortcut(.cancelAction)
                Button("Restore", role: .destructive) { model.confirmBackupRestore() }
            }
        }
        .padding(20)
        .frame(width: 480, height: 500)
    }
}
