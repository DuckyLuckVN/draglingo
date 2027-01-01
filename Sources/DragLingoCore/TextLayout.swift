import CoreGraphics

public struct TextLine: Equatable, Codable, Sendable {
    public let text: String
    /// In pixels, origin at the bottom left (Vision's orientation).
    public let box: CGRect

    /// Drawn over a game, video or photo instead of a plain page.
    public let isOverPicture: Bool

    public init(text: String, box: CGRect, isOverPicture: Bool = false) {
        self.text = text
        self.box = box
        self.isOverPicture = isOverPicture
    }
}

/// One paragraph and where it sits in the image.
public struct TextBlock: Equatable, Codable, Sendable {
    public internal(set) var text: String
    public internal(set) var box: CGRect
    public let lineHeight: CGFloat
    /// The visual lines it was joined from.
    public internal(set) var lines: [TextLine]
    public var isOverPicture: Bool { lines[0].isOverPicture }

    init(_ line: TextLine) {
        text = line.text
        box = line.box
        lineHeight = line.box.height
        lines = [line]
    }
}

public enum TextLayout {
    /// Joins visually wrapped lines into paragraphs; deliberate breaks stay separate.
    public static func blocks(from lines: [TextLine]) -> [TextBlock] {
        var result: [TextBlock] = []
        for (index, line) in lines.enumerated() {
            if index > 0, isWrapped(from: lines[index - 1], to: line, in: lines) {
                result[result.count - 1].text += " " + line.text
                result[result.count - 1].lines.append(line)
                result[result.count - 1].box = result[result.count - 1].box.union(line.box)
            } else {
                result.append(TextBlock(line))
            }
        }
        return result
    }

    private static func isWrapped(from previous: TextLine, to next: TextLine, in lines: [TextLine]) -> Bool {
        let a = previous.box, b = next.box
        let height = min(a.height, b.height)
        guard height > 0, max(a.height, b.height) < height * 1.5 else { return false }

        // Must sit directly below, without a paragraph-sized gap.
        guard b.midY < a.minY + height * 0.25, a.minY - b.maxY < height * 0.9 else { return false }
        guard overlapsHorizontally(a, b), !startsWithBullet(next.text) else { return false }

        // If the next word would have fitted on the previous line, the break was deliberate.
        let columnRight = lines.map(\.box).filter { overlapsHorizontally($0, a) }.map(\.maxX).max() ?? a.maxX
        let firstWord = next.text.prefix { !$0.isWhitespace }
        let characterWidth = b.width / CGFloat(max(next.text.count, 1))
        return a.maxX + CGFloat(firstWord.count + 1) * characterWidth >= columnRight - height * 0.5
    }

    private static func overlapsHorizontally(_ a: CGRect, _ b: CGRect) -> Bool {
        min(a.maxX, b.maxX) > max(a.minX, b.minX)
    }

    private static func startsWithBullet(_ text: String) -> Bool {
        text.range(of: #"^([•·▪◦\-–*]|\d{1,3}[.)])\s"#, options: .regularExpression) != nil
    }
}
