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
            VStack(spacing: 0) { screenBody }
                .frame(maxWidth: .infinity, alignment: .top)
                .frame(minHeight: overlayMinimumHeight, alignment: .top)
                .allowsHitTesting(!model.actionsVisible)
                .overlay(alignment: .bottomTrailing) { actionsOverlay }
            Rectangle().fill(Theme.divider).frame(height: 1)
            FooterBar(
                screenTitle: model.top.title,
                primaryTitle: primaryTitle,
                alternateTitle: alternateTitle,
                shortcuts: model.top.selectedResult == nil || model.actionsVisible || model.previewURL != nil ? [] : model.top.shortcuts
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
        if let url = model.previewURL {
            FilePreviewView(url: url)
        } else if let root = model.top as? RootScreenModel {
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
                if sections.isEmpty { pathStatus(searching: root.fileLookup != nil) }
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
            if fileScreen.results.isEmpty { pathStatus(searching: fileScreen.lookup != nil) }
            ResultList(
                sections: fileScreen.results.isEmpty ? [] : [ResultSection(title: "Files", results: fileScreen.results)],
                selection: fileScreen.selection,
                onSelect: { index in
                    model.actionsVisible = false
                    fileScreen.select(index)
                },
                onActivate: { index in activate(index) { fileScreen.select(index) } }
            )
        } else if let scripts = model.top as? ScriptListScreenModel {
            ScriptListView(model: model, screen: scripts)
        } else if let input = model.top as? ScriptInputScreenModel {
            ScriptInputView(screen: input)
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
        } else if let switcher = model.top as? WindowSwitcherScreenModel {
            WindowSwitcherView(model: model, screen: switcher)
        } else if let savedLayouts = model.top as? SavedLayoutsScreenModel {
            SavedLayoutsView(model: model, screen: savedLayouts)
        } else if let browser = model.top as? DirectoryBrowserScreenModel {
            DirectoryBrowserView(model: model, screen: browser)
        }
    }

    @ViewBuilder
    private func pathStatus(searching: Bool) -> some View {
        if LauncherDestination.isPath(model.query.trimmingCharacters(in: .whitespacesAndNewlines)) {
            Text(searching ? "Looking up path…" : "No file or folder at this path")
                .foregroundStyle(Theme.secondaryText)
                .padding()
        }
    }

    @ViewBuilder
    private var actionsOverlay: some View {
        if model.actionsVisible, let result = model.top.selectedResult {
            ActionsOverlay(result: result, actions: model.filteredActions, selection: model.actionSelection) { action in
                guard model.actionsVisible else { return }
                model.perform(action, on: result)
            }
            .padding(8)
        }
    }

    private var overlayMinimumHeight: CGFloat {
        guard model.actionsVisible, model.top.selectedResult != nil else { return 0 }
        return ActionsOverlay.height(actionCount: model.filteredActions.count) + 16
    }

    private var primaryTitle: String? {
        guard model.previewURL == nil, let result = model.top.selectedResult else { return nil }
        let actions = model.actionsVisible ? model.filteredActions : result.actions
        let index = model.actionsVisible ? model.actionSelection : 0
        return actions.indices.contains(index) ? actions[index].title : nil
    }

    private var alternateTitle: String? {
        guard !model.actionsVisible, model.previewURL == nil, model.top.selectedResult != nil else { return nil }
        return model.top.alternateAction?.title
    }

    private func activate(_ index: Int, select: () -> Void) {
        model.actionsVisible = false
        select()
        model.performPrimary()
    }
}
