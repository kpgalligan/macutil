import MaceyCore
import SwiftUI

/// The Settings window's form: hotkeys, features and Ask AI.
struct SettingsView: View {
    let model: SettingsModel
    @State private var newKey = ""

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Hotkeys") {
                ForEach(HotKeyAction.allCases, id: \.self) { action in
                    hotKeyRow(action)
                }
                Toggle(isOn: $model.windowHotKeysEnabled) {
                    Text("Window layout hotkeys")
                    Text("Ctrl Opt with arrows and letters. The list is in Window Management.")
                }
            }
            Section("Features") {
                Toggle("Clipboard History", isOn: $model.clipboardEnabled)
                Toggle("Snippet keyword expansion", isOn: $model.snippetExpansionEnabled)
                if let notice = model.accessibilityNotice {
                    HStack {
                        caption(notice)
                        Spacer(minLength: 12)
                        Button("Allow") { model.requestAccessibility() }
                    }
                }
            }
            Section("Ask AI") {
                Picker("Model", selection: $model.selectedModelID) {
                    ForEach(AIModelCatalog.all, id: \.id) { item in
                        Text(item.name).tag(item.id)
                    }
                }
                apiKeyRow
                if let notice = model.keyNotice {
                    caption(notice)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: Theme.settingsWidth)
        .fixedSize(horizontal: false, vertical: true)
        .tint(Theme.accent)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    private func hotKeyRow(_ action: HotKeyAction) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(action.title)
                Spacer(minLength: 12)
                if !model.hotKeys.isDefault(action) {
                    Button("Restore Default") { model.restoreDefault(action) }
                }
                HotKeyRecorder(
                    label: model.hotKeys.hotKey(for: action)?.label,
                    isRecording: model.recording == action,
                    onBegin: { model.beginRecording(action) },
                    onRecord: { model.finishRecording($0) },
                    onCancel: { model.cancelRecording(action) },
                    onClear: { model.clearHotKey(action) }
                )
                .fixedSize()
                .accessibilityLabel("\(action.title) hotkey")
            }
            if let notice = model.hotKeyNotice(for: action) {
                caption(notice)
            }
        }
    }

    @ViewBuilder
    private var apiKeyRow: some View {
        if model.hasAPIKey {
            LabeledContent("API Key") {
                HStack {
                    Text("Saved in Keychain")
                    Button("Remove") { model.removeAPIKey() }
                }
            }
        } else {
            HStack {
                SecureField("API Key", text: $newKey, prompt: Text("Paste an Anthropic API key"))
                    .onSubmit(saveKey)
                Button("Save", action: saveKey)
                    .disabled(newKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func saveKey() {
        model.saveAPIKey(newKey)
        if model.hasAPIKey {
            newKey = ""
        }
    }
}
