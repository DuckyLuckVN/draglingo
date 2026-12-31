import AppKit
import EzTranslateCore
import SwiftUI

/// Shows the result over or next to the captured area. Closes on Esc or a click outside.
final class ResultPanel: NSPanel {
    /// Room for the picture's shadow.
    private static let margin: CGFloat = 20
    private let model: ResultModel
    private let pasteboard: NSPasteboard
    private var clickMonitor: Any?
    private var isShowingLens: Bool?

    init(model: ResultModel, pasteboard: NSPasteboard = .general) {
        self.model = model
        self.pasteboard = pasteboard
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        model.onLayoutChange = { [weak self] in self?.updateContent() }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case " ": if model.phase == .translated { model.showsOriginal.toggle() }
        case "\u{1b}": close()
        default: super.keyDown(with: event)
        }
    }

    /// The app has no Edit menu, so these shortcuts are handled here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard event.type == .keyDown, modifiers == .command else { return super.performKeyEquivalent(with: event) }
        let text = firstResponder as? NSTextView
        switch event.charactersIgnoringModifiers {
        case "c":
            if let text, text.selectedRange().length > 0 {
                pasteboard.clearContents()
                pasteboard.setString((text.string as NSString).substring(with: text.selectedRange()), forType: .string)
            } else {
                model.copy(to: pasteboard)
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
        // Global monitors only see clicks in other apps, i.e. outside the popup.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
        model.start()
    }

    override func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        model.cancel()
        super.close()
    }

    private func updateContent() {
        guard isShowingLens != model.usesLens else { return }
        isShowingLens = model.usesLens
        if model.usesLens { showLens() } else { showCard() }
    }

    private func showLens() {
        let area = model.capture.frame
        let toolbar = Attachment.frame(size: LensView.toolbarSize, near: area, in: model.capture.visibleFrame)
        let window = area.union(toolbar).insetBy(dx: -Self.margin, dy: -Self.margin)
        func local(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX - window.minX, y: window.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        setContent(LensView(model: model, canvas: local(area), toolbar: local(toolbar)))
        hasShadow = false
        setFrame(window, display: true)
    }

    private func showCard() {
        setContent(CardView(model: model) { [weak self] size in self?.placeCard(size) })
        hasShadow = true
        placeCard(CGSize(width: CardView.width, height: 100))
    }

    private func placeCard(_ size: CGSize) {
        guard isShowingLens == false else { return }
        setFrame(Attachment.frame(size: size, near: model.capture.frame, in: model.capture.visibleFrame), display: true)
        invalidateShadow()
    }

    private func setContent(_ view: some View) {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        contentView = host
    }

    // AppKit would push a lens near the screen edge back inside, away from its text.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
