import MaceyCore
import SwiftUI

struct DirectoryBrowserView: View {
    let model: LauncherModel
    let screen: DirectoryBrowserScreenModel

    var body: some View {
        if let notice = screen.notice {
            SectionHeader(title: screen.sectionTitle)
                .padding(.top, Theme.listPaddingTop)
                .padding(.horizontal, Theme.listPaddingHorizontal)
            Text(notice)
                .foregroundStyle(Theme.secondaryText)
                .padding()
        } else {
            ResultList(
                sections: [ResultSection(title: screen.sectionTitle, results: screen.results)],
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
