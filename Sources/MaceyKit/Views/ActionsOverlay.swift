import MaceyCore
import SwiftUI

/// The Cmd K list of a result's actions, with its own selection highlight.
struct ActionsOverlay: View {
    static let width: CGFloat = 280
    static let padding: CGFloat = 6
    static let headerHeight: CGFloat = 26
    static let rowHeight: CGFloat = 32

    let result: SearchResult
    let actions: [ResultAction]
    let selection: Int
    let onPerform: (ResultAction) -> Void

    static func height(actionCount: Int) -> CGFloat {
        padding * 2 + headerHeight + CGFloat(max(1, actionCount)) * rowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(result.title)
                .font(.system(size: Theme.sectionHeaderFontSize, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Self.headerHeight)
            if actions.isEmpty {
                Text("No matching actions")
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 10)
                    .frame(height: Self.rowHeight)
            }
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                Text(action.title)
                    .font(.system(size: Theme.rowTitleFontSize, weight: .medium))
                    .foregroundStyle(Theme.primaryText)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.rowHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(index == selection ? Theme.accent : Color.clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { onPerform(action) }
            }
        }
        .padding(Self.padding)
        .frame(width: Self.width)
        .background(
            RoundedRectangle(cornerRadius: Theme.calculatorRadius)
                .fill(Theme.raisedSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.calculatorRadius)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
    }
}
