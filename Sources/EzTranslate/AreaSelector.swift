import AppKit
import EzTranslateCore
import ScreenCaptureKit
import SwiftUI

struct Capture {
    let image: CGImage
    /// Where it was on screen, in points.
    let frame: NSRect
    let visibleFrame: NSRect
}

enum Selection {
    case area(Capture)
    case pin(ResultPanel)
}

/// Freezes every screen, dims it, and lets the user drag an area or choose a pinned result.
@MainActor
final class AreaSelector {
    private var panels: [SelectionPanel] = []
    private var continuation: CheckedContinuation<Selection?, Never>?

    /// Returns nil when cancelled.
    func select(pins: ResultPanels) async throws -> Selection? {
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
            panels.append(SelectionPanel(screen: screen, image: image, pins: pins) { [weak self] in self?.finish($0) })
        }
        guard !panels.isEmpty else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            panels.forEach { $0.orderFrontRegardless() }
            let underMouse = panels.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            (underMouse ?? panels[0]).makeKey()
        }
    }

    private func finish(_ selection: Selection?) {
        continuation?.resume(returning: selection)
        continuation = nil
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

private final class SelectionPanel: NSPanel {
    private let finish: (Selection?) -> Void

    init(screen: NSScreen, image: CGImage, pins: ResultPanels, finish: @escaping (Selection?) -> Void) {
        self.finish = finish
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let shelf = PinShelf(results: pins) { finish(.pin($0)) }
        contentView = SelectionView(image: image, size: screen.frame.size, shelf: shelf) { area in
            guard let area else { return finish(nil) }
            let scale = CGFloat(image.width) / screen.frame.width
            let pixels = CGRect(x: area.minX * scale, y: CGFloat(image.height) - area.maxY * scale,
                                width: area.width * scale, height: area.height * scale)
            finish(image.cropping(to: pixels).map {
                .area(Capture(image: $0, frame: area.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), visibleFrame: screen.visibleFrame))
            })
        }
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { finish(nil) }
}

final class SelectionView: NSView {
    private static let accent = NSColor(Color.brand).cgColor

    /// Follows the pointer until the user starts dragging.
    let hint = NSHostingView(rootView: SelectionHint())
    private let finish: (NSRect?) -> Void
    private let shelf: PinShelf?
    private var shelfHost: NSView?
    private let dim = CAShapeLayer()
    private let frameLine = CAShapeLayer()
    private let guides = CAShapeLayer()
    private let border = CAShapeLayer()
    private let corners = CAShapeLayer()
    private var start: NSPoint?

    init(image: CGImage, size: NSSize, shelf: PinShelf? = nil, finish: @escaping (NSRect?) -> Void) {
        self.finish = finish
        self.shelf = shelf
        super.init(frame: NSRect(origin: .zero, size: size))
        let root = CALayer()
        root.contents = image
        root.contentsGravity = .resize
        layer = root
        wantsLayer = true

        dim.fillRule = .evenOdd
        dim.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        for (line, width) in [(frameLine, 5.0), (guides, 1), (border, 2), (corners, 5)] {
            line.fillColor = nil
            line.strokeColor = Self.accent
            line.lineWidth = width
        }
        guides.lineDashPattern = [6, 4]
        corners.lineCap = .round
        corners.lineJoin = .round
        frameLine.path = CGPath(rect: bounds.insetBy(dx: 2.5, dy: 2.5), transform: nil)
        [dim, frameLine, guides, border, corners].forEach(root.addSublayer)

        hint.frame.size = hint.fittingSize
        addSubview(hint)
        if let shelf {
            let host = ResultHost(PinShelfView(shelf: shelf)) { _ in }
            host.frame = NSRect(x: size.width - PinShelf.width - 16, y: 40, width: PinShelf.width, height: size.height - 80)
            addSubview(host)
            shelfHost = host
        }
        select(nil)
        point(at: nil)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate, .mouseMoved, .mouseEnteredAndExited], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        guard let window else { return }
        let pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        point(at: bounds.contains(pointer) ? pointer : nil)
    }

    /// Only the pinned list takes the mouse; the hint and everything around it must not.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit == nil || isOverList(point) ? hit : self
    }

    private func isOverList(_ point: NSPoint) -> Bool {
        guard let shelf, let shelfHost, !shelfHost.isHidden else { return false }
        return shelf.covers(shelfHost.convert(point, from: self))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseEntered(with event: NSEvent) {
        // So Esc and the list work on whichever screen the pointer is on.
        window?.makeKey()
        mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) { if start == nil { point(at: nil) } }
    override func rightMouseDown(with event: NSEvent) { finish(nil) }

    override func mouseMoved(with event: NSEvent) {
        let pointer = convert(event.locationInWindow, from: nil)
        (isOverList(pointer) ? NSCursor.arrow : .crosshair).set()
        if start == nil { point(at: pointer) }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        hint.isHidden = true
        guides.isHidden = true
        shelfHost?.isHidden = true
    }

    override func mouseDragged(with event: NSEvent) { select(area(to: event)) }

    override func mouseUp(with event: NSEvent) {
        let area = area(to: event)
        start = nil
        if let area, area.width >= 8, area.height >= 8 { return finish(area) }
        // A plain click: point back at the hint, so the user can try again.
        select(nil)
        point(at: convert(event.locationInWindow, from: nil))
        nudgeHint()
    }

    private func area(to event: NSEvent) -> NSRect? {
        guard let start else { return nil }
        let end = convert(event.locationInWindow, from: nil)
        return NSRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
            .intersection(bounds).integral
    }

    /// Shows the hint, guide lines, pinned list and screen frame; nil when the pointer is on another screen.
    private func point(at pointer: NSPoint?) {
        withoutAnimation {
            frameLine.isHidden = pointer == nil
            shelfHost?.isHidden = pointer == nil
            let isOverList = pointer.map(isOverList) ?? false
            guides.isHidden = pointer == nil || isOverList
            hint.isHidden = guides.isHidden
            shelf?.point(at: pointer.flatMap { shelfHost?.convert($0, from: self) })
            guard let pointer else { return }
            let lines = CGMutablePath()
            lines.addLines(between: [CGPoint(x: bounds.minX, y: pointer.y), CGPoint(x: bounds.maxX, y: pointer.y)])
            lines.addLines(between: [CGPoint(x: pointer.x, y: bounds.minY), CGPoint(x: pointer.x, y: bounds.maxY)])
            guides.path = lines
            hint.setFrameOrigin(Attachment.hintOrigin(size: hint.frame.size, pointer: pointer, in: bounds.insetBy(dx: 10, dy: 10)))
        }
    }

    private func select(_ area: NSRect?) {
        withoutAnimation {
            let path = CGMutablePath()
            path.addRect(bounds)
            if let area, !area.isEmpty { path.addRect(area) }
            dim.path = path
            border.path = area.map { CGPath(rect: $0.insetBy(dx: -1, dy: -1), transform: nil) }
            corners.path = area.map(Self.cornerMarks)
        }
    }

    private static func cornerMarks(_ area: NSRect) -> CGPath {
        let box = area.insetBy(dx: -2, dy: -2)
        let length = min(18, box.width / 3, box.height / 3)
        let path = CGMutablePath()
        for (x, dx) in [(box.minX, length), (box.maxX, -length)] {
            for (y, dy) in [(box.minY, length), (box.maxY, -length)] {
                path.addLines(between: [CGPoint(x: x + dx, y: y), CGPoint(x: x, y: y), CGPoint(x: x, y: y + dy)])
            }
        }
        return path
    }

    private func nudgeHint() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
        bounce.values = [0, 10, 0, 5, 0]
        bounce.duration = 0.4
        hint.layer?.add(bounce, forKey: "nudge")
    }

    private func withoutAnimation(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }
}

struct SelectionHint: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.viewfinder").font(.title2).foregroundStyle(Color.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text("Drag over text to translate").font(.title3.weight(.semibold))
                Text("Press esc to cancel").font(.callout).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .darkSurface()
        .fixedSize()
    }
}
