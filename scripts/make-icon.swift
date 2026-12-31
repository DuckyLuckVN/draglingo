// Draws the logo: a pointer dragging a frame over text, which turns teal as it is translated.
// Run from the project folder: swift scripts/make-icon.swift
// Writes AppIcon.icns, MenuBarIcon.png (and @2x) and Logo.png to Resources.
import AppKit

let ink = NSColor(srgbRed: 0.04, green: 0.15, blue: 0.18, alpha: 1)
let teal = NSColor(srgbRed: 0.13, green: 0.80, blue: 0.77, alpha: 1)

/// Everything is drawn on a 1024 x 1024 canvas.
func png(_ pixels: Int, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

/// `dx` and `dy` point from the corner into the frame.
func corner(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, width: CGFloat, _ color: NSColor) {
    let length: CGFloat = 190, radius: CGFloat = 96
    let path = NSBezierPath()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.move(to: NSPoint(x: x + length * dx, y: y))
    path.line(to: NSPoint(x: x + radius * dx, y: y))
    path.curve(to: NSPoint(x: x, y: y + radius * dy),
               controlPoint1: NSPoint(x: x + radius * 0.45 * dx, y: y), controlPoint2: NSPoint(x: x, y: y + radius * 0.45 * dy))
    path.line(to: NSPoint(x: x, y: y + length * dy))
    color.setStroke()
    path.stroke()
}

func textLine(y: CGFloat, width: CGFloat, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: 342, y: y, width: width, height: 60), xRadius: 30, yRadius: 30).fill()
}

func pointer() -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 592, y: 480))
    for (x, y) in [(0, -270), (62, -210), (106, -312), (160, -288), (116, -190), (200, -190)] as [(CGFloat, CGFloat)] {
        path.line(to: NSPoint(x: 592 + x * 1.02, y: 480 + y * 1.02))
    }
    path.close()
    path.lineWidth = 61
    path.lineJoinStyle = .round
    return path
}

func frameAndText(_ original: NSColor, _ translated: NSColor, width: CGFloat) {
    corner(226, 798, 1, -1, width: width, original)
    corner(798, 798, -1, -1, width: width, original)
    corner(226, 226, 1, 1, width: width, translated)
    textLine(y: 616, width: 340, original)
    textLine(y: 506, width: 340, translated)
    textLine(y: 396, width: 190, translated)
}

func appIcon() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.03, green: 0.11, blue: 0.14, alpha: 1),
               ending: NSColor(srgbRed: 0.07, green: 0.25, blue: 0.29, alpha: 1))!.draw(in: tile, angle: 90)
    frameAndText(.white, teal, width: 44)
    ink.setStroke()
    pointer().stroke()
    NSColor.white.setFill()
    pointer().fill()
}

/// One color with thicker lines; macOS recolors it for light and dark menu bars.
func menuBarIcon() {
    let context = NSGraphicsContext.current!.cgContext
    context.translateBy(x: 512, y: 512)
    context.scaleBy(x: 1.45, y: 1.45)
    context.translateBy(x: -512, y: -512)
    frameAndText(.black, .black, width: 62)
    context.setBlendMode(.clear)
    pointer().stroke()
    context.setBlendMode(.normal)
    NSColor.black.setFill()
    pointer().fill()
}

let resources = URL(fileURLWithPath: "Resources")
try png(18, menuBarIcon).write(to: resources.appendingPathComponent("MenuBarIcon.png"))
try png(36, menuBarIcon).write(to: resources.appendingPathComponent("MenuBarIcon@2x.png"))
try png(512, appIcon).write(to: resources.appendingPathComponent("Logo.png"))

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size, appIcon).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2, appIcon).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
exit(iconutil.terminationStatus)
