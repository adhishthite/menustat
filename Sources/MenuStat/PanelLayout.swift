import CoreGraphics

/// Where the details panel goes on a screen. All values are in AppKit screen coordinates (origin at the bottom left).
enum PanelLayout {
    static let maximumSize = CGSize(width: 640, height: 720)
    /// Space between the menu bar and the panel.
    static let gap: CGFloat = 6
    /// Space kept to the screen edges.
    static let margin: CGFloat = 8

    /// `anchor` is the status button. Without it, the panel goes to the top right corner.
    static func frame(anchor: CGRect?, visibleFrame: CGRect) -> CGRect {
        let width = min(maximumSize.width, visibleFrame.width - margin * 2)
        let top = min(anchor?.minY ?? visibleFrame.maxY, visibleFrame.maxY) - gap
        let height = min(maximumSize.height, visibleFrame.height - margin * 3, top - visibleFrame.minY - margin)

        let rightmost = visibleFrame.maxX - width - margin
        let x = anchor.map { min(max($0.midX - width / 2, visibleFrame.minX + margin), rightmost) } ?? rightmost
        return CGRect(x: x, y: top - height, width: width, height: height)
    }
}
