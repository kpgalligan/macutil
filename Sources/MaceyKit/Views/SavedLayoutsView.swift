import MaceyCore
import SwiftUI

struct SavedLayoutsView: View {
    let model: LauncherModel
    let screen: SavedLayoutsScreenModel

    var body: some View {
        if let status = screen.status {
            Text(status)
                .foregroundStyle(Theme.secondaryText)
                .padding()
        }
        if let notice = screen.notice {
            Text(notice)
                .foregroundStyle(Theme.secondaryText)
                .padding()
        } else {
            ResultList(
                sections: [ResultSection(title: "Saved Layouts", results: screen.results)],
                selection: screen.selection,
                onSelect: { index in
                    model.actionsVisible = false
                    screen.select(index)
                },
                onActivate: { index in
                    guard model.top === screen, screen.results.indices.contains(index) else { return }
                    model.actionsVisible = false
                    screen.select(index)
                    model.performPrimary()
                }
            )
        }
    }
}
