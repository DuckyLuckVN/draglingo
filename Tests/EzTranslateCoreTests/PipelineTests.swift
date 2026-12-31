import AppKit
import Testing
@testable import EzTranslateCore

private func render(_ text: String, dark: Bool = false, width: CGFloat = 520) -> CGImage {
    let image = NSImage(size: NSSize(width: width, height: 160), flipped: true) { rect in
        (dark ? NSColor.black : .white).setFill()
        rect.fill()
        (text as NSString).draw(in: rect.insetBy(dx: 16, dy: 16), withAttributes: [
            .font: NSFont.systemFont(ofSize: 18),
            .foregroundColor: dark ? NSColor.white : .black,
        ])
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

@Test(arguments: [false, true])
func readsVietnameseWithAccents(dark: Bool) async throws {
    let text = "Hôm nay thời tiết rất đẹp"
    #expect(try await TextRecognizer.blocks(in: render(text, dark: dark)).map(\.text) == [text])
}

@Test func blankImageHasNoText() async throws {
    #expect(try await TextRecognizer.blocks(in: render("")).isEmpty)
}

@Test func wrappedEnglishImageToVietnamese() async throws {
    let text = "The weather is very nice today, so we decided to walk to the park and have lunch near the lake."
    let paragraphs = try await TextRecognizer.blocks(in: render(text)).map(\.text)
    #expect(paragraphs == [text])
    let direction = Direction.detect(paragraphs[0])
    #expect(direction == .englishToVietnamese)
    let output = try await AppleTranslator.translate(paragraphs, direction)[0]
    print("EN>VI:", output)
    #expect(output.lowercased().contains("thời tiết"))
}

@Test func vietnameseImageToEnglish() async throws {
    let paragraphs = try await TextRecognizer.blocks(in: render("Tôi muốn uống một ly cà phê.")).map(\.text)
    let output = try await AppleTranslator.translate(paragraphs, Direction.detect(paragraphs[0]))[0]
    print("VI>EN:", output)
    #expect(output.lowercased().contains("coffee"))
}

@Test func keepsOrder() async throws {
    let output = try await AppleTranslator.translate(["Coffee", "Water", "Good morning"], .englishToVietnamese)
    #expect(output.map { $0.lowercased() } == ["cà phê", "nước", "chào buổi sáng"])
}

@Test func keepsLeadingCapital() async throws {
    let output = try await AppleTranslator.translate(["Dashboard"], .englishToVietnamese)
    #expect(output == ["Bảng điều khiển"])
}
