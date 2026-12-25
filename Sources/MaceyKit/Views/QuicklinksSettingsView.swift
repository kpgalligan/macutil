import MaceyCore
import SwiftUI

struct QuicklinksSettingsView: View {
    let store: LauncherPreferencesStore
    @State private var editingID: UUID?
    @State private var name = ""
    @State private var destination = ""
    @State private var alias = ""
    @State private var removing: Quicklink?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let notice = store.loadError ?? error {
                Text(notice).foregroundStyle(.orange)
            }
            if let editingID {
                TextField("Name", text: $name)
                TextField("Website or local path", text: $destination)
                TextField("Alias", text: $alias)
                Text("Use a website, a path like ~/Downloads, or a search URL with {query}. Searches require an alias.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("https://www.google.com/search?q={query}")
                    .font(.callout.monospaced()).textSelection(.enabled)
                Text("With the alias docs, type docs A&B to search for A&B.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") {
                        self.editingID = nil
                        error = nil
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        apply {
                            try store.saveQuicklink(Quicklink(id: editingID, name: name, destination: destination, alias: alias))
                            self.editingID = nil
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
                Spacer()
            } else {
                Button("Add Quicklink") { edit(Quicklink(name: "", destination: "")) }
                List(store.value.quicklinks) { link in
                    HStack {
                        let pinned = store.value.favorites.contains(link.resultID)
                        Button {
                            apply { try store.toggleFavorite(link.resultID) }
                        } label: {
                            Image(systemName: pinned ? "star.fill" : "star")
                        }
                        .help(pinned ? "Remove from Favorites" : "Add to Favorites")
                        VStack(alignment: .leading) {
                            Text(link.name).lineLimit(1)
                            Text(link.destination).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if let alias = link.alias { Text(alias).font(.caption.monospaced()) }
                        Button("Edit") { edit(link) }
                        Button("Remove") { removing = link }
                    }
                }
                .buttonStyle(.borderless)
                .overlay {
                    if store.value.quicklinks.isEmpty {
                        Text("Add a website, file, folder or web search.").foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding()
        .alert("Remove Quicklink?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { link in
            Button("Remove", role: .destructive) { apply { try store.deleteQuicklink(id: link.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { link in
            Text("Remove “\(link.name)” from Cut and Run?")
        }
    }

    private func edit(_ link: Quicklink) {
        error = nil
        editingID = link.id
        name = link.name
        alias = link.alias ?? ""
        destination = link.destination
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
