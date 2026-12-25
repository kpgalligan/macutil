import AppKit
import MaceyCore
import SwiftUI

/// Sections of 40pt rows. Shows at most nine rows of height, then scrolls with the selection.
struct ResultList: View {
    let sections: [ResultSection]
    let selection: Int
    let onSelect: (Int) -> Void
    let onActivate: (Int) -> Void

    static func contentHeight(for sections: [ResultSection]) -> CGFloat {
        let rows = sections.reduce(0) { $0 + $1.results.count }
        guard rows > 0 else { return 0 }
        let headers = sections.filter { !$0.results.isEmpty }.count
        return Theme.listPaddingTop + Theme.listPaddingBottom
            + CGFloat(headers) * Theme.sectionHeaderHeight
            + CGFloat(rows) * Theme.rowHeight
    }

    static func visibleHeight(for sections: [ResultSection]) -> CGFloat {
        let cap = Theme.listPaddingTop + Theme.listPaddingBottom + CGFloat(Theme.maxVisibleRows) * Theme.rowHeight
        return min(contentHeight(for: sections), cap)
    }

    var body: some View {
        let height = Self.visibleHeight(for: sections)
        if height > 0 {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(indexedSections.enumerated()), id: \.offset) { _, entry in
                            SectionHeader(title: entry.section.title)
                                .id(-1 - entry.start)
                            ForEach(Array(entry.section.results.enumerated()), id: \.element.id) { offset, result in
                                let index = entry.start + offset
                                ResultRow(result: result, selected: index == selection)
                                    .id(index)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                                            onActivate(index)
                                        } else {
                                            onSelect(index)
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
                .frame(height: height)
                .onChange(of: selection, initial: true) { _, newValue in
                    proxy.scrollTo(newValue == 0 ? -1 : newValue)
                }
            }
        }
    }

    private var indexedSections: [(section: ResultSection, start: Int)] {
        var start = 0
        return sections.filter { !$0.results.isEmpty }.map { section in
            defer { start += section.results.count }
            return (section, start)
        }
    }
}

struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: Theme.sectionHeaderFontSize, weight: .semibold))
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
            .padding(.top, 10)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: Theme.sectionHeaderHeight, alignment: .topLeading)
    }
}

struct ResultRow: View {
    let result: SearchResult
    let selected: Bool

    var body: some View {
        let secondary = selected ? Theme.selectedSecondaryText : Theme.secondaryText
        HStack(spacing: Theme.rowGap) {
            IconTile(icon: result.icon)
            Text(result.title)
                .font(.system(size: Theme.rowTitleFontSize, weight: .medium))
                .foregroundStyle(Theme.primaryText)
                .lineLimit(1)
                .layoutPriority(1)
            Text(result.subtitle)
                .font(.system(size: Theme.rowTitleFontSize))
                .foregroundStyle(secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let alias = result.alias {
                Text(alias)
                    .font(.system(size: Theme.chipFontSize, design: .monospaced))
                    .foregroundStyle(secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.chipRadius)
                            .strokeBorder(selected ? Theme.selectedChipBorder : Theme.chipBorder, lineWidth: 1)
                    )
                    .fixedSize()
            }
            Text(result.kind.rawValue)
                .font(.system(size: Theme.kindFontSize))
                .foregroundStyle(secondary)
                .frame(width: Theme.kindColumnWidth, alignment: .trailing)
        }
        .padding(.horizontal, Theme.rowPadding)
        .frame(height: Theme.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius)
                .fill(selected ? Theme.accent : Color.clear)
        )
    }
}

/// `.fileIcon` shows the real Finder icon with no tile; `.symbol` draws a white SF Symbol on a tinted tile.
struct IconTile: View {
    let icon: IconSpec

    var body: some View {
        switch icon {
        case .fileIcon(let url):
            Image(nsImage: IconCache.icon(for: url))
                .resizable()
                .interpolation(.high)
                .frame(width: Theme.iconTileSize, height: Theme.iconTileSize)
        case .symbol(let name, let tintHex):
            RoundedRectangle(cornerRadius: Theme.iconTileRadius)
                .fill(Color(hex: tintHex))
                .frame(width: Theme.iconTileSize, height: Theme.iconTileSize)
                .overlay(
                    Image(systemName: name)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.white)
                        .frame(width: Theme.iconGlyphSize, height: Theme.iconGlyphSize)
                )
        }
    }
}

@MainActor
enum IconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        if let cached = icons[url.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        if icons.count > 500 { icons.removeAll() }
        icons[url.path] = image
        return image
    }
}
