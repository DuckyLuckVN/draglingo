import AppKit
import DragLingoCore
import SwiftUI

/// Shows the result over or next to the captured area. Esc or a click outside closes it, but never removes a pin.
final class ResultPanel: NSPanel {
    /// Room for the picture's shadow.
    private static let margin: CGFloat = 20
    let model: ResultModel
    private var clickMonitor: Any?
    private var isShowingLens: Bool?
    private var hideToolbar: Task<Void, Never>?
    /// Where the panel was last placed, and how far the user has dragged it in total.
    private var placed: NSRect?
    private var moved: CGVector
    let id: UUID
    private let date: Date

    var onClose: (() -> Void)?
    /// Something a pin has to remember.
    var onChange: (() -> Void)?
    var isPinned: Bool { model.isPinned }

    init(model: ResultModel, id: UUID = UUID(), date: Date = .now, moved: CGVector = .zero) {
        self.model = model
        self.id = id
        self.date = date
        self.moved = moved
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        // Pinned results must survive Settings opening and closing.
        hidesOnDeactivate = false
        model.onLayoutChange = { [weak self] in self?.updateContent() }
        model.onChange = { [weak self] in self?.onChange?() }
        model.onClose = { [weak self] in self?.close() }
        model.onMinimize = { [weak self] in self?.minimize() }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { dismiss() }

    /// Esc is easily pressed by mistake, so it only hides a pin.
    private func dismiss() { if isPinned { minimize() } else { close() } }

    /// nil until there is a translation to keep.
    var saved: SavedPin? {
        guard let result = model.result else { return nil }
        let drag = placed.map(dragged) ?? .zero
        return SavedPin(id: id, date: date, frame: model.capture.frame, visibleFrame: model.capture.visibleFrame,
                        toolbarPosition: model.toolbarPosition, result: result, mode: model.mode, showsOriginal: model.showsOriginal,
                        isMinimized: model.isMinimized, moved: CGVector(dx: moved.dx + drag.dx, dy: moved.dy + drag.dy))
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case " ": if model.phase == .translated { model.showsOriginal.toggle() }
        case "\u{1b}": dismiss()
        case "p", "P": model.togglePin()
        case "m", "M": minimize()
        default: super.keyDown(with: event)
        }
    }

    /// The app has no Edit menu, so these shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if event.type == .keyDown, modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "c" {
            model.copyImage()
            return true
        }
        guard event.type == .keyDown, modifiers == .command else { return super.performKeyEquivalent(with: event) }
        let text = firstResponder as? NSTextView
        switch event.charactersIgnoringModifiers {
        case "c":
            if let text, text.selectedRange().length > 0 {
                model.copy((text.string as NSString).substring(with: text.selectedRange()))
            } else {
                model.copy()
            }
        case "a":
            guard let text else { return false }
            text.selectAll(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    func show() {
        updateContent()
        makeKeyAndOrderFront(nil)
        start()
    }

    /// For a pin from the last time the app ran.
    func showAgain() {
        updateContent()
        if !model.isMinimized { orderFrontRegardless() }
        start()
    }

    /// Moves it to the main screen when the screen it was on is gone.
    func keepReachable(on screens: [NSRect] = NSScreen.screens.map(\.visibleFrame)) {
        guard let main = screens.first, !screens.contains(where: { $0.intersects(frame.insetBy(dx: 30, dy: 30)) }) else { return }
        setFrameOrigin(NSPoint(x: max(main.minX, main.midX - frame.width / 2), y: max(main.minY, main.midY - frame.height / 2)))
    }

    private func start() {
        // Global monitors only see clicks in other apps, i.e. outside the popup.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.clickedOutside()
        }
        model.start()
    }

    /// Also pins, so the result can be found again.
    func minimize() {
        if !isPinned { model.togglePin() }
        guard isPinned else { return }
        model.isMinimized = true
        model.isHovered = false
        orderOut(nil)
    }

    /// Back where it was, in front of everything else.
    func restore() {
        model.isMinimized = false
        makeKeyAndOrderFront(nil)
    }

    func clickedOutside() {
        // Clicking OK in the password dialog also counts as outside.
        if !isPinned, !model.isUnlockingKey { close() }
    }

    func setHovered(_ isHovered: Bool) {
        hideToolbar?.cancel()
        if isHovered { return model.isHovered = true }
        // Leaves time to cross the gap between the picture and the toolbar.
        hideToolbar = Task { [model] in
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { model.isHovered = false }
        }
    }

    override func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        hideToolbar?.cancel()
        model.cancel()
        super.close()
        onClose?()
    }

    private func updateContent() {
        guard isShowingLens != model.usesLens else { return }
        isShowingLens = model.usesLens
        if model.usesLens { showLens() } else { showCard() }
    }

    private func showLens() {
        let area = model.capture.frame
        let toolbar = Attachment.frame(size: LensView.toolbarSize, near: area, in: model.capture.visibleFrame, at: model.toolbarPosition)
        let window = area.union(toolbar).insetBy(dx: -Self.margin, dy: -Self.margin)
        func local(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX - window.minX, y: window.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        setContent(LensView(model: model, canvas: local(area), toolbar: local(toolbar)))
        hasShadow = false
        place(window)
    }

    private func showCard() {
        setContent(CardView(model: model) { [weak self] size in self?.placeCard(size) })
        hasShadow = true
        placeCard(CGSize(width: CardView.width, height: 100))
    }

    private func placeCard(_ size: CGSize) {
        guard isShowingLens == false else { return }
        place(Attachment.frame(size: size, near: model.capture.frame, in: model.capture.visibleFrame))
        invalidateShadow()
    }

    /// Keeps the distance the user has dragged the panel.
    private func place(_ target: NSRect) {
        if let placed {
            let drag = dragged(from: placed)
            moved.dx += drag.dx
            moved.dy += drag.dy
        }
        let destination = target.offsetBy(dx: moved.dx, dy: moved.dy)
        // Set first: resizing lays out the content, which can call this again.
        placed = destination
        setFrame(destination, display: true)
    }

    private func dragged(from placed: NSRect) -> CGVector {
        let drag = CGVector(dx: frame.minX - placed.minX, dy: frame.maxY - placed.maxY)
        // Less than a point is rounding, not dragging.
        return abs(drag.dx) >= 1 || abs(drag.dy) >= 1 ? drag : .zero
    }

    override func setFrameOrigin(_ point: NSPoint) {
        super.setFrameOrigin(point)
        onChange?()
    }

    private func setContent(_ view: some View) {
        contentView = ResultHost(view) { [weak self] in self?.setHovered($0) }
    }

    // AppKit would push a lens near the screen edge back inside, away from its text.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
