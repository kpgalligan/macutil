import AppKit
import MaceyCore
import SwiftUI

/// Body of the Clipboard History screen: the off card, or the filter bar, list and preview.
struct ClipboardView: View {
    let model: LauncherModel
    let screen: ClipboardScreenModel

    private static let previewLimit = 2_000

    var body: some View {
        if screen.isEnabled {
            VStack(spacing: 0) {
                filterBar
                VStack(spacing: 0) {
                    if let notice = screen.accessNotice {
                        noticeRow(notice)
                    }
                    HStack(spacing: 0) {
                        listColumn
                            .frame(width: Theme.clipListWidth)
                            .frame(maxHeight: .infinity, alignment: .top)
                        Rectangle().fill(Theme.divider).frame(width: 1)
                        previewColumn
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: Theme.clipBodyHeight)
            }
        } else {
            offCard
        }
    }

    // MARK: - Off

    private var offCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clipboard history is off")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.primaryText)
            Text("Cut and Run keeps up to 200 unpinned copies when history is on. Your retention setting still applies while recording is off. Pins survive expiry. Copies marked as passwords are skipped.")
                .font(.system(size: Theme.captionFontSize))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text("Press Return to turn it on.")
                .font(.system(size: Theme.captionFontSize))
                .foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.calculatorPaddingVertical)
        .padding(.horizontal, Theme.calculatorPaddingHorizontal)
        .background(RoundedRectangle(cornerRadius: Theme.calculatorRadius).fill(Theme.raisedSurface))
        .padding(Theme.calculatorMargin)
    }

    // MARK: - Filter bar and notice

    private var filterBar: some View {
        HStack(spacing: Theme.clipFilterGap) {
            ForEach(ClipFilter.allCases, id: \.self) { filter in
                let selected = filter == screen.filter
                Button {
                    model.actionsVisible = false
                    screen.setFilter(filter)
                } label: {
                    Text(filter.label)
                        .font(.system(size: Theme.clipFilterFontSize, weight: .medium))
                        .foregroundStyle(selected ? Theme.primaryText : Theme.secondaryText)
                        .padding(.horizontal, Theme.clipFilterButtonPadding)
                        .frame(height: Theme.clipFilterButtonHeight)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.clipFilterButtonRadius)
                                .fill(selected ? Theme.clipFilterSelectedFill : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.clipFilterBarPadding)
        .frame(height: Theme.clipFilterBarHeight)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 1)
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
        let sections = screen.sections
        if sections.isEmpty {
            Text(
                screen.store.history.items.isEmpty
                    ? "Nothing copied yet. Copy something and it shows up here."
                    : "No clips match. Try a different word or type."
            )
            .font(.system(size: 13))
            .lineSpacing(4)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 16)
            .padding(.horizontal, 10)
            .padding(.vertical, Theme.clipListPaddingVertical)
            .padding(.horizontal, Theme.clipListPaddingHorizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            let selectedID = screen.selectedItem?.id
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sections, id: \.title) { section in
                            SectionHeader(title: section.title)
                            ForEach(section.items) { item in
                                ClipRow(item: item, selected: item.id == selectedID, calendar: screen.calendar)
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        model.actionsVisible = false
                                        screen.select(id: item.id)
                                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                                            model.performPrimary()
                                        }
                                    }
                            }
                        }
                    }
                    .padding(.vertical, Theme.clipListPaddingVertical)
                    .padding(.horizontal, Theme.clipListPaddingHorizontal)
                }
                .scrollIndicators(.automatic)
                .onChange(of: selectedID) { _, newValue in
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
        if let item = screen.selectedItem {
            VStack(spacing: Theme.clipPreviewGap) {
                previewBox(item)
                    .padding(.vertical, Theme.clipBoxPaddingVertical)
                    .padding(.horizontal, Theme.clipBoxPaddingHorizontal)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: Theme.clipBoxRadius).fill(Theme.raisedSurface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.clipBoxRadius))
                VStack(spacing: 0) {
                    ForEach(item.details(now: screen.now(), calendar: screen.calendar), id: \.label) { detail in
                        HStack(spacing: 16) {
                            Text(detail.label)
                                .foregroundStyle(Theme.secondaryText)
                                .fixedSize()
                            Spacer(minLength: 0)
                            Text(detail.value)
                                .foregroundStyle(Theme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .font(.system(size: Theme.clipDetailFontSize))
                        .frame(height: Theme.clipDetailRowHeight)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Theme.divider).frame(height: 1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, Theme.clipPreviewPaddingTop)
            .padding(.horizontal, Theme.clipPreviewPaddingHorizontal)
            .padding(.bottom, Theme.clipPreviewPaddingBottom)
        } else {
            Text("Nothing selected")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func previewBox(_ item: ClipItem) -> some View {
        switch item.kind {
        case .text:
            Text(String(item.text.prefix(Self.previewLimit)))
                .font(.system(size: Theme.clipProseFontSize))
                .lineSpacing(6)
                .foregroundStyle(Theme.primaryText)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        case .code, .link:
            monoText(item.text)
        case .file:
            monoText(item.filePaths.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n"))
        case .color:
            VStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(hex: item.colorHex ?? "#000000"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(Theme.chipBorder, lineWidth: 1)
                    )
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(item.colorHex ?? "")
                        .font(.system(size: Theme.clipColorHexFontSize, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.primaryText)
                    Spacer(minLength: 0)
                    Text(item.rgbLabel ?? "")
                        .font(.system(size: Theme.clipRGBFontSize, design: .monospaced))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
        case .image:
            ClipImagePreview(id: item.id, url: screen.store.imageURL(for: item))
        }
    }

    private func monoText(_ text: String) -> some View {
        Text(String(text.prefix(Self.previewLimit)))
            .font(.system(size: Theme.clipMonoFontSize, design: .monospaced))
            .lineSpacing(5)
            .foregroundStyle(Theme.primaryText)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// One 40pt clip row: kind tile (or a colour swatch), title and copy time.
private struct ClipRow: View {
    let item: ClipItem
    let selected: Bool
    let calendar: Calendar

    var body: some View {
        HStack(spacing: Theme.clipRowGap) {
            if let hex = item.colorHex {
                RoundedRectangle(cornerRadius: Theme.iconTileRadius)
                    .fill(Color(hex: hex))
                    .frame(width: Theme.iconTileSize, height: Theme.iconTileSize)
            } else {
                IconTile(icon: .symbol(name: item.kind.symbol, tintHex: item.kind.tintHex))
            }
            Text(item.rowTitle)
                .font(.system(size: Theme.rowTitleFontSize, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(item.timeLabel(calendar: calendar))
                .font(.system(size: Theme.clipTimeFontSize).monospacedDigit())
                .foregroundStyle(selected ? Theme.selectedSecondaryText : Theme.secondaryText)
                .fixedSize()
        }
        .padding(.horizontal, Theme.rowPadding)
        .frame(height: Theme.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius)
                .fill(selected ? Theme.accent : Color.clear)
        )
    }
}

/// The selected image, scaled to fit; decoded once per selected item.
private struct ClipImagePreview: View {
    let id: UUID
    let url: URL?
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: id) {
            image = url.flatMap { NSImage(contentsOf: $0) }
        }
    }
}
