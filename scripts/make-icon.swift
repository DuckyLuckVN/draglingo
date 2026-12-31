// Draws Resources/AppIcon.icns. Run from the project folder: swift scripts/make-icon.swift
import AppKit

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.05, green: 0.30, blue: 0.36, alpha: 1),
               ending: NSColor(srgbRed: 0.10, green: 0.56, blue: 0.56, alpha: 1))!.draw(in: tile, angle: 90)

    // Selection corners.
    NSColor.white.withAlphaComponent(0.9).setStroke()
    for (x, y, dx, dy) in [(270, 270, 1, 1), (754, 270, -1, 1), (270, 754, 1, -1), (754, 754, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let corner = NSBezierPath()
        corner.lineWidth = 40
        corner.lineCapStyle = .round
        corner.lineJoinStyle = .round
        corner.move(to: NSPoint(x: x + 110 * dx, y: y))
        corner.line(to: NSPoint(x: x, y: y))
        corner.line(to: NSPoint(x: x, y: y + 110 * dy))
        corner.stroke()
    }

    // "ắ": the letter a with Vietnamese accents.
    let letter = NSAttributedString(string: "ắ", attributes: [.font: NSFont.systemFont(ofSize: 400, weight: .bold), .foregroundColor: NSColor.white])
    let line = CTLineCreateWithAttributedString(letter)
    let context = NSGraphicsContext.current!.cgContext
    let bounds = CTLineGetImageBounds(line, context)
    context.textPosition = CGPoint(x: 512 - bounds.width / 2 - bounds.minX, y: 512 - bounds.height / 2 - bounds.minY)
    CTLineDraw(line, context)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)
