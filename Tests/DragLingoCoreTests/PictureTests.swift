import AppKit
import Testing
@testable import DragLingoCore

/// Blocky white letters with a dark outline over a noisy scene, as in a pixel game.
private func game(_ lines: [(text: String, x: Int, y: Int)], decoration: CGRect? = nil, width: Int = 1100, height: Int = 420) -> CGImage {
    func canvas(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
    var seed: UInt64 = 7
    func random() -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return Double(seed >> 33) / Double(1 << 31)
    }
    let noise = canvas(width / 10, height / 10)
    for y in 0..<noise.height {
        for x in 0..<noise.width {
            noise.setFillColor(CGColor(srgbRed: 0.2 + random() * 0.3, green: 0.15 + random() * 0.3, blue: 0.15 + random() * 0.15, alpha: 1))
            noise.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
    }
    let image = canvas(width, height)
    image.draw(noise.makeImage()!, in: CGRect(x: 0, y: 0, width: width, height: height))
    image.interpolationQuality = .none
    let scale = 5
    for line in lines {
        func letters(_ color: NSColor) -> CGImage {
            let small = canvas(width / scale, 22)
            small.setShouldAntialias(false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: small, flipped: false)
            (line.text as NSString).draw(at: NSPoint(x: 2, y: 3), withAttributes: [.font: NSFont(name: "Geneva", size: 12)!, .foregroundColor: color])
            NSGraphicsContext.restoreGraphicsState()
            return small.makeImage()!
        }
        let area = CGRect(x: line.x, y: line.y, width: width / scale * scale, height: 22 * scale), outline = letters(.black)
        for dx in -1...1 { for dy in -1...1 { image.draw(outline, in: area.offsetBy(dx: CGFloat(dx * scale), dy: CGFloat(dy * scale))) } }
        image.draw(letters(.white), in: area)
    }
    if let decoration {
        image.setFillColor(CGColor(srgbRed: 0.6, green: 0.2, blue: 0.8, alpha: 1))
        for x in stride(from: decoration.minX, to: decoration.maxX, by: 22) { image.fill(CGRect(x: x, y: decoration.minY, width: 12, height: decoration.height)) }
        for y in stride(from: decoration.minY + 10, to: decoration.maxY, by: 24) { image.fill(CGRect(x: decoration.minX, y: y, width: decoration.width, height: 8)) }
    }
    return image.makeImage()!
}

/// A page with everything that could look busy: tight lines, buttons, dividers and dark mode.
private func page(dark: Bool) -> CGImage {
    NSImage(size: NSSize(width: 900, height: 700), flipped: true) { rect in
        (dark ? NSColor(white: 0.12, alpha: 1) : .white).setFill()
        rect.fill()
        let ink = dark ? NSColor.white : NSColor.black
        for (row, text) in ["Account settings", "Change how your account looks and works", "Email address", "Password and security", "Notifications"].enumerated() {
            (text as NSString).draw(at: NSPoint(x: 30, y: 20 + row * 26), withAttributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: ink])
        }
        for (column, color) in [NSColor.systemBlue, .systemRed, .systemGreen].enumerated() {
            let button = NSRect(x: 30 + column * 200, y: 180, width: 180, height: 38)
            color.setFill()
            NSBezierPath(roundedRect: button, xRadius: 8, yRadius: 8).fill()
            ("Save changes" as NSString).draw(at: NSPoint(x: button.minX + 30, y: 187), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 18), .foregroundColor: NSColor.white])
        }
        NSGradient(starting: .systemPurple, ending: .systemBlue)!.draw(in: NSRect(x: 30, y: 250, width: 800, height: 120), angle: 0)
        ("Upgrade to premium" as NSString).draw(at: NSPoint(x: 60, y: 285), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 40), .foregroundColor: NSColor.white])
        for row in 0..<6 {
            ink.withAlphaComponent(0.2).setFill()
            NSRect(x: 30, y: 400 + row * 32, width: 800, height: 1).fill()
            ("Monthly invoice number \(row + 1)" as NSString).draw(at: NSPoint(x: 36, y: 404 + row * 32), withAttributes: [.font: NSFont.systemFont(ofSize: 20), .foregroundColor: ink])
        }
        return true
    }.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

@Test(arguments: [false, true]) func pagesAreNeverTreatedAsPictures(dark: Bool) async throws {
    let blocks = try await TextRecognizer.blocks(in: page(dark: dark))
    #expect(blocks.count > 8)
    #expect(blocks.filter(\.isOverPicture).map(\.text) == [])
}

@Test func readsGameText() async throws {
    let blocks = try await TextRecognizer.blocks(in: game([("New Game", 300, 250), ("Press any key to start", 60, 80)]))
    #expect(blocks.map(\.text) == ["New Game", "Press any key to start"])
    #expect(blocks.filter(\.isOverPicture).count == 2)
}

@Test func decorationBesideTheTextIsNotRead() async throws {
    let image = game([("Press any key to start", 90, 80)], decoration: CGRect(x: 30, y: 95, width: 62, height: 66))
    let blocks = try await TextRecognizer.blocks(in: image)
    #expect(blocks.map(\.text) == ["Press any key to start"])
    let box = try #require(blocks.first).box
    #expect(box.minX > 80)
}

@Test func keepsWhatMostReadingsAgreeOn() {
    let none: (String) -> Double = { _ in 0 }
    #expect(PictureText.best(of: ["Nugget", "Nugget"], first: "Hugget", knownWords: none) == "Nugget")
    #expect(PictureText.best(of: ["Sale"], first: "Save", knownWords: none) == "Save")
    // Fragments and junk never win, and with nothing useful the first reading stays.
    #expect(PictureText.best(of: ["et", "et", "et"], first: "Hugget", knownWords: none) == "Hugget")
    #expect(PictureText.best(of: ["", ""], first: "Hugget", knownWords: none) == "Hugget")
}

/// Regression: a game title "Nugget" was read as "Hugget".
@Test @MainActor func realWordsWinNearTies() {
    let readings = ["Hugget", "Nugget", "Nuaget", "Nugget"]
    #expect(PictureText.best(of: readings, first: "Hugget", knownWords: PictureText.knownWords) == "Nugget")
    #expect(PictureText.knownWords(in: "Nhấn phím bất kỳ") == 1)
    #expect(PictureText.knownWords(in: "12 / 3") == 0)
}

@Test func joinsPiecesOfOneLineOnlyOverPictures() {
    func line(_ text: String, _ x: CGFloat, _ width: CGFloat, y: CGFloat = 0, picture: Bool = true) -> TextLine {
        TextLine(text: text, box: CGRect(x: x, y: y, width: width, height: 40), isOverPicture: picture)
    }
    #expect(PictureText.joined([line("Press any key", 0, 300), line("to", 320, 40), line("start", 380, 100)]).map(\.text) == ["Press any key to start"])
    #expect(PictureText.joined([line("HP", 0, 40), line("Gold", 200, 80), line("Map", 0, 60, y: 60)]).count == 3)
    #expect(PictureText.joined([line("File", 0, 40, picture: false), line("Edit", 50, 40, picture: false)]).count == 2)
}

@Test func coverHasNoLettersLeftAndFadesOut() async throws {
    let image = game([("New Game", 300, 250)])
    let block = try #require(try await TextRecognizer.blocks(in: image).first)
    let cover = try #require(PictureText.background(behind: block.box, in: image, text: TextColors.sample(image, in: block.box).text))
    #expect(cover.area.contains(block.box.integral))
    let pixels = try #require(Pixels(cover.image, in: CGRect(x: 0, y: 0, width: cover.image.width, height: cover.image.height)))
    for y in 0..<pixels.height { for x in 0..<pixels.width { #expect(pixels[x, y].luminance < 0.55) } }
    #expect(pixels[0, pixels.height / 2].luminance == 0)
    #expect(pixels[pixels.width / 2, pixels.height / 2].luminance > 0.1)
}

@Test func titlesAreCenteredAndListsAreNot() {
    func block(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat) -> TextBlock {
        TextBlock(TextLine(text: "Text", box: CGRect(x: x, y: y, width: width, height: 40), isOverPicture: true))
    }
    let title = [block(200, 200, 200), block(50, 100, 500)]
    #expect(title.map { PictureText.alignment(of: $0, among: title) } == [.center, .center])
    let menu = [block(50, 300, 200), block(52, 200, 340), block(50, 100, 120)]
    #expect(menu.map { PictureText.alignment(of: $0, among: menu) } == [.left, .left, .left])
}
