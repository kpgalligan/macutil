import AppKit
import MaceyCore
import SwiftUI
import UniformTypeIdentifiers

/// The Settings window for features, snippet transfer and shortcuts.
struct SettingsView: View {
    let model: SettingsModel
    @State private var appNotice: String?
    @State private var newKey = ""

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            general
                .frame(width: Theme.settingsWidth, height: Theme.settingsHeight)
                .tabItem { Text("General") }
                .tag(SettingsTab.general)
            if let preferences = model.preferences {
                LauncherSettingsView(store: preferences, model: model)
                    .id(model.restoreGeneration)
                    .frame(width: Theme.settingsWidth, height: Theme.settingsHeight)
                    .tabItem { Text("Launcher") }
                    .tag(SettingsTab.launcher)
                QuicklinksSettingsView(store: preferences)
                    .id(model.restoreGeneration)
                    .frame(width: Theme.settingsWidth, height: Theme.settingsHeight)
                    .tabItem { Text("Quicklinks") }
                    .tag(SettingsTab.quicklinks)
            }
            SnippetSettingsView(model: model)
                .frame(width: Theme.settingsWidth, height: Theme.settingsHeight)
                .tabItem { Text("Snippets") }
                .tag(SettingsTab.snippets)
            shortcuts
                .frame(width: Theme.settingsWidth, height: Theme.settingsHeight)
                .tabItem { Text("Shortcuts") }
                .tag(SettingsTab.shortcuts)
        }
        .tint(Theme.accent)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    // MARK: - General

    private var general: some View {
        @Bindable var model = model
        return Form {
            Section("Login") {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.loginStatus == .enabled },
                    set: { enabled in Task { await model.setLoginEnabled(enabled) } }
                ))
                .disabled(model.loginStatus != .notRegistered && model.loginStatus != .enabled)
                switch model.loginStatus {
                case .requiresApproval:
                    caption("Approve Cut and Run in Login Items to start automatically.")
                    HStack {
                        Button("Open Login Items") { model.openLoginSettings() }
                        Button("Unregister") { Task { await model.setLoginEnabled(false) } }
                    }
                case .notFound:
                    caption("macOS cannot find the app. Reinstall Cut and Run and try again.")
                case .unknown:
                    caption("Login status is unavailable. Check System Settings > Login Items.")
                case .enabled, .notRegistered: EmptyView()
                }
                if let notice = model.loginNotice { caption(notice) }
            }
            .disabled(model.changingLogin)
            if model.preferences != nil {
                BackupSettingsView(model: model)
            }
            Section("Features") {
                Toggle("Clipboard History", isOn: $model.clipboardEnabled)
                Toggle("Snippet keyword expansion", isOn: $model.snippetExpansionEnabled)
                if let notice = model.accessibilityNotice {
                    accessibilityRow(notice)
                }
            }
            if let windowSettings = model.windowSettings {
                windowManagement(windowSettings)
            }
            Section("Clipboard History") {
                Picker("Keep unpinned copies", selection: $model.clipboardRetention) {
                    ForEach(ClipboardRetention.allCases, id: \.self) { retention in
                        Text(retentionLabel(retention)).tag(retention)
                    }
                }
                caption("History holds up to 200 unpinned copies. Shorter retention immediately removes older copies even when recording is off. Pins survive expiry.")
                HStack {
                    Text("Excluded apps")
                    Spacer()
                    Button("Add App…") { addApp() }
                }
                caption("Cut and Run uses the observed foreground app for future copies. With exclusions, it also skips copies from unknown sources.")
                if let appNotice { caption(appNotice) }
                ForEach(model.excludedBundleIDs, id: \.self) { id in
                    HStack {
                        Text(id).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Remove") { model.setExcluded(false, bundleID: id) }
                    }
                }
            }
            if let scripts = model.scripts {
                Section("Script Commands") {
                    Text(scripts.directory?.path ?? "No folder selected")
                        .fixedSize(horizontal: false, vertical: true)
                    caption("Choose a folder only if you trust all its scripts and anyone who can edit them. Scripts run with your permissions.")
                    HStack {
                        Button("Choose Folder…") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.allowsMultipleSelection = false
                            if panel.runModal() == .OK, let url = panel.url {
                                scripts.setDirectory(url)
                            }
                        }
                        Button("Clear") { scripts.setDirectory(nil) }
                            .disabled(scripts.directory == nil)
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
    }

    private func windowManagement(_ settings: WindowSettings) -> some View {
        @Bindable var settings = settings
        return Section("Window Management") {
            Stepper(
                "Gap around tiled windows: \(settings.gap) pt",
                value: $settings.gap,
                in: 0...WindowTiling.maxGap,
                step: 2
            )
            Toggle("Cycle sizes when a half layout is repeated", isOn: $settings.cyclesSizes)
            caption("Repeating Left, Right, Top or Bottom Half steps through one half, two thirds and one third.")
        }
    }

    private func retentionLabel(_ retention: ClipboardRetention) -> String {
        switch retention {
        case .noAgeLimit: return "No age limit"
        case .oneDay: return "1 day"
        default: return "\(retention.rawValue) days"
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let id = Bundle(url: url)?.bundleIdentifier,
              !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            appNotice = "This app has no bundle identifier."
            return
        }
        appNotice = nil
        model.setExcluded(true, bundleID: id)
    }

    // MARK: - Shortcuts

    private var shortcuts: some View {
        @Bindable var model = model
        return ScrollViewReader { proxy in
            List {
                Section("Cut and Run") {
                    hotKeyRow(.launcher)
                    commandSpaceRow
                }
                Section("Commands") {
                    ForEach(HotKeyAction.allCases.filter { $0.target != nil && $0.layout == nil }) { action in
                        hotKeyRow(action)
                    }
                }
                Section("Window Layouts") {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Default layout hotkeys", isOn: $model.windowHotKeysEnabled)
                        caption("Ctrl Opt with arrows and letters, for layouts without a hotkey of their own.")
                    }
                    if let notice = model.layoutAccessibilityNotice {
                        accessibilityRow(notice)
                    }
                    ForEach(HotKeyAction.allCases.filter { $0.layout != nil }) { action in
                        hotKeyRow(action)
                    }
                }
                Section("Applications") {
                    ForEach(model.hotKeys.appActions) { action in
                        hotKeyRow(action)
                    }
                }
            }
            .onChange(of: model.recording?.id, initial: true) { _, id in
                guard let id else { return }
                // The list builds only visible rows, and needs a turn to lay out before it can scroll.
                Task { @MainActor in
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    private func hotKeyRow(_ action: HotKeyAction) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading) {
                    Text(action.title).lineLimit(1)
                    if let url = action.appURL {
                        Text(url.path).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 12)
                if model.hotKeys.defaultHotKey(for: action) != nil, !model.hotKeys.isDefault(action) {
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
                HStack {
                    caption(notice)
                    if model.conflict?.action == action {
                        Spacer(minLength: 12)
                        Button("Replace") { model.replaceConflict() }
                    }
                }
            }
        }
        .id(action.id)
    }

    private var commandSpaceRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Open Cut and Run with Cmd Space")
            switch model.commandSpaceStatus {
            case .heldBySystem:
                caption(
                    "macOS is using Cmd Space, usually for Spotlight. In System Settings > Keyboard > "
                        + "Keyboard Shortcuts, choose Spotlight and turn off the shortcut that uses Cmd Space. "
                        + "Input Sources in the same list and Siri's keyboard shortcut can use it too. "
                        + "Then come back and choose Use Cmd Space."
                )
                HStack {
                    Button("Open Keyboard Settings") { model.openKeyboardSettings() }
                    Button("Use Cmd Space") { model.useCommandSpace() }
                        .disabled(true)
                }
            case .available:
                caption("Cmd Space is free.")
                Button("Use Cmd Space") { model.useCommandSpace() }
            case .active:
                caption("Cut and Run opens with Cmd Space.")
            }
        }
    }

    // MARK: - Ask AI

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

    private func accessibilityRow(_ notice: String) -> some View {
        HStack {
            caption(notice)
            Spacer(minLength: 12)
            Button("Allow") { model.requestAccessibility() }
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
