import MaceyCore
import SwiftUI

/// Panel chrome. Routes the body on the top screen and reports its height so the panel can follow it.
struct LauncherRootView: View {
    let model: LauncherModel
    let onHeightChange: @MainActor (CGFloat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            SearchBar(model: model)
            Rectangle().fill(Theme.divider).frame(height: 1)
            screenBody
                .frame(maxWidth: .infinity, alignment: .top)
                .frame(minHeight: overlayMinimumHeight, alignment: .top)
                .overlay(alignment: .bottomTrailing) { actionsOverlay }
            Rectangle().fill(Theme.divider).frame(height: 1)
            FooterBar(
                screenTitle: model.top.title,
                primaryTitle: primaryTitle,
                alternateTitle: alternateTitle,
                shortcuts: model.top.selectedResult == nil ? [] : model.top.shortcuts
            )
        }
        .frame(width: Theme.panelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: Theme.panelRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelRadius)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            onHeightChange(height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var screenBody: some View {
        if let root = model.top as? RootScreenModel {
            switch root.content {
            case .calculator(let expression, let result):
                CalculatorCard(expression: expression, result: result)
                    .padding(.bottom, Theme.listPaddingBottom)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                            model.actionsVisible = false
                            model.performPrimary()
                        }
                    }
            case .sections(let sections):
                ResultList(
                    sections: sections,
                    selection: root.selection,
                    onSelect: { index in
                        model.actionsVisible = false
                        root.select(index)
                    },
                    onActivate: { index in activate(index) { root.select(index) } }
                )
            }
        } else if let fileScreen = model.top as? FileSearchScreenModel {
            ResultList(
                sections: fileScreen.results.isEmpty ? [] : [ResultSection(title: "Files", results: fileScreen.results)],
                selection: fileScreen.selection,
                onSelect: { index in
                    model.actionsVisible = false
                    fileScreen.select(index)
                },
                onActivate: { index in activate(index) { fileScreen.select(index) } }
            )
        } else if let askScreen = model.top as? AskAIScreenModel {
            AskAIView(model: model, screen: askScreen)
        } else if let clipScreen = model.top as? ClipboardScreenModel {
            ClipboardView(model: model, screen: clipScreen)
        } else if let snippetsScreen = model.top as? SnippetsScreenModel {
            SnippetsView(model: model, screen: snippetsScreen)
        } else if let editor = model.top as? SnippetEditorModel {
            SnippetEditorView(model: model, editor: editor)
        } else if let windowsScreen = model.top as? WindowsScreenModel {
            WindowsView(model: model, screen: windowsScreen)
        }
    }

    @ViewBuilder
    private var actionsOverlay: some View {
        if model.actionsVisible, let result = model.top.selectedResult {
            ActionsOverlay(result: result, selection: model.actionSelection) { action in
                model.perform(action, on: result)
            }
            .padding(8)
        }
    }

    private var overlayMinimumHeight: CGFloat {
        guard model.actionsVisible, let result = model.top.selectedResult else { return 0 }
        return ActionsOverlay.height(actionCount: result.actions.count) + 16
    }

    private var primaryTitle: String? {
        guard let result = model.top.selectedResult else { return nil }
        let index = model.actionsVisible ? model.actionSelection : 0
        return result.actions.indices.contains(index) ? result.actions[index].title : nil
    }

    private var alternateTitle: String? {
        guard model.top.selectedResult != nil else { return nil }
        return model.top.alternateAction?.title
    }

    private func activate(_ index: Int, select: () -> Void) {
        model.actionsVisible = false
        select()
        model.performPrimary()
    }
}
