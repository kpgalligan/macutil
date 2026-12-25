import MaceyCore
import SwiftUI

struct WindowSwitcherView: View {
    let model: LauncherModel
    let screen: WindowSwitcherScreenModel

    var body: some View {
        if let notice = screen.notice {
            Text(notice)
                .foregroundStyle(Theme.secondaryText)
                .padding()
        } else {
            ResultList(
                sections: [ResultSection(title: "Open Windows", results: screen.results)],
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
