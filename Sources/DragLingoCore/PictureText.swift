import AppKit
import CoreImage

/// Text drawn over a picture, such as in a game or video. It needs more care to read and to cover
/// than text on a plain page, which is never touched by any of this.
public enum PictureText {
    /// Whether the surroundings of `box` are a picture rather than one plain color.
    /// Measured: pages are above 0.9 plain and pictures below 0.55. All boxes have a bottom-left origin.
    static func isOverPicture(_ box: CGRect, in image: CGImage) -> Bool {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = box.insetBy(dx: -box.height * 0.35, dy: -box.height * 0.35).integral.intersection(bounds)
        guard let pixels = Pixels(image, in: area) else { return false }
        let text = box.insetBy(dx: -3, dy: -3)
        var groups: [Int: (count: Int, color: RGB)] = [:], ring: [RGB] = [], change = 0.0
        for y in stride(from: 0, to: pixels.height - 1, by: 2) {
            for x in stride(from: 0, to: pixels.width - 1, by: 2)
            where !text.contains(CGPoint(x: area.minX + CGFloat(x), y: area.maxY - CGFloat(y))) {
                let color = pixels[x, y]
                ring.append(color)
                change += color.distance(to: pixels[x + 1, y + 1])
                groups[Int(color.red * 8) << 8 | Int(color.green * 8) << 4 | Int(color.blue * 8), default: (0, color)].count += 1
            }
        }
        guard ring.count > 20, let common = groups.values.max(by: { $0.count < $1.count })?.color else { return false }
        let plain = ring.filter { $0.distance(to: common) < 0.08 }.count
        return Double(plain) < 0.6 * Double(ring.count) && change / Double(ring.count) > 0.012
    }

    /// Cuts off decorations the reader took for letters: the ends of `box` without the color of the text.
    static func trimmed(_ box: CGRect, in image: CGImage) -> CGRect {
        let area = box.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = Pixels(image, in: area) else { return box }
        let text = TextColors.sample(image, in: box).text
        let step = max(2, Int(area.height / 12))
        let columns = stride(from: 0, to: pixels.width, by: step).map { start -> Double in
            let end = min(start + step, pixels.width)
            var ink = 0
            for x in start..<end { for y in 0..<pixels.height where pixels[x, y].distance(to: text) < 0.2 { ink += 1 } }
            return Double(ink) / Double((end - start) * pixels.height)
        }
        let enough = (columns.max() ?? 0) * 0.14
        guard enough > 0, let first = columns.firstIndex(where: { $0 > enough }), let last = columns.lastIndex(where: { $0 > enough }) else { return box }
        let left = CGFloat(first * step), right = area.width - CGFloat((last + 1) * step)
        // A small gap is part of the letters, and a large one means the color was misjudged.
        let cut = area.height * 0.3...area.height * 1.6, margin = CGFloat(step)
        var result = area
        if cut.contains(left) {
            result.origin.x += left - margin
            result.size.width -= left - margin
        }
        if cut.contains(right) { result.size.width -= right - margin }
        return result
    }

    /// Reads the same line in several sizes and softnesses, since pixel letters are easily mistaken (N for H).
    static func readings(of box: CGRect, in image: CGImage, with reader: (CGImage) throws -> String) rethrows -> [String] {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        // Little room at the sides, or the decoration comes back in.
        let area = box.insetBy(dx: -box.height * 0.1, dy: -box.height * 0.3).integral.intersection(bounds)
        guard area.height > 8, let crop = image.cropping(to: CGRect(x: area.minX, y: bounds.height - area.maxY, width: area.width, height: area.height))
        else { return [] }
        let source = CIImage(cgImage: crop)
        func sized(_ height: CGFloat) -> CIImage {
            source.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: height / box.height])
        }
        func soft(_ amount: CGFloat) -> CIImage {
            source.clampedToExtent().applyingGaussianBlur(sigma: box.height * amount).cropped(to: source.extent)
        }
        return try [sized(32), soft(0.05), sized(24), soft(0.03)].compactMap { version in
            try context.createCGImage(version, from: version.extent.integral).map(reader)
        }
    }

    /// What most readings agree on, preferring real words; on a tie, the earliest.
    /// Measured on 240 game-style lines: exact ones went from 49% to 61%, and none of the clear ones got worse.
    static func best(of readings: [String], first: String, knownWords: (String) -> Double) -> String {
        // Fragments and readings of something else never count.
        let fitting = ([first] + readings).filter { !$0.isEmpty && abs($0.count - first.count) <= max(2, first.count * 2 / 5) }
        let scores = Dictionary(grouping: fitting, by: { $0 }).map { (text: $0, score: Double($1.count) + 1.5 * knownWords($0)) }
        let highest = scores.map(\.score).max()
        let winners = Set(scores.filter { $0.score == highest }.map(\.text))
        return fitting.first(where: winners.contains) ?? first
    }

    /// The share of words that are spelled right in English or Vietnamese, by the Mac's own dictionaries.
    @MainActor static func knownWords(in text: String) -> Double {
        let words = text.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count > 1 }
        let known = words.filter { word in
            ["en", "vi"].contains { language in
                NSSpellChecker.shared.checkSpelling(of: word.lowercased(), startingAt: 0, language: language, wrap: false,
                                                    inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            }
        }
        return words.isEmpty ? 0 : Double(known.count) / Double(words.count)
    }

    /// Joins pieces of one line; wide pixel letters are often read as separate words.
    static func joined(_ lines: [TextLine]) -> [TextLine] {
        var result: [TextLine] = []
        for line in lines {
            if let last = result.last, last.isOverPicture, line.isOverPicture {
                let height = min(last.box.height, line.box.height), gap = line.box.minX - last.box.maxX
                if abs(last.box.midY - line.box.midY) < height * 0.3, gap > -height * 0.3, gap < height * 0.8,
                   max(last.box.height, line.box.height) < height * 1.5 {
                    result[result.count - 1] = TextLine(text: last.text + " " + line.text, box: last.box.union(line.box), isOverPicture: true)
                    continue
                }
            }
            result.append(line)
        }
        return result
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The picture behind the text, softly blurred and without the letters, fading out at the edges.
    /// Covers `box` plus `margin` on each side, in pixels.
    public static func background(behind box: CGRect, in image: CGImage, text: RGB) -> (image: CGImage, area: CGRect)? {
        let height = box.height, margin = height * 0.3
        let area = box.insetBy(dx: -margin, dy: -margin).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = Pixels(image, in: area) else { return nil }
        let size = max(2, Int(height / 12)), width = (pixels.width + size - 1) / size, rows = (pixels.height + size - 1) / size

        // Cells holding letters, and their neighbors with the outline, do not count.
        var hasText = [Bool](repeating: false, count: width * rows)
        for y in 0..<pixels.height {
            for x in 0..<pixels.width where pixels[x, y].distance(to: text) < 0.25 { hasText[y / size * width + x / size] = true }
        }
        func isNearText(_ x: Int, _ y: Int) -> Bool {
            for v in max(0, y - 1)...min(rows - 1, y + 1) { for u in max(0, x - 1)...min(width - 1, x + 1) where hasText[v * width + u] { return true } }
            return false
        }
        var cells = [SIMD4<Double>](repeating: .zero, count: width * rows)
        for y in 0..<rows {
            for x in 0..<width {
                // Almost nothing, so that text filling everything still leaves a color.
                let weight = isNearText(x, y) ? 1e-6 : 1
                let color = pixels[min(x * size + size / 2, pixels.width - 1), min(y * size + size / 2, pixels.height - 1)]
                cells[y * width + x] = SIMD4(color.red, color.green, color.blue, 1) * weight
            }
        }
        // Spreads the surroundings into the gaps left by the letters.
        for _ in 0..<14 {
            var next = cells
            for y in 0..<rows {
                for x in 0..<width {
                    var sum = SIMD4<Double>.zero
                    for v in max(0, y - 1)...min(rows - 1, y + 1) { for u in max(0, x - 1)...min(width - 1, x + 1) { sum += cells[v * width + u] } }
                    next[y * width + x] = sum / 9
                }
            }
            cells = next
        }
        let fade = Double(margin) / Double(size)
        var bytes = [UInt8](repeating: 0, count: width * rows * 4)
        for y in 0..<rows {
            for x in 0..<width {
                let edge = Double(min(x, y, width - 1 - x, rows - 1 - y))
                let alpha = min(1, edge / max(1, fade)), cell = cells[y * width + x]
                for i in 0..<3 { bytes[(y * width + x) * 4 + i] = UInt8(min(1, cell[i] / cell.w) * alpha * 255) }
                bytes[(y * width + x) * 4 + 3] = UInt8(alpha * 255)
            }
        }
        let made = bytes.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        return made.map { ($0, area) }
    }

    /// Titles and captions sit in the middle; entries of a list share their left edge.
    public static func alignment(of block: TextBlock, among blocks: [TextBlock]) -> TextStyle.Alignment {
        if block.lines.count > 1 { return TextStyle.alignment(of: block) }
        let isInList = blocks.contains { other in
            other.isOverPicture && other.box != block.box && abs(other.box.minX - block.box.minX) < block.lineHeight * 0.3
                && abs(other.box.midX - block.box.midX) > block.lineHeight * 0.3
        }
        return isInList ? .left : .center
    }
}
