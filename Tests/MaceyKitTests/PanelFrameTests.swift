import AppKit
@testable import MaceyKit
import Testing

struct PanelFrameTests {
    @Test func quarterDownOnALargeScreen() {
        let visible = NSRect(x: 0, y: 70, width: 1440, height: 805)
        let short = PanelController.frame(in: visible, height: 98)
        #expect(short.origin.x == 340)
        #expect(short.width == 760)
        #expect(short.origin.y == 575.75)
        #expect(PanelController.frame(in: visible, height: 598).origin.y == 75.75)
        #expect(PanelController.frame(in: visible, height: 634).origin.y == 70)
    }

    @Test func raisedToTheVisibleBottom() {
        let visible = NSRect(x: 0, y: 70, width: 1280, height: 705)
        #expect(PanelController.frame(in: visible, height: 598).origin.y == 70)
    }

    @Test func topWinsOnAShortScreen() {
        let visible = NSRect(x: 0, y: 0, width: 1280, height: 500)
        let frame = PanelController.frame(in: visible, height: 598)
        #expect(frame.origin.y == -98)
        #expect(frame.maxY == 500)
    }
}
