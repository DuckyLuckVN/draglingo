import AppKit

/// Where and how large to draw a translation over the original text.
public struct LensPlacement: Equatable, Sendable {
    /// In points, origin at the top left of the captured area.
    public let rect: CGRect
    public let fontSize: CGFloat
}

public enum LensLayout {
    static let minimumFontSize: CGFloat = 7

    /// `boxes` are the original text areas and `clear` the plain background around each,
    /// in points with a top-left origin.
    public static func place(_ texts: [String], over boxes: [CGRect], lineHeights: [CGFloat], within clear: [CGRect],
                             styles: [TextStyle], in canvas: CGSize) -> [LensPlacement] {
        texts.indices.map { index in
            // Measured heights vary with the letters, so similar lines share one size.
            let similar = lineHeights.filter { abs($0 - lineHeights[index]) <= lineHeights[index] * 0.2 }.sorted()
            let others = boxes.indices.filter { $0 != index }.map { boxes[$0] }
            return place(texts[index], over: boxes[index], isWrapped: boxes[index].height > lineHeights[index] * 1.5,
                         lineHeight: similar[similar.count / 2], within: clear[index], style: styles[index], avoiding: others, in: canvas)
        }
    }

    /// Prefers the original lines, then uses free space below, shrinking as needed.
    private static func place(_ text: String, over box: CGRect, isWrapped: Bool, lineHeight: CGFloat, within clear: CGRect,
                              style: TextStyle, avoiding others: [CGRect], in canvas: CGSize) -> LensPlacement {
        let nextColumn = others.filter { $0.minX >= box.maxX && $0.minY < box.maxY && $0.maxY > box.minY }.map { $0.minX - 6 }.min()
        let right = min(nextColumn ?? .infinity, clear.maxX - lineHeight * 0.3, canvas.width - 4)
        let previousColumn = others.filter { $0.maxX <= box.minX && $0.minY < box.maxY && $0.maxY > box.minY }.map { $0.maxX + 6 }.max()
        let left = max(previousColumn ?? 0, clear.minX + lineHeight * 0.3, 4)
        let wide = switch style.alignment {
        case .left: max(box.width, right - box.minX)
        // As far as both sides allow, so the middle stays put.
        case .center: max(box.width, 2 * min(box.midX - left, right - box.midX))
        case .right: box.width + 2
        }
        func x(_ width: CGFloat) -> CGFloat { style.alignment == .center ? box.midX - width / 2 : box.minX }
        let nextRow = others.filter { $0.minY >= box.midY && $0.minX < x(wide) + wide && $0.maxX > x(wide) }.map { $0.minY - 2 }.min()
        let tall = max(box.height, min(nextRow ?? .infinity, clear.maxY, canvas.height - 2) - box.minY)

        let base = max(lineHeight * 0.84, minimumFontSize)
        let attempts: [(size: CGSize, smallest: CGFloat)] = [
            (CGSize(width: isWrapped ? box.width + 2 : wide, height: min(box.height * 1.15, tall)), base * 0.75),
            (CGSize(width: wide, height: tall), minimumFontSize),
        ]
        for attempt in attempts {
            var fontSize = base
            while fontSize >= max(attempt.smallest, minimumFontSize) {
                let needed = measure(text, font: style.font(size: fontSize), width: attempt.size.width)
                if needed.width <= attempt.size.width, needed.height <= attempt.size.height {
                    return LensPlacement(rect: CGRect(origin: CGPoint(x: x(needed.width), y: box.minY), size: needed).union(box), fontSize: fontSize)
                }
                fontSize -= 0.5
            }
        }
        return LensPlacement(rect: CGRect(x: x(wide), y: box.minY, width: wide, height: tall), fontSize: minimumFontSize)
    }

    private static func measure(_ text: String, font: NSFont, width: CGFloat) -> CGSize {
        let size = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        ).size
        return CGSize(width: size.width.rounded(.up) + 1, height: size.height.rounded(.up))
    }
}
