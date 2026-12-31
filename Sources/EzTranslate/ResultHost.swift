import SwiftUI

/// Holds a result's content. Reacts to the first click and the pointer even when another app is active.
final class ResultHost<Content: View>: NSHostingView<Content> {
    private var hover: HoverTracker?

    convenience init(_ content: Content, onHover: @escaping (Bool) -> Void) {
        self.init(rootView: content)
        sizingOptions = []
        let hover = HoverTracker(onHover)
        self.hover = hover
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: hover))
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A separate object, because views also pass on enter and exit events of their buttons.
private final class HoverTracker: NSResponder {
    private let onHover: (Bool) -> Void

    init(_ onHover: @escaping (Bool) -> Void) {
        self.onHover = onHover
        super.init()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}
