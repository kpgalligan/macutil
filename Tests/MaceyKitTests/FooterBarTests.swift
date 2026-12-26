import MaceyCore
@testable import MaceyKit
import SwiftUI
import Testing

/// Renders the footer at the panel width, where its stacks have to share the space.
@MainActor
struct FooterBarTests {
    private func footer(primary: String, alternate: String) -> FooterBar {
        let action = ResultAction(id: "terminal", title: "Open in Terminal", effect: .openSettings)
        return FooterBar(
            screenTitle: "Browse Folders",
            primaryTitle: primary,
            alternateTitle: alternate,
            shortcuts: [ScreenShortcut(key: "t", title: "Terminal", action: action)]
        )
    }

    private func idealWidth(_ footer: FooterBar) -> CGFloat {
        NSHostingView(rootView: footer.fixedSize()).fittingSize.width
    }

    /// The rendered pixel columns, one per point, top to bottom.
    private func columns(_ view: some View) throws -> [[UInt8]] {
        let image = try #require(ImageRenderer(content: view).cgImage)
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var columns = [[UInt8]](repeating: [], count: width)
        for y in 0..<height {
            for x in 0..<width {
                let start = (y * width + x) * 4
                columns[x] += pixels[start..<(start + 4)]
            }
        }
        return columns
    }

    /// The indices of the columns that are not plain background.
    private func inked(_ columns: [[UInt8]]) -> [Int] {
        columns.indices.filter { differs(columns[$0], columns[0]) }
    }

    /// Ignores the slight dithering that varies between renders.
    private func differs(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
        zip(lhs, rhs).contains { abs(Int($0) - Int($1)) > 8 }
    }

    @Test(arguments: ["Open Folder", "Open File"])
    func hintsKeepTheirTitlesAtThePanelWidth(primary: String) throws {
        let footer = footer(primary: primary, alternate: "Finder")
        let ideal = idealWidth(footer)
        #expect(ideal <= Theme.panelWidth)
        // With room to spare nothing is truncated. The hints are everything right of the widest gap.
        let roomy = try columns(footer.frame(width: 1200))
        let ink = inked(roomy)
        let gap = try #require(zip(ink, ink.dropFirst()).max { $0.1 - $0.0 < $1.1 - $1.0 })
        let hints = roomy.suffix(from: gap.1)
        #expect(hints.count > 400)
        let panel = try columns(footer.frame(width: Theme.panelWidth))
        #expect(panel.count == Int(Theme.panelWidth))
        let changed = zip(panel.suffix(hints.count), hints).filter { differs($0, $1) }.count
        #expect(changed == 0, "columns that differ from the untruncated hints")
    }

    @Test func hintsThatDoNotFitAreTruncatedInsideThePanel() throws {
        let footer = footer(primary: "Open Folder", alternate: "Open the enclosing folder in Finder")
        #expect(idealWidth(footer) > Theme.panelWidth)
        let host = NSHostingView(rootView: footer.frame(maxWidth: Theme.panelWidth))
        #expect(host.fittingSize.width <= Theme.panelWidth)
        let ink = inked(try columns(footer.frame(width: Theme.panelWidth)))
        // The footer's side padding stays blank.
        #expect(try #require(ink.first) >= 13)
        #expect(try #require(ink.last) <= Int(Theme.panelWidth) - 14)
    }
}
