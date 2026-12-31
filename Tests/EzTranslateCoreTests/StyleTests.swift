import AppKit
import Testing
@testable import EzTranslateCore

private func render(_ text: String, _ font: NSFont, dark: Bool = false, alignment: NSTextAlignment = .left) -> CGImage {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignment
    return NSImage(size: NSSize(width: 460, height: 150), flipped: true) { rect in
        (dark ? NSColor.black : .white).setFill()
        rect.fill()
        (text as NSString).draw(in: rect.insetBy(dx: 20, dy: 20), withAttributes: [
            .font: font, .foregroundColor: dark ? NSColor.white : .black, .paragraphStyle: paragraph,
        ])
        return true
    }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

private func detect(_ image: CGImage) async throws -> TextStyle {
    let block = try #require(try await TextRecognizer.blocks(in: image).first)
    return TextStyle.detect(block, in: image, colors: TextColors.sample(image, in: block.box))
}

@Test(arguments: [TextStyle(), TextStyle(isBold: true), TextStyle(isItalic: true)], [false, true])
func detectsBoldAndItalic(style: TextStyle, dark: Bool) async throws {
    for text in ["Choose a plan before Friday", "Hôm nay thời tiết rất đẹp"] {
        #expect(try await detect(render(text, style.font(size: 20), dark: dark)) == style)
    }
}

@Test func oneBoldWordDoesNotMakeTheSentenceBold() async throws {
    let text = NSMutableAttributedString(string: "Please save your work before closing it", attributes: [.font: NSFont.systemFont(ofSize: 20)])
    text.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 20), range: NSRange(location: 7, length: 4))
    let image = NSImage(size: NSSize(width: 460, height: 70), flipped: true) { rect in
        NSColor.white.setFill()
        rect.fill()
        text.draw(at: NSPoint(x: 20, y: 20))
        return true
    }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    #expect(try await detect(image) == TextStyle())
}

@Test(arguments: [(NSTextAlignment.left, TextStyle.Alignment.left), (.center, .center), (.right, .right)])
func detectsAlignment(drawn: NSTextAlignment, expected: TextStyle.Alignment) async throws {
    let text = "The weather is very nice today, so we decided to walk to the park and have lunch near the big lake"
    #expect(try await detect(render(text, .systemFont(ofSize: 20), alignment: drawn)).alignment == expected)
}

@Test(.timeLimit(.minutes(1))) func manyReadsAtOnceDoNotWaitForEachOther() async throws {
    let image = render("Good morning", .systemFont(ofSize: 20))
    let found = try await withThrowingTaskGroup(of: Int.self) { group in
        for _ in 0..<24 { group.addTask { try await TextRecognizer.blocks(in: image).count } }
        return try await group.reduce(0, +)
    }
    #expect(found == 24)
}
