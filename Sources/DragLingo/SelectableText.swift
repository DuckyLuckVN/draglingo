import SwiftUI

/// Native read-only text: selection, right-click menu, Look Up, Share, Speech.
struct SelectableText: NSViewRepresentable {
    let text: String
    let font: NSFont
    var color = NSColor.labelColor
    var lineSpacing: CGFloat = 0
    var alignment = NSTextAlignment.natural
    /// Highlight color; nil uses the system one.
    var highlight: (background: NSColor, text: NSColor)?
    /// Drawn around the letters.
    var outline: (color: NSColor, width: CGFloat)?

    func makeNSView(context: Context) -> TextView {
        let view = TextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.replaceLayoutManager(OutlineLayoutManager())
        return view
    }

    func updateNSView(_ view: TextView, context: Context) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.alignment = alignment
        let content = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        // Replacing the text would drop the user's selection.
        if view.textStorage?.isEqual(to: content) == false { view.textStorage?.setAttributedString(content) }
        (view.layoutManager as? OutlineLayoutManager)?.outline = outline
        // The outline of the outer letters reaches past the text.
        view.clipsToBounds = outline == nil
        if let highlight {
            view.selectedTextAttributes = [.backgroundColor: highlight.background, .foregroundColor: highlight.text]
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: TextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite, let storage = view.textStorage else { return nil }
        let height = storage.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                          options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return CGSize(width: width, height: height.rounded(.up))
    }

    final class TextView: NSTextView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// These keys belong to the popup, not to the text.
        override func keyDown(with event: NSEvent) {
            if [" ", "\u{1b}", "p", "P", "m", "M"].contains(event.charactersIgnoringModifiers) {
                window?.keyDown(with: event)
            } else {
                super.keyDown(with: event)
            }
        }

        /// Drops the editing commands AppKit adds even to read-only text.
        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = super.menu(for: event)
            let editing: Set<Selector> = [
                #selector(cut), #selector(paste), #selector(pasteAsPlainText), #selector(checkSpelling),
                #selector(orderFrontSubstitutionsPanel), #selector(NSFontManager.orderFrontFontPanel),
            ]
            func isEditing(_ item: NSMenuItem) -> Bool {
                item.action.map(editing.contains) == true || item.submenu?.items.contains(where: isEditing) == true
            }
            menu?.items.filter(isEditing).forEach { menu?.removeItem($0) }
            // Removing items can leave two dividers in a row.
            let items = menu?.items ?? []
            for (item, next) in zip(items, items.dropFirst()) where item.isSeparatorItem && next.isSeparatorItem {
                menu?.removeItem(item)
            }
            return menu
        }

        /// Only one text shows a selection at a time.
        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { setSelectedRange(NSRange(location: 0, length: 0)) }
            return resigned
        }
    }
}

/// Draws all outlines first, so they never cover a neighboring letter.
private final class OutlineLayoutManager: NSLayoutManager {
    var outline: (color: NSColor, width: CGFloat)?
    private var isOutlining = false

    override func drawGlyphs(forGlyphRange range: NSRange, at origin: NSPoint) {
        if outline != nil {
            isOutlining = true
            super.drawGlyphs(forGlyphRange: range, at: origin)
            isOutlining = false
        }
        super.drawGlyphs(forGlyphRange: range, at: origin)
    }

    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count: Int, font: NSFont,
                               textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any] = [:], in context: CGContext) {
        context.saveGState()
        if isOutlining, let outline {
            context.setTextDrawingMode(.stroke)
            context.setStrokeColor(outline.color.cgColor)
            context.setLineWidth(outline.width * 2)
            context.setLineJoin(.round)
        }
        super.showCGGlyphs(glyphs, positions: positions, count: count, font: font, textMatrix: textMatrix, attributes: attributes, in: context)
        context.restoreGState()
    }
}
