import SwiftUI

/// Footer: accent badge and screen title on the left, Return, Cmd Return, screen shortcut and Cmd K
/// hints on the right.
struct FooterBar: View {
    let screenTitle: String
    let primaryTitle: String?
    let alternateTitle: String?
    let shortcuts: [ScreenShortcut]

    var body: some View {
        // Stacks offer their children equal shares, which cuts a short title beside a wide keycap even
        // when the whole row fits. So use the ideal widths if they fit and share the space only if not.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                screenLabel.fixedSize()
                Spacer(minLength: 0)
                hints.fixedSize()
            }
            HStack(spacing: 16) {
                screenLabel
                Spacer(minLength: 0)
                hints
            }
        }
        .font(.system(size: Theme.footerFontSize))
        .foregroundStyle(Theme.secondaryText)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(height: Theme.footerHeight)
        .background(Theme.footerFill)
    }

    private var screenLabel: some View {
        HStack(spacing: 8) {
            Text("M")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 18, height: 18)
                .background(RoundedRectangle(cornerRadius: 5).fill(Theme.accent))
            Text(screenTitle)
        }
    }

    private var hints: some View {
        HStack(spacing: 14) {
            if let primaryTitle {
                HStack(spacing: 6) {
                    Text(primaryTitle)
                        .fontWeight(.medium)
                        .foregroundStyle(Theme.primaryText)
                    Keycap(label: "Return")
                }
                Rectangle()
                    .fill(Theme.panelBorder)
                    .frame(width: 1, height: 16)
            }
            if let alternateTitle {
                HStack(spacing: 6) {
                    Text(alternateTitle)
                    Keycap(label: "Cmd Return")
                }
                Rectangle()
                    .fill(Theme.panelBorder)
                    .frame(width: 1, height: 16)
            }
            ForEach(shortcuts, id: \.key) { shortcut in
                HStack(spacing: 6) {
                    Text(shortcut.title)
                    Keycap(label: "Cmd \(shortcut.key.uppercased())")
                }
                Rectangle()
                    .fill(Theme.panelBorder)
                    .frame(width: 1, height: 16)
            }
            HStack(spacing: 6) {
                Text("Actions")
                Keycap(label: "Cmd K")
            }
        }
    }
}

struct Keycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: Theme.chipFontSize))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.chipRadius)
                    .strokeBorder(Theme.chipBorder, lineWidth: 1)
            )
            .fixedSize()
    }
}
