import AppKit
import MaceyCore
import SwiftUI

/// Body of the Window Management screen: the notice row, then the layout list and the preview.
struct WindowsView: View {
    let model: LauncherModel
    let screen: WindowsScreenModel

    var body: some View {
        VStack(spacing: 0) {
            if let notice = screen.notice {
                noticeRow(notice)
            }
            HStack(spacing: 0) {
                listColumn
                    .frame(width: Theme.windowListWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                Rectangle().fill(Theme.divider).frame(width: 1)
                previewColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: Theme.windowBodyHeight)
        }
    }

    private func noticeRow(_ notice: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 12))
            Text(notice)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .font(.system(size: Theme.aiNoticeFontSize))
        .foregroundStyle(Theme.secondaryText)
        .padding(.horizontal, 18)
        .frame(height: Theme.clipNoticeHeight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }

    // MARK: - List

    @ViewBuilder
    private var listColumn: some View {
        let layouts = screen.layouts
        if layouts.isEmpty {
            Text("No layouts match.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .padding(.top, Theme.listPaddingTop)
                .padding(.horizontal, Theme.listPaddingHorizontal)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            let selected = screen.selectedLayout
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        SectionHeader(title: "Layouts")
                        ForEach(layouts, id: \.self) { layout in
                            LayoutRow(
                                layout: layout,
                                hotkeyLabel: screen.hotkeyLabel(for: layout),
                                selected: layout == selected
                            )
                                .id(layout)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    model.actionsVisible = false
                                    screen.select(layout)
                                    if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                                        model.performPrimary()
                                    }
                                }
                        }
                    }
                    .padding(.top, Theme.listPaddingTop)
                    .padding(.horizontal, Theme.listPaddingHorizontal)
                    .padding(.bottom, Theme.listPaddingBottom)
                }
                .scrollIndicators(.automatic)
                .onChange(of: selected) { _, newValue in
                    if let newValue {
                        proxy.scrollTo(newValue)
                    }
                }
            }
        }
    }

    // MARK: - Preview

    @ViewBuilder
    private var previewColumn: some View {
        if let layout = screen.selectedLayout {
            VStack(spacing: 0) {
                stage(layout)
                    .frame(maxWidth: .infinity)
                    .frame(height: Theme.windowStageHeight)

                VStack(spacing: 4) {
                    Text(layout.title)
                        .font(.system(size: Theme.windowTitleFontSize, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text(layout.summary)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                    Text("Applies to the frontmost window")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .multilineTextAlignment(.center)
                .padding(.top, Theme.windowTitleGap)

                Spacer(minLength: 0)

                VStack(spacing: 0) {
                    detailRow("Window") {
                        Text(screen.target?.name ?? "None")
                            .foregroundStyle(Theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    detailRow("Display") {
                        Text(screen.displayLabel)
                            .foregroundStyle(Theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    detailRow("Hotkey") {
                        HStack(spacing: 8) {
                            Text(screen.hotkeyStatus)
                                .foregroundStyle(Theme.primaryText)
                                .lineLimit(1)
                            if let label = screen.hotkeyLabel(for: layout) {
                                HotkeyChip(label: label, selected: false)
                            }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Theme.windowPreviewPaddingTop)
            .padding(.horizontal, Theme.windowPreviewPaddingHorizontal)
            .padding(.bottom, Theme.windowPreviewPaddingBottom)
        } else {
            VStack(spacing: 16) {
                RoundedRectangle(cornerRadius: Theme.windowDisplayRadius)
                    .strokeBorder(
                        Theme.windowDisplayBorder,
                        style: StrokeStyle(lineWidth: Theme.windowDisplayBorderWidth, dash: [6, 4])
                    )
                    .frame(width: 180, height: 114)
                VStack(spacing: 4) {
                    Text("No layout selected")
                        .font(.system(size: Theme.windowTitleFontSize, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                    Text("Try a name such as Left Half or Maximize")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func stage(_ layout: WindowLayout) -> some View {
        if let region = layout.previewRegion {
            VStack(spacing: 0) {
                singleDisplay(region)
                Rectangle()
                    .fill(Theme.windowStandFill)
                    .frame(width: Theme.windowStandWidth, height: Theme.windowStandHeight)
                RoundedRectangle(cornerRadius: Theme.windowBaseRadius)
                    .fill(Theme.windowBaseFill)
                    .frame(width: Theme.windowBaseWidth, height: Theme.windowBaseHeight)
            }
        } else {
            dualDisplays
        }
    }

    /// The display with `region` drawn in accent, 5pt inside its 2pt border.
    private func singleDisplay(_ region: CGRect) -> some View {
        let border = Theme.windowDisplayBorderWidth
        let inset = Theme.windowDisplayInset
        let usableWidth = Theme.windowDisplayWidth - 2 * border - 2 * inset
        let usableHeight = Theme.windowDisplayHeight - 2 * border - 2 * inset
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.windowDisplayRadius)
                .fill(Theme.windowDisplayFill)
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(0.75))
                            .frame(width: 6, height: 6)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, 7)
                .padding(.horizontal, 8)
                Text(screen.target?.name ?? "Window")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 12)
            }
            .frame(width: (region.width * usableWidth).rounded(), height: (region.height * usableHeight).rounded())
            .background(Theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: Theme.windowRegionRadius))
            .offset(
                x: border + (inset + region.minX * usableWidth).rounded(),
                y: border + (inset + region.minY * usableHeight).rounded()
            )
        }
        .frame(width: Theme.windowDisplayWidth, height: Theme.windowDisplayHeight)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.windowDisplayRadius)
                .strokeBorder(Theme.windowDisplayBorder, lineWidth: border)
        )
    }

    /// Next Display: the current display with a dashed outline, an arrow, and the next one with the window.
    private var dualDisplays: some View {
        let context = screen.context
        var sourceName = "This display"
        var targetName = "Next display"
        if let context, context.displays.indices.contains(context.currentIndex) {
            sourceName = context.displays[context.currentIndex].name
            if let next = WindowGeometry.nextDisplayIndex(after: context.currentIndex, in: context.displays) {
                targetName = context.displays[next].name
            }
        }
        return HStack(alignment: .center, spacing: 10) {
            miniDisplay(caption: sourceName) {
                RoundedRectangle(cornerRadius: Theme.windowMiniRegionRadius)
                    .strokeBorder(Theme.windowMiniOutline, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            Path { path in
                path.move(to: CGPoint(x: 5, y: 12))
                path.addLine(to: CGPoint(x: 19, y: 12))
                path.move(to: CGPoint(x: 13, y: 6))
                path.addLine(to: CGPoint(x: 19, y: 12))
                path.addLine(to: CGPoint(x: 13, y: 18))
            }
            .applying(CGAffineTransform(scaleX: 20.0 / 24.0, y: 20.0 / 24.0))
            .stroke(Theme.secondaryText, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(width: 20, height: 20)
            .padding(.bottom, 22)
            miniDisplay(caption: targetName) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.windowMiniRegionRadius)
                        .fill(Theme.accent)
                    Text(screen.target?.name ?? "Window")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    private func miniDisplay<Content: View>(caption: String, @ViewBuilder content: () -> Content) -> some View {
        let border = Theme.windowDisplayBorderWidth
        let region = Theme.windowMiniRegion
        return VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.windowMiniRadius)
                    .fill(Theme.windowDisplayFill)
                content()
                    .frame(width: region.width, height: region.height)
                    .offset(x: border + region.minX, y: border + region.minY)
            }
            .frame(width: Theme.windowMiniWidth, height: Theme.windowMiniHeight)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.windowMiniRadius)
                    .strokeBorder(Theme.windowDisplayBorder, lineWidth: border)
            )
            Text(caption)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: Theme.windowMiniWidth)
        }
    }

    private func detailRow<Value: View>(_ label: String, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
            Spacer(minLength: 0)
            value()
        }
        .font(.system(size: Theme.windowDetailFontSize))
        .frame(height: Theme.windowDetailRowHeight)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }
}

/// One 40pt layout row: glyph, title and, when it has a hotkey, its chip.
private struct LayoutRow: View {
    let layout: WindowLayout
    let hotkeyLabel: String?
    let selected: Bool

    var body: some View {
        HStack(spacing: Theme.rowGap) {
            LayoutGlyph(layout: layout, ink: selected ? Color.white : Theme.secondaryText)
            Text(layout.title)
                .font(.system(size: Theme.rowTitleFontSize, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let hotkeyLabel {
                HotkeyChip(label: hotkeyLabel, selected: selected)
            }
        }
        .padding(.horizontal, Theme.rowPadding)
        .frame(height: Theme.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius)
                .fill(selected ? Theme.accent : Color.clear)
        )
    }
}

/// A 22 x 16 display outline with the layout's region filled in, or an arrow for Next Display.
private struct LayoutGlyph: View {
    let layout: WindowLayout
    let ink: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2.5)
                .strokeBorder(ink, lineWidth: 1.5)
            if let region = layout.previewRegion {
                RoundedRectangle(cornerRadius: 1)
                    .fill(ink)
                    .frame(width: region.width * 17, height: region.height * 11)
                    .offset(x: 2.5 + region.minX * 17, y: 2.5 + region.minY * 11)
            } else {
                Path { path in
                    path.move(to: CGPoint(x: 6, y: 8))
                    path.addLine(to: CGPoint(x: 16, y: 8))
                    path.move(to: CGPoint(x: 12.5, y: 4.5))
                    path.addLine(to: CGPoint(x: 16, y: 8))
                    path.addLine(to: CGPoint(x: 12.5, y: 11.5))
                }
                .stroke(ink, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: Theme.windowGlyphWidth, height: Theme.windowGlyphHeight)
    }
}

/// A hotkey label in the alias chip style.
private struct HotkeyChip: View {
    let label: String
    let selected: Bool

    var body: some View {
        Text(label)
            .font(.system(size: Theme.chipFontSize))
            .foregroundStyle(selected ? Theme.selectedSecondaryText : Theme.secondaryText)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.chipRadius)
                    .strokeBorder(selected ? Theme.selectedChipBorder : Theme.chipBorder, lineWidth: 1)
            )
            .fixedSize()
    }
}
