import CoreGraphics
import Foundation

/// A place to put the frontmost window. Regions are fractions of the display's visible frame.
public enum WindowLayout: String, CaseIterable, Hashable, Codable, Sendable {
    case leftHalf = "left-half"
    case rightHalf = "right-half"
    case topHalf = "top-half"
    case bottomHalf = "bottom-half"
    case maximize
    case center
    case topLeft = "top-left"
    case topRight = "top-right"
    case bottomLeft = "bottom-left"
    case bottomRight = "bottom-right"
    case firstThird = "first-third"
    case centerThird = "center-third"
    case lastThird = "last-third"
    case firstTwoThirds = "first-two-thirds"
    case lastTwoThirds = "last-two-thirds"
    case nextDisplay = "next-display"
    case restore

    public var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .maximize: return "Maximize"
        case .center: return "Center"
        case .topLeft: return "Top Left Quarter"
        case .topRight: return "Top Right Quarter"
        case .bottomLeft: return "Bottom Left Quarter"
        case .bottomRight: return "Bottom Right Quarter"
        case .firstThird: return "First Third"
        case .centerThird: return "Center Third"
        case .lastThird: return "Last Third"
        case .firstTwoThirds: return "First Two Thirds"
        case .lastTwoThirds: return "Last Two Thirds"
        case .nextDisplay: return "Next Display"
        case .restore: return "Restore"
        }
    }

    public var summary: String {
        switch self {
        case .leftHalf: return "Fills the left half of the display"
        case .rightHalf: return "Fills the right half of the display"
        case .topHalf: return "Fills the top half of the display"
        case .bottomHalf: return "Fills the bottom half of the display"
        case .maximize: return "Fills the whole display, keeping the Dock visible"
        case .center: return "Keeps the window size and centers it"
        case .topLeft: return "Fills the top left quarter of the display"
        case .topRight: return "Fills the top right quarter of the display"
        case .bottomLeft: return "Fills the bottom left quarter of the display"
        case .bottomRight: return "Fills the bottom right quarter of the display"
        case .firstThird: return "Fills the first third of the display"
        case .centerThird: return "Fills the center third of the display"
        case .lastThird: return "Fills the last third of the display"
        case .firstTwoThirds: return "Fills the first two thirds of the display"
        case .lastTwoThirds: return "Fills the last two thirds of the display"
        case .nextDisplay: return "Moves the window to the next display, same position"
        case .restore: return "Returns the window to its size before the last layout"
        }
    }

    public var defaultHotKey: HotKey {
        let controlOption: HotKey.Modifiers = [.control, .option]
        switch self {
        case .leftHalf: return HotKey(keyCode: 123, modifiers: controlOption, keyLabel: "Left")
        case .rightHalf: return HotKey(keyCode: 124, modifiers: controlOption, keyLabel: "Right")
        case .topHalf: return HotKey(keyCode: 126, modifiers: controlOption, keyLabel: "Up")
        case .bottomHalf: return HotKey(keyCode: 125, modifiers: controlOption, keyLabel: "Down")
        case .maximize: return HotKey(keyCode: 36, modifiers: controlOption, keyLabel: "Return")
        case .center: return HotKey(keyCode: 8, modifiers: controlOption, keyLabel: "C")
        case .topLeft: return HotKey(keyCode: 32, modifiers: controlOption, keyLabel: "U")
        case .topRight: return HotKey(keyCode: 34, modifiers: controlOption, keyLabel: "I")
        case .bottomLeft: return HotKey(keyCode: 38, modifiers: controlOption, keyLabel: "J")
        case .bottomRight: return HotKey(keyCode: 40, modifiers: controlOption, keyLabel: "K")
        case .firstThird: return HotKey(keyCode: 2, modifiers: controlOption, keyLabel: "D")
        case .centerThird: return HotKey(keyCode: 3, modifiers: controlOption, keyLabel: "F")
        case .lastThird: return HotKey(keyCode: 5, modifiers: controlOption, keyLabel: "G")
        case .firstTwoThirds: return HotKey(keyCode: 14, modifiers: controlOption, keyLabel: "E")
        case .lastTwoThirds: return HotKey(keyCode: 17, modifiers: controlOption, keyLabel: "T")
        case .nextDisplay: return HotKey(keyCode: 124, modifiers: [.control, .option, .command], keyLabel: "Right")
        case .restore: return HotKey(keyCode: 51, modifiers: controlOption, keyLabel: "Delete")
        }
    }

    public var alias: String? {
        switch self {
        case .leftHalf: return "wl"
        case .rightHalf: return "wr"
        case .topHalf: return "wt"
        case .bottomHalf: return "wb"
        case .maximize: return "wm"
        case .center: return "wc"
        case .nextDisplay: return "wn"
        case .restore: return "wu"
        default: return nil
        }
    }

    public var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .maximize: return "rectangle.inset.filled"
        case .center: return "macwindow"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds:
            return "rectangle.split.3x1"
        case .nextDisplay: return "display.2"
        case .restore: return "arrow.uturn.backward"
        }
    }

    public var commandID: String {
        "macey.window.\(rawValue)"
    }

    /// x, y, width and height as fractions of the visible frame; nil for layouts without a fixed region.
    public var region: CGRect? {
        let third = 1.0 / 3.0
        let twoThirds = 2.0 / 3.0
        switch self {
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .firstThird: return CGRect(x: 0, y: 0, width: third, height: 1)
        case .centerThird: return CGRect(x: third, y: 0, width: third, height: 1)
        case .lastThird: return CGRect(x: twoThirds, y: 0, width: third, height: 1)
        case .firstTwoThirds: return CGRect(x: 0, y: 0, width: twoThirds, height: 1)
        case .lastTwoThirds: return CGRect(x: third, y: 0, width: twoThirds, height: 1)
        case .center, .nextDisplay, .restore: return nil
        }
    }

    /// The regions a repeated layout steps through. Halves have three, anchored to the layout's edge and sized
    /// 1/2, 2/3 and 1/3 along the split axis; other layouts have their `region`, or none.
    public var cycleRegions: [CGRect] {
        guard let region else { return [] }
        let third = 1.0 / 3.0
        let twoThirds = 2.0 / 3.0
        switch self {
        case .leftHalf:
            return [region] + [twoThirds, third].map { CGRect(x: 0, y: 0, width: $0, height: 1) }
        case .rightHalf:
            return [
                region,
                CGRect(x: third, y: 0, width: twoThirds, height: 1),
                CGRect(x: twoThirds, y: 0, width: third, height: 1),
            ]
        case .topHalf:
            return [region] + [twoThirds, third].map { CGRect(x: 0, y: 0, width: 1, height: $0) }
        case .bottomHalf:
            return [
                region,
                CGRect(x: 0, y: third, width: 1, height: twoThirds),
                CGRect(x: 0, y: twoThirds, width: 1, height: third),
            ]
        default:
            return [region]
        }
    }

    /// The region drawn in previews and list glyphs; nil for Next Display.
    public var previewRegion: CGRect? {
        if let region { return region }
        switch self {
        case .center: return CGRect(x: 0.22, y: 0.17, width: 0.56, height: 0.66)
        case .restore: return CGRect(x: 0.08, y: 0.1, width: 0.48, height: 0.56)
        default: return nil
        }
    }
}

/// How layouts tile windows. The defaults leave no gap and give a repeated layout the same size.
public struct WindowTiling: Hashable, Sendable {
    public static let maxGap = 64

    /// Points between tiled windows and around them, 0...maxGap.
    public let gap: Int
    public let cyclesSizes: Bool

    public init(gap: Int = 0, cyclesSizes: Bool = false) {
        self.gap = min(max(gap, 0), Self.maxGap)
        self.cyclesSizes = cyclesSizes
    }
}

/// A screen in Accessibility coordinates: origin at the primary display's top left, y grows down.
public struct WindowDisplay: Hashable, Codable, Sendable {
    public let name: String
    public let frame: CGRect
    public let visibleFrame: CGRect

    public init(name: String, frame: CGRect, visibleFrame: CGRect) {
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// The displays and the one holding the target window.
public struct WindowDisplayContext: Hashable, Sendable {
    public let displays: [WindowDisplay]
    public let currentIndex: Int

    public init(displays: [WindowDisplay], currentIndex: Int) {
        self.displays = displays
        self.currentIndex = currentIndex
    }
}

/// Window frame arithmetic. Every rect is in Accessibility coordinates.
public enum WindowGeometry {
    /// Converts between AppKit (y up from the primary display's bottom) and Accessibility coordinates.
    public static func flipped(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// The display sharing the largest area with the window, 0 when none does, nil without displays.
    public static func displayIndex(of window: CGRect, in displays: [WindowDisplay]) -> Int? {
        guard !displays.isEmpty else { return nil }
        var best = 0
        var bestArea: CGFloat = 0
        for (index, display) in displays.enumerated() {
            let overlap = display.frame.intersection(window)
            guard !overlap.isNull else { continue }
            let area = overlap.width * overlap.height
            if area > bestArea {
                bestArea = area
                best = index
            }
        }
        return best
    }

    /// The display after `index`, left to right then top to bottom, wrapping; nil under two displays.
    public static func nextDisplayIndex(after index: Int, in displays: [WindowDisplay]) -> Int? {
        guard displays.count >= 2, displays.indices.contains(index) else { return nil }
        let order = displays.indices.sorted { lhs, rhs in
            let a = displays[lhs].visibleFrame
            let b = displays[rhs].visibleFrame
            if a.minX != b.minX { return a.minX < b.minX }
            return a.minY < b.minY
        }
        guard let position = order.firstIndex(of: index) else { return nil }
        return order[(position + 1) % order.count]
    }

    /// The frame `layout` gives `window`, or nil when it has no target (Restore, no displays, one display
    /// for Next Display). `step` picks one of the layout's `cycleRegions`, wrapping. Next Display ignores the gap.
    public static func target(
        for layout: WindowLayout,
        window: CGRect,
        displays: [WindowDisplay],
        tiling: WindowTiling = WindowTiling(),
        step: Int = 0
    ) -> CGRect? {
        guard let index = displayIndex(of: window, in: displays) else { return nil }
        let visible = displays[index].visibleFrame

        let gap = CGFloat(tiling.gap)

        let regions = layout.cycleRegions
        if !regions.isEmpty {
            let region = regions[step % regions.count]
            // Half the gap comes off the display and half off each tile, so margins and spacing both equal it.
            let half = gap / 2
            let area = visible.insetBy(dx: half, dy: half)
            let x0 = (area.minX + region.minX * area.width + half).rounded()
            let x1 = (area.minX + (region.minX + region.width) * area.width - half).rounded()
            let y0 = (area.minY + region.minY * area.height + half).rounded()
            let y1 = (area.minY + (region.minY + region.height) * area.height - half).rounded()
            return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        }

        switch layout {
        case .center:
            let area = visible.insetBy(dx: gap, dy: gap)
            let width = min(window.width, area.width)
            let height = min(window.height, area.height)
            return CGRect(
                x: (area.minX + (area.width - width) / 2).rounded(),
                y: (area.minY + (area.height - height) / 2).rounded(),
                width: width,
                height: height
            )
        case .nextDisplay:
            guard let nextIndex = nextDisplayIndex(after: index, in: displays) else { return nil }
            return scaled(window, from: visible, to: displays[nextIndex].visibleFrame)
        default:
            return nil
        }
    }

    /// Where a frame saved on `display` belongs now: unchanged while a display has the same frame, otherwise
    /// scaled onto the display with the saved name, or the first one. nil only without displays.
    public static func restoredFrame(
        _ frame: CGRect, savedOn display: WindowDisplay, displays: [WindowDisplay]
    ) -> CGRect? {
        guard let first = displays.first else { return nil }
        if displays.contains(where: { $0.frame == display.frame }) { return frame }
        let target = displays.first { $0.name == display.name } ?? first
        // Rounding the position and size separately can reach one point past the edge.
        return scaled(frame, from: display.visibleFrame, to: target.visibleFrame).intersection(target.visibleFrame)
    }

    /// The window at the same relative position and size in another visible frame, kept inside it.
    private static func scaled(_ window: CGRect, from visible: CGRect, to next: CGRect) -> CGRect {
        let scaleX = visible.width > 0 ? next.width / visible.width : 1
        let scaleY = visible.height > 0 ? next.height / visible.height : 1
        let width = min(window.width * scaleX, next.width)
        let height = min(window.height * scaleY, next.height)
        var x = next.minX + (window.minX - visible.minX) * scaleX
        var y = next.minY + (window.minY - visible.minY) * scaleY
        x = min(max(x, next.minX), next.maxX - width)
        y = min(max(y, next.minY), next.maxY - height)
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    /// Where the layout puts the window, for the preview's Display row.
    public static func displayLabel(for layout: WindowLayout, context: WindowDisplayContext?) -> String {
        guard let context, context.displays.indices.contains(context.currentIndex) else { return "Unknown" }
        let current = context.displays[context.currentIndex].name
        guard layout == .nextDisplay else { return current }
        if let next = nextDisplayIndex(after: context.currentIndex, in: context.displays) {
            return "\(current) to \(context.displays[next].name)"
        }
        return "\(current), no other display"
    }
}
