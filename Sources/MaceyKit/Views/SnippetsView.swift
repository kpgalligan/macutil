import AppKit
import MaceyCore
import SwiftUI

/// Body of the Search Snippets screen: the notice row, then the list and the preview.
struct SnippetsView: View {
    let model: LauncherModel
    let screen: SnippetsScreenModel

    private static let previewLineLimit = 200

    var body: some View {
        VStack(spacing: 0) {
            if let notice = screen.notice {
                noticeRow(notice)
            }
            HStack(spacing: 0) {
                listColumn
                    .frame(width: Theme.snippetListWidth)
                    .frame(maxHeight: .infinity, alignment: .top)
                Rectangle().fill(Theme.divider).frame(width: 1)
                previewColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: Theme.snippetBodyHeight)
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
                screen.store.library.snippets.isEmpty
                    ? "No snippets yet. Press Cmd N to create one."
                    : "No snippets match. Press Cmd N to create one."
            )
            .font(.system(size: 14))
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 16)
            .padding(.horizontal, 10)
            .padding(.top, Theme.listPaddingTop)
            .padding(.horizontal, Theme.listPaddingHorizontal)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            let selectedID = screen.selectedItem?.id
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sections, id: \.title) { section in
                            SectionHeader(title: section.title)
                            ForEach(section.items) { item in
                                SnippetRow(item: item, selected: item.id == selectedID)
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
                    .padding(.top, Theme.listPaddingTop)
                    .padding(.horizontal, Theme.listPaddingHorizontal)
                    .padding(.bottom, Theme.listPaddingBottom)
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
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text(item.name)
                        .font(.system(size: Theme.snippetNameFontSize, weight: .semibold))
                        .foregroundStyle(Theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !item.keyword.isEmpty {
                        KeywordChip(keyword: item.keyword, selected: false)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: Theme.snippetHeaderHeight)

                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topLeading) {
                        bodyLines(item.body)
                            .fixedSize()
                            .padding(.vertical, Theme.snippetBoxPaddingVertical)
                            .padding(.horizontal, Theme.snippetBoxPaddingHorizontal)
                    }
                    .background(RoundedRectangle(cornerRadius: Theme.snippetBoxRadius).fill(Theme.raisedSurface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.snippetBoxRadius))
                    .padding(.top, 12)

                Text("Outlined tokens are filled in when the snippet expands.")
                    .font(.system(size: Theme.snippetCaptionFontSize))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(height: Theme.snippetCaptionHeight)
                    .padding(.top, 8)

                VStack(spacing: 0) {
                    detailRow("Keyword", item.keyword.isEmpty ? "None" : item.keyword, mono: true)
                    detailRow("Folder", item.folder)
                    detailRow("Expands in", screen.expansionLabel)
                    detailRow("Modified", item.modifiedLabel(calendar: screen.calendar))
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            }
            .padding(Theme.snippetPreviewPadding)
        } else {
            Text("Nothing to preview")
                .font(.system(size: 14))
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func bodyLines(_ body: String) -> some View {
        let lines = Array(SnippetTemplate.lines(body).prefix(Self.previewLineLimit))
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, parts in
                HStack(spacing: 0) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        switch part {
                        case .text(let text):
                            Text(text)
                                .font(.system(size: Theme.snippetMonoFontSize, design: .monospaced))
                                .foregroundStyle(Theme.primaryText)
                        case .token(let token):
                            TokenChip(text: token.text)
                        }
                    }
                }
                .lineLimit(1)
                .fixedSize()
                .frame(height: Theme.snippetLineHeight, alignment: .leading)
            }
        }
    }

    private func detailRow(_ label: String, _ value: String, mono: Bool = false) -> some View {
        HStack(spacing: 16) {
            Text(label)
                .foregroundStyle(Theme.secondaryText)
                .fixedSize()
            Spacer(minLength: 0)
            Text(value)
                .font(.system(size: Theme.snippetDetailFontSize, design: mono ? .monospaced : .default))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.system(size: Theme.snippetDetailFontSize))
        .frame(height: Theme.snippetDetailRowHeight)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 1)
        }
    }
}

/// One 40pt snippet row: folder tile, name and keyword chip.
private struct SnippetRow: View {
    let item: Snippet
    let selected: Bool

    var body: some View {
        HStack(spacing: Theme.rowGap) {
            IconTile(icon: .symbol(name: Snippet.symbol, tintHex: item.tintHex))
            Text(item.name)
                .font(.system(size: Theme.rowTitleFontSize, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !item.keyword.isEmpty {
                KeywordChip(keyword: item.keyword, selected: selected)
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

/// The alias chip of `ResultRow`, showing a keyword.
private struct KeywordChip: View {
    let keyword: String
    let selected: Bool

    var body: some View {
        Text(keyword)
            .font(.system(size: Theme.chipFontSize, design: .monospaced))
            .foregroundStyle(selected ? Theme.selectedSecondaryText : Theme.secondaryText)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.chipRadius)
                    .strokeBorder(selected ? Theme.selectedChipBorder : Theme.chipBorder, lineWidth: 1)
            )
            .fixedSize()
    }
}

/// An outlined `{token}` in the preview.
private struct TokenChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: Theme.snippetTokenFontSize, design: .monospaced))
            .foregroundStyle(Theme.primaryText)
            .padding(.horizontal, Theme.snippetTokenPadding)
            .frame(height: Theme.snippetTokenHeight)
            .background(
                RoundedRectangle(cornerRadius: Theme.snippetTokenRadius)
                    .fill(Theme.panelFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.snippetTokenRadius)
                    .strokeBorder(Theme.accent, lineWidth: 1)
            )
            .fixedSize()
    }
}
