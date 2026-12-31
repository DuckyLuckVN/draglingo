import SwiftUI

/// Empty space that moves its window when dragged.
struct DragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}

final class DragView: NSView {
    /// Where the window was grabbed.
    private var grip: NSPoint?

    init() {
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.openHand.set() }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(nil)
        grip = event.locationInWindow
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let grip else { return }
        let pointer = event.locationInWindow
        window.setFrameOrigin(NSPoint(x: window.frame.minX + pointer.x - grip.x, y: window.frame.minY + pointer.y - grip.y))
    }

    override func mouseUp(with event: NSEvent) {
        grip = nil
        NSCursor.openHand.set()
    }
}
