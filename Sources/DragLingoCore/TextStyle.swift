import AppKit

/// How the original text looks, so its translation can look the same.
public struct TextStyle: Equatable, Codable, Sendable {
    public enum Alignment: String, Codable, Sendable { case left, center, right }

    public var isBold = false
    public var isItalic = false
    public var alignment = Alignment.left

    public init(isBold: Bool = false, isItalic: Bool = false, alignment: Alignment = .left) {
        self.isBold = isBold
        self.isItalic = isItalic
        self.alignment = alignment
    }

    public func font(size: CGFloat) -> NSFont {
        let font = NSFont.systemFont(ofSize: size, weight: isBold ? .bold : .regular)
        return isItalic ? NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) : font
    }

    /// Judges the whole block, so one bold word does not make a sentence bold.
    public static func detect(_ block: TextBlock, in image: CGImage, colors: TextColors) -> TextStyle {
        var bold = 0, italic = 0, total = 0
        // A few lines are enough, and keep long pages fast.
        for line in block.lines.prefix(3) {
            guard let ink = InkMeasure(of: line, in: image, colors: colors),
                  let regular = InkMeasure.reference(line.text, weight: .regular, height: ink.height),
                  let heavy = InkMeasure.reference(line.text, weight: .bold, height: ink.height),
                  heavy.thickness > regular.thickness else { continue }
            let letters = line.text.filter(\.isLetter).count
            total += letters
            // Limits measured on common fonts: high enough that regular text never counts as bold.
            if (ink.thickness - regular.thickness) / (heavy.thickness - regular.thickness) > 0.45 { bold += letters }
            // A short word has too few stems to judge its lean.
            if letters >= 4, ink.slant - regular.slant > 0.15 { italic += letters }
        }
        return TextStyle(isBold: bold * 2 > total, isItalic: italic * 2 > total, alignment: alignment(of: block))
    }

    /// Whether a single line sits in the middle of a button, with `clear` its plain background.
    /// Space that runs to the edge of the picture says nothing about where the middle is.
    public static func isCenteredLabel(_ block: TextBlock, within clear: CGRect, imageWidth: CGFloat) -> Bool {
        guard block.lines.count == 1, clear.minX > 0, clear.maxX < imageWidth else { return false }
        let left = block.box.minX - clear.minX, right = clear.maxX - block.box.maxX
        return min(left, right) > block.lineHeight * 0.2 && abs(left - right) < block.lineHeight * 0.5
    }

    static func alignment(of block: TextBlock) -> Alignment {
        guard block.lines.count > 1 else { return .left }
        func spread(_ edge: (CGRect) -> CGFloat) -> CGFloat {
            let values = block.lines.map { edge($0.box) }
            return values.max()! - values.min()!
        }
        let even = block.lineHeight * 0.4
        guard spread(\.minX) > block.lineHeight * 0.6 else { return .left }
        if spread(\.midX) < even { return .center }
        return spread(\.maxX) < even ? .right : .left
    }
}
