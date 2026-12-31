import CoreGraphics
import Testing
@testable import EzTranslateCore

/// 10px per character, 20px tall; `top` is measured downwards for readability.
private func line(_ text: String, top: CGFloat, x: CGFloat = 0, height: CGFloat = 20) -> TextLine {
    TextLine(text: text, box: CGRect(x: x, y: 1000 - top - height, width: CGFloat(text.count) * 10, height: height))
}

@Test func joinsWrappedLines() {
    #expect(TextLayout.blocks(from: [
        line("The quick brown fox jumps", top: 0),
        line("over the lazy dog today", top: 26),
        line("again.", top: 52),
    ]).map(\.text) == ["The quick brown fox jumps over the lazy dog today again."])
}

@Test func splitsOnParagraphGap() {
    #expect(TextLayout.blocks(from: [
        line("First paragraph here", top: 0), line("Second paragraph here", top: 60),
    ]).count == 2)
}

@Test func keepsMenuItemsSeparate() {
    #expect(TextLayout.blocks(from: [
        line("Save", top: 0), line("Cancel", top: 26), line("Preferences and settings", top: 52),
    ]).count == 3)
}

@Test func keepsBulletsHeadingsAndColumnsSeparate() {
    #expect(TextLayout.blocks(from: [line("- buy some milk", top: 0), line("- buy some eggs", top: 26)]).count == 2)
    #expect(TextLayout.blocks(from: [line("Heading", top: 0, height: 40), line("Body txt", top: 46)]).count == 2)
    #expect(TextLayout.blocks(from: [line("Left", top: 0), line("Right", top: 0, x: 300)]).count == 2)
}

@Test func emptyInput() {
    #expect(TextLayout.blocks(from: []).isEmpty)
}

@Test func blockCoversAllItsLines() {
    let blocks = TextLayout.blocks(from: [line("The quick brown fox jumps", top: 0), line("over the lazy dog", top: 26)])
    #expect(blocks.map(\.box) == [CGRect(x: 0, y: 954, width: 250, height: 46)])
    #expect(blocks.map(\.lineHeight) == [20])
}
