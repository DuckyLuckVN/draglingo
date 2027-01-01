import CoreGraphics

/// Where the toolbar goes, next to the selected area.
public enum ToolbarPosition: String, CaseIterable, Codable, Sendable {
    case topLeft, topCenter, topRight, bottomLeft, bottomCenter, bottomRight

    var isTop: Bool { [.topLeft, .topCenter, .topRight].contains(self) }
}

public enum Attachment {
    /// Places a toolbar or card next to the selection: on the chosen side, else the other, else inside it.
    /// All in screen coordinates (bottom-left origin).
    public static func frame(size: CGSize, near selection: CGRect, in visible: CGRect, at position: ToolbarPosition = .bottomCenter,
                             gap: CGFloat = 10) -> CGRect {
        let wantedX = switch position {
        case .topLeft, .bottomLeft: selection.minX
        case .topCenter, .bottomCenter: selection.midX - size.width / 2
        case .topRight, .bottomRight: selection.maxX - size.width
        }
        let x = max(visible.minX + gap, min(wantedX, visible.maxX - gap - size.width))
        let below = selection.minY - gap - size.height, above = selection.maxY + gap
        let fitsBelow = below >= visible.minY, fitsAbove = above + size.height <= visible.maxY
        let y = if position.isTop {
            fitsAbove ? above : fitsBelow ? below : min(selection.maxY, visible.maxY) - gap - size.height
        } else {
            fitsBelow ? below : fitsAbove ? above : max(selection.minY, visible.minY) + gap
        }
        return CGRect(x: x, y: min(y, visible.maxY - size.height), width: size.width, height: size.height)
    }

    /// Places the hint beside the pointer, on whichever side has room.
    public static func hintOrigin(size: CGSize, pointer: CGPoint, in bounds: CGRect, gap: CGFloat = 22) -> CGPoint {
        let right = pointer.x + gap, below = pointer.y - gap - size.height
        return CGPoint(x: right + size.width <= bounds.maxX ? right : max(bounds.minX, pointer.x - gap - size.width),
                       y: below >= bounds.minY ? below : min(pointer.y + gap, bounds.maxY - size.height))
    }
}
