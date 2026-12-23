import XCTest
@testable import MenuStatApp

final class PanelLayoutTests: XCTestCase {
    private func assertPanel(
        visible: CGRect, anchorMinY: CGFloat, expectedHeight: CGFloat, file: StaticString = #filePath, line: UInt = #line
    ) {
        let anchor = CGRect(x: visible.midX - 30, y: anchorMinY, width: 60, height: 24)
        let frame = PanelLayout.frame(anchor: anchor, visibleFrame: visible)

        XCTAssertEqual(frame.width, 640, file: file, line: line)
        XCTAssertEqual(frame.height, expectedHeight, file: file, line: line)
        XCTAssertEqual(frame.midX, anchor.midX, file: file, line: line)
        // Six points below the menu bar, whether or not it takes space from the visible frame.
        XCTAssertEqual(frame.maxY, min(anchorMinY, visible.maxY) - 6, file: file, line: line)
        XCTAssertTrue(visible.contains(frame), "\(frame) is not inside \(visible)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, visible.minY + 8, file: file, line: line)
    }

    func testSmallLaptopWithDock() {
        assertPanel(visible: CGRect(x: 0, y: 70, width: 1280, height: 705), anchorMinY: 775, expectedHeight: 681)
    }

    func testLargerLaptop() {
        assertPanel(visible: CGRect(x: 0, y: 0, width: 1512, height: 944), anchorMinY: 944, expectedHeight: 720)
    }

    func testOffsetExternalDisplay() {
        assertPanel(visible: CGRect(x: 1512, y: -200, width: 2560, height: 1415), anchorMinY: 1215, expectedHeight: 720)
    }

    func testAutoHiddenMenuBar() {
        assertPanel(visible: CGRect(x: 0, y: 0, width: 1280, height: 740), anchorMinY: 716, expectedHeight: 702)
    }

    func testStaysInsideTheScreenEdges() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let atRight = PanelLayout.frame(anchor: CGRect(x: 1490, y: 944, width: 20, height: 24), visibleFrame: visible)
        let atLeft = PanelLayout.frame(anchor: CGRect(x: 0, y: 944, width: 20, height: 24), visibleFrame: visible)

        XCTAssertEqual(atRight.maxX, visible.maxX - 8)
        XCTAssertEqual(atLeft.minX, visible.minX + 8)
    }

    func testWithoutAnAnchorGoesToTheTopRight() {
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)
        let frame = PanelLayout.frame(anchor: nil, visibleFrame: visible)

        XCTAssertEqual(frame, CGRect(x: 864, y: 218, width: 640, height: 720))
    }

    func testNarrowScreenShrinksTheWidth() {
        let frame = PanelLayout.frame(anchor: nil, visibleFrame: CGRect(x: 0, y: 0, width: 600, height: 500))

        XCTAssertEqual(frame.width, 584)
        XCTAssertEqual(frame.minX, 8)
        XCTAssertEqual(frame.height, 476)
    }
}
