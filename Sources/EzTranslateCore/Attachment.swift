import CoreGraphics

public enum Attachment {
    /// Places a toolbar or card next to the selection: below, else above, else inside it.
    /// All in screen coordinates (bottom-left origin).
    public static func frame(size: CGSize, near selection: CGRect, in visible: CGRect, gap: CGFloat = 10) -> CGRect {
        let x = max(visible.minX + gap, min(selection.midX - size.width / 2, visible.maxX - gap - size.width))
        let below = selection.minY - gap - size.height
        let above = selection.maxY + gap
        let y = if below >= visible.minY { below }
            else if above + size.height <= visible.maxY { above }
            else { max(selection.minY, visible.minY) + gap }
        return CGRect(x: x, y: min(y, visible.maxY - size.height), width: size.width, height: size.height)
    }
}
