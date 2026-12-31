import CoreGraphics
import Testing
@testable import EzTranslateCore

private let canvas = CGSize(width: 400, height: 300)
private let everywhere = CGRect(origin: .zero, size: canvas)

@Test func shortTranslationStaysInPlace() {
    let box = CGRect(x: 20, y: 20, width: 200, height: 20)
    let placed = LensLayout.place(["Lưu"], over: [box], lineHeights: [20], within: [everywhere], in: canvas)[0]
    #expect(placed.rect.origin == box.origin)
    #expect(placed.rect.width == box.width)
    #expect(placed.fontSize > 14)
}

@Test func longTranslationsNeitherOverlapNorLeaveTheCanvas() {
    let boxes = [CGRect(x: 20, y: 20, width: 60, height: 16), CGRect(x: 200, y: 20, width: 60, height: 16),
                 CGRect(x: 20, y: 60, width: 60, height: 16)]
    let long = "Một bản dịch dài hơn rất nhiều so với văn bản gốc"
    let placed = LensLayout.place([long, long, long], over: boxes, lineHeights: [16, 16, 16], within: [everywhere, everywhere, everywhere], in: canvas).map(\.rect)
    for (i, rect) in placed.enumerated() {
        #expect(CGRect(origin: .zero, size: canvas).contains(rect))
        for other in placed[(i + 1)...] { #expect(!rect.intersects(other)) }
    }
}

@Test func samplesTextAndBackgroundColors() throws {
    let context = try #require(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0.4, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 0, alpha: 1))
    for x in stride(from: 20, to: 120, by: 10) { context.fill(CGRect(x: x, y: 60, width: 3, height: 20)) }
    let colors = TextColors.sample(try #require(context.makeImage()), in: CGRect(x: 20, y: 60, width: 100, height: 20))
    #expect(colors.background.distance(to: RGB(red: 0, green: 0, blue: 0.4)) < 0.05)
    #expect(colors.text.distance(to: RGB(red: 1, green: 1, blue: 0)) < 0.05)
}

@Test func attachesBelowAboveOrInside() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800), size = CGSize(width: 300, height: 40)
    #expect(Attachment.frame(size: size, near: CGRect(x: 400, y: 400, width: 200, height: 100), in: screen)
        == CGRect(x: 350, y: 350, width: 300, height: 40))
    #expect(Attachment.frame(size: size, near: CGRect(x: 0, y: 10, width: 50, height: 100), in: screen)
        == CGRect(x: 10, y: 120, width: 300, height: 40))
    #expect(Attachment.frame(size: size, near: screen, in: screen) == CGRect(x: 350, y: 10, width: 300, height: 40))
}

/// A blue 140x38 button at (40, 30) on white; its label box is (60, 40, 80, 18). Bottom-left origin.
@Test func clearAreaStopsAtButtonEdge() throws {
    let context = try #require(CGContext(data: nil, width: 400, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 40, y: 30, width: 140, height: 38))
    let clear = TextColors.clearArea(try #require(context.makeImage()), around: CGRect(x: 60, y: 40, width: 80, height: 18),
                                     background: RGB(red: 0, green: 0, blue: 1))
    #expect(clear == CGRect(x: 60, y: 30, width: 120, height: 28))
}

@Test func translationStaysInsideClearArea() {
    let clear = CGRect(x: 60, y: 40, width: 120, height: 28)
    let placed = LensLayout.place(["Chọn một kế hoạch dài hơn"], over: [CGRect(x: 60, y: 40, width: 80, height: 18)],
                                  lineHeights: [18], within: [clear], in: canvas)[0]
    #expect(clear.contains(placed.rect))
}

@Test func similarLinesGetTheSameFontSize() {
    let boxes = [CGRect(x: 20, y: 20, width: 80, height: 17), CGRect(x: 20, y: 60, width: 66, height: 20),
                 CGRect(x: 20, y: 100, width: 50, height: 18), CGRect(x: 20, y: 150, width: 250, height: 32)]
    let sizes = LensLayout.place(["Tin nhắn của bạn", "Cài đặt", "Lưu", "Tiêu đề"], over: boxes, lineHeights: boxes.map(\.height),
                                 within: Array(repeating: everywhere, count: 4), in: canvas).map(\.fontSize)
    #expect(Set(sizes[0...2]).count == 1)
    #expect(sizes[3] > sizes[0])
}

@Test func hintStaysOnScreenAndOffThePointer() {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 600), size = CGSize(width: 300, height: 60)
    for x in stride(from: 0.0, through: 1000, by: 50) {
        for y in stride(from: 0.0, through: 600, by: 50) {
            let hint = CGRect(origin: Attachment.hintOrigin(size: size, pointer: CGPoint(x: x, y: y), in: bounds), size: size)
            #expect(bounds.contains(hint))
            #expect(!hint.contains(CGPoint(x: x, y: y)))
        }
    }
}
