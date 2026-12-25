import MaceyCore
import SwiftUI

struct LauncherSettingsView: View {
    let store: LauncherPreferencesStore
    let model: SettingsModel
    @State private var confirmReset = false
    @State private var filter = ""
    @State private var error: String?

    private var targets: [HotKeyAction] {
        HotKeyAction.allCases.filter { $0 != .launcher } + store.apps.map(HotKeyAction.app)
    }

    private var favorites: [String] {
        let titles = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0.title) })
        return store.value.favorites.filter { id in
            titles[id] != nil || store.value.quicklinks.contains { $0.resultID == id }
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            if let notice = store.loadError ?? error {
                Text(notice).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                TextField("Filter apps and commands", text: $filter)
                Button("Reset Ranking…") { confirmReset = true }
            }
            if let notice = model.rankingNotice { Text(notice).font(.callout) }
            List {
                if filter.isEmpty {
                    if !store.value.hiddenResultIDs.isEmpty {
                        Section("Hidden results") {
                            // A result can appear in several sections of the same SwiftUI List.
                            ForEach(store.value.hiddenResultIDs.map { ("hidden:" + $0, $0) }, id: \.0) { _, id in
                                HStack {
                                    Text(targets.first { $0.id == id }?.title ?? id)
                                        .lineLimit(2).truncationMode(.middle)
                                    Spacer()
                                    visibilityButton(id)
                                }
                            }
                        }
                    }
                    Section("Favorites") {
                        if favorites.isEmpty { Text("Use the star to pin a result.").foregroundStyle(.secondary) }
                        ForEach(favorites.map { ("favorite:" + $0, $0) }, id: \.0) { _, id in
                            let title = targets.first { $0.id == id }?.title
                                ?? store.value.quicklinks.first { $0.resultID == id }?.name
                            HStack {
                                favoriteButton(id)
                                Text(title ?? id).lineLimit(1)
                                Spacer()
                                orderButtons(id, ids: favorites) { updated in
                                    // Leave unavailable app IDs in their original slots.
                                    var iterator = updated.makeIterator()
                                    let visible = Set(updated)
                                    try store.setFavorites(store.value.favorites.map {
                                        visible.contains($0) ? (iterator.next() ?? $0) : $0
                                    })
                                }
                            }
                        }
                    }
                    Section("Fallbacks for unmatched searches") {
                        let fallbacks = store.value.fallbacks(in: CommandCatalog.all)
                        if store.value.effectiveFallbacks(in: CommandCatalog.all).first?.target == .webSearch {
                            Text(BackupSettingsView.webWarning).font(.callout).foregroundStyle(.orange)
                        }
                        ForEach(fallbacks.map { ("fallback:" + $0.id, $0) }, id: \.0) { _, command in
                            HStack {
                                Text(command.title)
                                if store.value.hiddenResultIDs.contains(command.id) {
                                    Text("Hidden").foregroundStyle(.secondary)
                                }
                                Spacer()
                                orderButtons(command.id, ids: fallbacks.map(\.id), save: store.setFallbackOrder)
                            }
                        }
                    }
                }
                Section("Apps and commands") {
                    ForEach(targets.filter(matchesFilter)) { target in
                        let inherited = CommandCatalog.all.first { $0.id == target.id }?.alias
                        HStack {
                            favoriteButton(target.id)
                            VStack(alignment: .leading) {
                                Text(target.title).lineLimit(1)
                                if let url = target.appURL {
                                    Text(url.path).font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            }
                            Spacer()
                            visibilityButton(target.id)
                                .fixedSize()
                            AliasEditor(
                                alias: store.value.alias(for: target.id, default: inherited) ?? "",
                                modified: store.value.aliasOverrides[target.id] != nil
                            ) { alias in
                                apply { try store.saveAlias(alias, for: target.id) }
                            }
                            .fixedSize()
                        }
                    }
                }
            }
            .buttonStyle(.borderless)
        }
        .padding()
        .alert("Reset ranking?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset Ranking", role: .destructive) { model.resetRanking() }
        } message: {
            Text("Clear learned choices, launch counts and recent suggestions. Your favorites and hidden results stay saved.")
        }
    }

    private func visibilityButton(_ id: String) -> some View {
        let hidden = store.value.hiddenResultIDs.contains(id)
        return Button(hidden ? "Show" : "Hide") {
            apply { try store.setHidden(!hidden, for: id) }
        }
    }

    private func matchesFilter(_ target: HotKeyAction) -> Bool {
        if filter.isEmpty || target.title.localizedCaseInsensitiveContains(filter) { return true }
        let inherited = CommandCatalog.all.first { $0.id == target.id }?.alias
        return store.value.alias(for: target.id, default: inherited)?.localizedCaseInsensitiveContains(filter) == true
            || target.appURL?.path.localizedCaseInsensitiveContains(filter) == true
    }

    private func favoriteButton(_ id: String) -> some View {
        let pinned = store.value.favorites.contains(id)
        return Button {
            apply { try store.toggleFavorite(id) }
        } label: {
            Image(systemName: pinned ? "star.fill" : "star")
        }
        .help(pinned ? "Remove from Favorites" : "Add to Favorites")
    }

    private func orderButtons(_ id: String, ids: [String], save: @escaping ([String]) throws -> Void) -> some View {
        HStack {
            ForEach([-1, 1], id: \.self) { delta in
                let index = ids.firstIndex(of: id) ?? 0
                Button {
                    var updated = ids
                    updated.swapAt(index, index + delta)
                    apply { try save(updated) }
                } label: {
                    Image(systemName: delta < 0 ? "chevron.up" : "chevron.down")
                }
                .disabled(!ids.indices.contains(index + delta))
                .help(delta < 0 ? "Move up" : "Move down")
            }
        }
    }

    private func apply(_ operation: () throws -> Void) {
        do {
            try operation()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct AliasEditor: View {
    let alias: String
    let modified: Bool
    let save: (String?) -> Void
    @State private var draft = ""

    var body: some View {
        HStack {
            TextField("Alias", text: $draft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 78)
                .onSubmit { save(draft) }
                .onChange(of: alias, initial: true) { _, value in draft = value }
            Button("Save") { save(draft) }.disabled(draft == alias)
            Button("Clear") { save("") }.disabled(alias.isEmpty)
            Button("Restore") { save(nil) }.disabled(!modified)
        }
    }
}
