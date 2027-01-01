import CoreGraphics

public struct RGB: Equatable, Codable, Sendable {
    public let red, green, blue: Double // 0...1

    public var isLight: Bool { luminance > 0.45 }

    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    func distance(to other: RGB) -> Double {
        let r = red - other.red, g = green - other.green, b = blue - other.blue
        return (r * r + g * g + b * b).squareRoot()
    }
}

/// Text and background colors sampled from the screenshot, so translations blend in.
public struct TextColors: Equatable, Codable, Sendable {
    public let text: RGB
    public let background: RGB

    /// `box` is in pixels with a bottom-left origin.
    public static func sample(_ image: CGImage, in box: CGRect) -> TextColors {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = box.insetBy(dx: -2, dy: -2).integral.intersection(bounds)
        let flipped = CGRect(x: area.minX, y: bounds.height - area.maxY, width: area.width, height: area.height)
        let width = 160, height = 40
        guard !area.isEmpty, let crop = image.cropping(to: flipped),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return TextColors(text: black, background: white) }
        // Real pixels only: blending would wash out thin text.
        context.interpolationQuality = .none
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Group similar colors; the biggest group is the background.
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var groups: [Int: (count: Double, red: Double, green: Double, blue: Double)] = [:]
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let (r, g, b) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
            var group = groups[(r >> 5) << 6 | (g >> 5) << 3 | b >> 5] ?? (0, 0, 0, 0)
            group.count += 1
            group.red += Double(r); group.green += Double(g); group.blue += Double(b)
            groups[(r >> 5) << 6 | (g >> 5) << 3 | b >> 5] = group
        }
        let colors = groups.values.map { g in
            (count: g.count, color: RGB(red: g.red / g.count / 255, green: g.green / g.count / 255, blue: g.blue / g.count / 255))
        }
        let background = colors.max { $0.count < $1.count }!.color

        // Text is the color that is both common and far from the background.
        func score(_ item: (count: Double, color: RGB)) -> Double {
            let distance = item.color.distance(to: background)
            return item.count * distance * distance
        }
        let text = colors.max { score($0) < score($1) }!.color
        let readable = abs(text.luminance - background.luminance) > 0.25
        return TextColors(text: readable ? text : background.luminance > 0.5 ? black : white, background: background)
    }

    /// Extends `box` right, down, then left, for as long as the background stays the same.
    /// In pixels with a bottom-left origin, like `box`.
    public static func clearArea(_ image: CGImage, around box: CGRect, background: RGB) -> CGRect {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var area = box.integral.intersection(bounds)
        guard !area.isEmpty else { return box }

        let right = CGRect(x: area.maxX, y: area.minY, width: bounds.maxX - area.maxX, height: area.height)
        if let strip = Pixels(image, in: right) {
            let columns = (0..<strip.width).prefix { x in
                (0..<strip.height).allSatisfy { strip[x, $0].distance(to: background) < 0.12 }
            }
            area.size.width += CGFloat(columns.count)
        }
        let below = CGRect(x: area.minX, y: 0, width: area.width, height: area.minY)
        if let strip = Pixels(image, in: below) {
            let rows = (0..<strip.height).prefix { y in
                (0..<strip.width).allSatisfy { strip[$0, y].distance(to: background) < 0.12 }
            }
            area.origin.y -= CGFloat(rows.count)
            area.size.height += CGFloat(rows.count)
        }
        let row = box.integral.intersection(bounds)
        if let strip = Pixels(image, in: CGRect(x: 0, y: row.minY, width: row.minX, height: row.height)) {
            let columns = (0..<strip.width).reversed().prefix { x in
                (0..<strip.height).allSatisfy { strip[x, $0].distance(to: background) < 0.12 }
            }
            area.origin.x -= CGFloat(columns.count)
            area.size.width += CGFloat(columns.count)
        }
        return area
    }

    private static let black = RGB(red: 0, green: 0, blue: 0)
    private static let white = RGB(red: 1, green: 1, blue: 1)
}

/// Part of an image as sRGB pixels, top row first.
struct Pixels {
    let width: Int
    let height: Int
    private var bytes: [UInt8]

    /// `area` has a bottom-left origin.
    init?(_ image: CGImage, in area: CGRect) {
        guard area.width >= 1, area.height >= 1,
              let crop = image.cropping(to: CGRect(x: area.minX, y: CGFloat(image.height) - area.maxY, width: area.width, height: area.height))
        else { return nil }
        width = crop.width
        height = crop.height
        bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        let (w, h) = (width, height)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
    }

    subscript(x: Int, y: Int) -> RGB {
        let i = (y * width + x) * 4
        return RGB(red: Double(bytes[i]) / 255, green: Double(bytes[i + 1]) / 255, blue: Double(bytes[i + 2]) / 255)
    }
}
