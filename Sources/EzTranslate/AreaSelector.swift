import AppKit
import ScreenCaptureKit
import SwiftUI

struct Capture {
    let image: CGImage
    /// Where it was on screen, in points.
    let frame: NSRect
    let visibleFrame: NSRect
}

/// Freezes every screen, dims it, and lets the user drag an area.
@MainActor
final class AreaSelector {
    private var panels: [SelectionPanel] = []
    private var continuation: CheckedContinuation<Capture?, Never>?

    /// Returns nil when cancelled.
    func select() async throws -> Capture? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        for screen in NSScreen.screens {
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(screen.frame.width * screen.backingScaleFactor)
            configuration.height = Int(screen.frame.height * screen.backingScaleFactor)
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration)
            panels.append(SelectionPanel(screen: screen, image: image) { [weak self] in self?.finish($0) })
        }
        guard !panels.isEmpty else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            panels.forEach { $0.orderFrontRegardless() }
            let underMouse = panels.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            (underMouse ?? panels[0]).makeKey()
        }
    }

    private func finish(_ capture: Capture?) {
        continuation?.resume(returning: capture)
        continuation = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

private final class SelectionPanel: NSPanel {
    private let finish: (Capture?) -> Void

    init(screen: NSScreen, image: CGImage, finish: @escaping (Capture?) -> Void) {
        self.finish = finish
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = SelectionView(image: image, size: screen.frame.size) { area in
            guard let area else { return finish(nil) }
            let scale = CGFloat(image.width) / screen.frame.width
            let pixels = CGRect(x: area.minX * scale, y: CGFloat(image.height) - area.maxY * scale,
                                width: area.width * scale, height: area.height * scale)
            finish(image.cropping(to: pixels).map {
                Capture(image: $0, frame: area.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), visibleFrame: screen.visibleFrame)
            })
        }
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { finish(nil) }
}

final class SelectionView: NSView {
    private let finish: (NSRect?) -> Void
    private let dim = CAShapeLayer()
    private let border = CAShapeLayer()
    private let hint = NSHostingView(rootView: SelectionHint())
    private var start: NSPoint?

    init(image: CGImage, size: NSSize, finish: @escaping (NSRect?) -> Void) {
        self.finish = finish
        super.init(frame: NSRect(origin: .zero, size: size))
        let root = CALayer()
        root.contents = image
        root.contentsGravity = .resize
        layer = root
        wantsLayer = true
        dim.fillRule = .evenOdd
        dim.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        border.fillColor = nil
        border.strokeColor = NSColor.white.cgColor
        border.lineWidth = 1.5
        root.addSublayer(dim)
        root.addSublayer(border)
        hint.frame.size = hint.fittingSize
        hint.frame.origin = NSPoint(x: (size.width - hint.frame.width) / 2, y: size.height * 0.85)
        addSubview(hint)
        show(nil)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.crosshair.set() }
    override func rightMouseDown(with event: NSEvent) { finish(nil) }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        hint.isHidden = true
    }

    override func mouseDragged(with event: NSEvent) { show(area(to: event)) }

    override func mouseUp(with event: NSEvent) {
        let area = area(to: event)
        start = nil
        // Ignore a plain click, so the user can try again.
        if let area, area.width >= 8, area.height >= 8 { finish(area) } else { show(nil) }
    }

    private func area(to event: NSEvent) -> NSRect? {
        guard let start else { return nil }
        let end = convert(event.locationInWindow, from: nil)
        return NSRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            .intersection(bounds).integral
    }

    private func show(_ area: NSRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        if let area, !area.isEmpty { path.addRect(area) }
        dim.path = path
        border.path = area.map { CGPath(rect: $0.insetBy(dx: -0.75, dy: -0.75), transform: nil) }
        CATransaction.commit()
    }
}

private struct SelectionHint: View {
    var body: some View {
        HStack(spacing: 10) {
            Text("Drag over text to translate")
            Text("esc").font(.caption.weight(.medium)).padding(.horizontal, 6).padding(.vertical, 2)
                .background(.white.opacity(0.2), in: .rect(cornerRadius: 5))
        }
        .font(.body.weight(.medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.black.opacity(0.75), in: .capsule)
        .fixedSize()
    }
}
