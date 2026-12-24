import AppKit
import SwiftUI

/// Design tokens taken from the root search artboard. Cut and Run is always dark.
public enum Theme {
    // Panel
    public static let panelWidth: CGFloat = 760
    public static let panelRadius: CGFloat = 14
    public static let panelFill = Color(hex: "#1f1f22")
    public static let panelBorder = Color(hex: "#3a3a40")
    public static let shadowOpacity: Double = 0.55
    public static let shadowRadius: CGFloat = 40
    public static let shadowY: CGFloat = 30
    public static let divider = Color(hex: "#323237")

    // Search bar
    public static let searchBarHeight: CGFloat = 56
    public static let searchBarPadding: CGFloat = 18
    public static let searchFontSize: CGFloat = 20
    public static let placeholder = Color(hex: "#8e8e96")
    public static let placeholderHex = "#8e8e96"

    // List
    public static let listPaddingTop: CGFloat = 6
    public static let listPaddingHorizontal: CGFloat = 8
    public static let listPaddingBottom: CGFloat = 8
    public static let sectionHeaderHeight: CGFloat = 30
    public static let sectionHeaderFontSize: CGFloat = 12
    public static let rowHeight: CGFloat = 40
    public static let rowRadius: CGFloat = 8
    public static let rowPadding: CGFloat = 10
    public static let rowGap: CGFloat = 12
    public static let rowTitleFontSize: CGFloat = 14
    public static let kindColumnWidth: CGFloat = 88
    public static let kindFontSize: CGFloat = 13
    public static let iconTileSize: CGFloat = 24
    public static let iconTileRadius: CGFloat = 6
    public static let iconGlyphSize: CGFloat = 16
    public static let maxVisibleRows = 9

    // Alias chip and keycaps
    public static let chipFontSize: CGFloat = 12
    public static let chipBorder = Color(hex: "#45454c")
    public static let chipRadius: CGFloat = 5

    // Raised surfaces and calculator card
    public static let raisedSurface = Color(hex: "#2a2a2e")
    public static let calculatorRadius: CGFloat = 10
    public static let calculatorMargin: CGFloat = 8
    public static let calculatorPaddingVertical: CGFloat = 18
    public static let calculatorPaddingHorizontal: CGFloat = 24
    public static let calculatorFontSize: CGFloat = 26
    public static let captionFontSize: CGFloat = 12

    // Footer
    public static let footerHeight: CGFloat = 40
    public static let footerFill = Color(hex: "#232326")
    public static let footerFontSize: CGFloat = 13

    // Ask AI
    public static let aiTint = Color(hex: "#8a3f9c")
    public static let aiNoticeHeight: CGFloat = 36
    public static let aiNoticeFontSize: CGFloat = 12
    public static let aiAnswerHeight: CGFloat = 312
    public static let aiAnswerPaddingTop: CGFloat = 16
    public static let aiAnswerPaddingHorizontal: CGFloat = 22
    public static let aiAnswerFontSize: CGFloat = 14
    public static let aiAnswerLineHeight: CGFloat = 22
    public static let aiAnswerGap: CGFloat = 12
    public static let aiCodeFill = Color(hex: "#18181b")
    public static let aiCodeBorder = Color(hex: "#323237")
    public static let aiCodeRadius: CGFloat = 9
    public static let aiCodeHeaderHeight: CGFloat = 32
    public static let aiCodeHeaderFill = Color(hex: "#2a2a2e")
    public static let aiCodeFontSize: CGFloat = 14
    public static let aiYouRowHeight: CGFloat = 36
    public static let aiYouRowRadius: CGFloat = 8
    public static let aiYouFontSize: CGFloat = 13
    public static let aiFollowUpHeight: CGFloat = 44
    public static let aiFollowUpFontSize: CGFloat = 14
    public static let aiSendSize: CGFloat = 26
    public static let aiSendRadius: CGFloat = 7
    public static let aiSendDisabled = Color(hex: "#45454c")
    public static let aiChipHeight: CGFloat = 28
    public static let aiChipRadius: CGFloat = 7

    // Clipboard history
    public static let clipFilterBarHeight: CGFloat = 38
    public static let clipFilterBarPadding: CGFloat = 10
    public static let clipFilterGap: CGFloat = 4
    public static let clipFilterButtonHeight: CGFloat = 26
    public static let clipFilterButtonPadding: CGFloat = 10
    public static let clipFilterButtonRadius: CGFloat = 6
    public static let clipFilterFontSize: CGFloat = 13
    public static let clipFilterSelectedFill = Color(hex: "#3a3a40")
    public static let clipBodyHeight: CGFloat = 462
    public static let clipNoticeHeight: CGFloat = 36
    public static let clipListWidth: CGFloat = 300
    public static let clipListPaddingVertical: CGFloat = 6
    public static let clipListPaddingHorizontal: CGFloat = 8
    public static let clipRowGap: CGFloat = 10
    public static let clipTimeFontSize: CGFloat = 12
    public static let clipPreviewPaddingTop: CGFloat = 14
    public static let clipPreviewPaddingHorizontal: CGFloat = 16
    public static let clipPreviewPaddingBottom: CGFloat = 10
    public static let clipPreviewGap: CGFloat = 10
    public static let clipBoxRadius: CGFloat = 10
    public static let clipBoxPaddingVertical: CGFloat = 14
    public static let clipBoxPaddingHorizontal: CGFloat = 16
    public static let clipProseFontSize: CGFloat = 14
    public static let clipMonoFontSize: CGFloat = 13
    public static let clipColorHexFontSize: CGFloat = 22
    public static let clipRGBFontSize: CGFloat = 13
    public static let clipDetailRowHeight: CGFloat = 32
    public static let clipDetailFontSize: CGFloat = 13

    // Snippets
    public static let snippetBodyHeight: CGFloat = 440
    public static let snippetListWidth: CGFloat = 300
    public static let snippetPreviewPadding: CGFloat = 16
    public static let snippetHeaderHeight: CGFloat = 28
    public static let snippetNameFontSize: CGFloat = 16
    public static let snippetBoxRadius: CGFloat = 10
    public static let snippetBoxPaddingVertical: CGFloat = 12
    public static let snippetBoxPaddingHorizontal: CGFloat = 14
    public static let snippetMonoFontSize: CGFloat = 13
    public static let snippetLineHeight: CGFloat = 20
    public static let snippetTokenHeight: CGFloat = 18
    public static let snippetTokenRadius: CGFloat = 5
    public static let snippetTokenFontSize: CGFloat = 12
    public static let snippetTokenPadding: CGFloat = 6
    public static let snippetCaptionFontSize: CGFloat = 12
    public static let snippetCaptionHeight: CGFloat = 18
    public static let snippetDetailRowHeight: CGFloat = 28
    public static let snippetDetailFontSize: CGFloat = 13
    public static let snippetEditorFieldRowHeight: CGFloat = 44

    // Window management
    public static let windowBodyHeight: CGFloat = 440
    public static let windowListWidth: CGFloat = 312
    public static let windowPreviewPaddingTop: CGFloat = 24
    public static let windowPreviewPaddingHorizontal: CGFloat = 24
    public static let windowPreviewPaddingBottom: CGFloat = 14
    public static let windowStageHeight: CGFloat = 204
    public static let windowDisplayWidth: CGFloat = 300
    public static let windowDisplayHeight: CGFloat = 190
    public static let windowDisplayRadius: CGFloat = 10
    public static let windowDisplayBorderWidth: CGFloat = 2
    public static let windowDisplayBorder = Color(hex: "#5a5a62")
    public static let windowDisplayFill = Color(hex: "#17171a")
    public static let windowDisplayInset: CGFloat = 5
    public static let windowRegionRadius: CGFloat = 6
    public static let windowStandWidth: CGFloat = 34
    public static let windowStandHeight: CGFloat = 8
    public static let windowStandFill = Color(hex: "#3a3a40")
    public static let windowBaseWidth: CGFloat = 92
    public static let windowBaseHeight: CGFloat = 4
    public static let windowBaseRadius: CGFloat = 2
    public static let windowBaseFill = Color(hex: "#5a5a62")
    public static let windowMiniWidth: CGFloat = 170
    public static let windowMiniHeight: CGFloat = 108
    public static let windowMiniRadius: CGFloat = 8
    public static let windowMiniRegion = CGRect(x: 26, y: 16, width: 88, height: 62)
    public static let windowMiniRegionRadius: CGFloat = 5
    public static let windowMiniOutline = Color(hex: "#8e8e96")
    public static let windowTitleFontSize: CGFloat = 16
    public static let windowTitleGap: CGFloat = 18
    public static let windowDetailRowHeight: CGFloat = 32
    public static let windowDetailFontSize: CGFloat = 13
    public static let windowGlyphWidth: CGFloat = 22
    public static let windowGlyphHeight: CGFloat = 16

    // Settings
    public static let settingsWidth: CGFloat = 520
    public static let settingsHeight: CGFloat = 560

    // Text and accent
    public static let primaryText = Color(hex: "#f2f2f3")
    public static let secondaryText = Color(hex: "#a1a1a8")
    public static let accent = Color(hex: "#0A64D6")
    public static let selectedSecondaryText = Color.white
    public static let selectedChipBorder = Color.white.opacity(0.55)
}

extension Color {
    /// Creates a colour from `#rrggbb` or `rrggbb`. Invalid input yields black.
    public init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        let value = UInt64(text, radix: 16) ?? 0
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xff) / 255,
            green: Double((value >> 8) & 0xff) / 255,
            blue: Double(value & 0xff) / 255,
            opacity: 1
        )
    }
}

extension NSColor {
    convenience init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        let value = UInt64(text, radix: 16) ?? 0
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1
        )
    }
}
