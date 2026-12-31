import AppKit

/// Shape measurements of one line of text, used to guess its style.
struct InkMeasure {
    /// Average stroke width divided by the text height.
    let thickness: Double
    /// Horizontal lean per unit of height; about 0.2 for italics.
    let slant: Double
    /// Height of the inked rows, in pixels.
    let height: Double

    init?(of line: TextLine, in image: CGImage, colors: TextColors) {
        let area = line.box.insetBy(dx: -2, dy: -2).integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let contrast = colors.text.distance(to: colors.background)
        guard contrast > 0.1, let pixels = Pixels(image, in: area) else { return nil }
        var coverage: [Float] = []
        coverage.reserveCapacity(pixels.width * pixels.height)
        for y in 0..<pixels.height {
            for x in 0..<pixels.width { coverage.append(Float(min(1, pixels[x, y].distance(to: colors.background) / contrast))) }
        }
        self.init(coverage: coverage, width: pixels.width, height: pixels.height)
    }

    /// `coverage` is 0 for background and 1 for ink, row by row from the top.
    init?(coverage: [Float], width: Int, height rows: Int) {
        guard width > 4, rows > 4, coverage.count == width * rows else { return nil }
        let rowInk = (0..<rows).map { y in coverage[(y * width)..<((y + 1) * width)].reduce(0, +) }
        guard let peak = rowInk.max(), peak > 1,
              let top = rowInk.firstIndex(where: { $0 > peak * 0.04 }), let bottom = rowInk.lastIndex(where: { $0 > peak * 0.04 }),
              bottom - top > 4 else { return nil }
        height = Double(bottom - top + 1)

        var area = 0.0, edge = 0.0
        for y in top..<bottom {
            for x in 0..<(width - 1) {
                let here = coverage[y * width + x]
                let dx = coverage[y * width + x + 1] - here, dy = coverage[(y + 1) * width + x] - here
                area += Double(here)
                edge += Double((dx * dx + dy * dy).squareRoot())
            }
        }
        guard edge > 0 else { return nil }
        thickness = 2 * area / edge / height

        // Straightening the lean lines up the stems, which makes the column sums spiky.
        var best = (slant: 0.0, score: 0.0)
        for step in -4...16 {
            let slant = Double(step) * 0.025
            var columns = [Double](repeating: 0, count: width + rows)
            for y in top...bottom {
                let shift = Double(bottom - y) * slant
                for x in 0..<width where coverage[y * width + x] > 0.05 {
                    let position = Double(x) - shift + Double(rows) / 2
                    let column = Int(position.rounded(.down)), part = position - position.rounded(.down)
                    guard column >= 0, column + 1 < columns.count else { continue }
                    columns[column] += Double(coverage[y * width + x]) * (1 - part)
                    columns[column + 1] += Double(coverage[y * width + x]) * part
                }
            }
            let score = zip(columns, columns.dropFirst()).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }
            if score > best.score { best = (slant, score) }
        }
        slant = best.slant
    }

    /// The same text drawn with the system font at the same height, for comparison.
    static func reference(_ text: String, weight: NSFont.Weight, height: Double) -> InkMeasure? {
        guard let first = drawn(text, weight: weight, size: height) else { return nil }
        return drawn(text, weight: weight, size: height * height / first.height)
    }

    private static func drawn(_ text: String, weight: NSFont.Weight, size: Double) -> InkMeasure? {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: NSColor.white,
        ]))
        let width = Int(CTLineGetTypographicBounds(line, nil, nil, nil)) + 8, height = Int(size * 1.8) + 8
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.textPosition = CGPoint(x: 4, y: size * 0.5)
        CTLineDraw(line, context)
        let bytes = UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: width * height)
        return InkMeasure(coverage: bytes.map { Float($0) / 255 }, width: width, height: height)
    }
}
