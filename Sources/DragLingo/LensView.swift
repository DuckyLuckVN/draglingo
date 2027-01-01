import DragLingoCore
import SwiftUI

/// The captured area with translations painted over the original text, plus a toolbar.
struct LensView: View {
    static let toolbarSize = CGSize(width: 614, height: 44)

    let model: ResultModel
    /// Both relative to the window, top-left origin.
    let canvas: CGRect
    let toolbar: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            LensPicture(model: model)
                .frame(width: canvas.width, height: canvas.height)
                .clipShape(.rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(model.isPinned ? Color.brand : .white.opacity(0.35), lineWidth: model.isPinned ? 1.5 : 1).allowsHitTesting(false) }
                .shadow(color: .black.opacity(0.35), radius: 10, y: 3)
                .offset(x: canvas.minX, y: canvas.minY)
            controls
                .frame(width: toolbar.width, height: toolbar.height)
                .background { DragArea() }
                .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.7)), in: .capsule)
                .opacity(model.showsToolbar ? 1 : 0)
                .allowsHitTesting(model.showsToolbar)
                .animation(.easeOut(duration: 0.15), value: model.showsToolbar)
                .offset(x: toolbar.minX, y: toolbar.minY)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var controls: some View {
        HStack(spacing: 4) {
            DragGrip()
            LanguageBar(model: model)
            Spacer(minLength: 4)
            if model.phase == .working {
                ProgressView().controlSize(.small).padding(.trailing, 4)
            } else {
                if let notice = model.notice { NoticeButton(notice: notice, setUp: model.setUpAgain) }
                SideSwitch(model: model).padding(.trailing, 4)
                CopyTextButton(model: model)
            }
            CopyImageButton(model: model)
            PinButton(model: model)
            IconButton("Show as text", symbol: "text.alignleft") { model.mode = .text }
            MinimizeButton(model: model)
            CloseButton(model: model)
        }
        .padding(.leading, 12).padding(.trailing, 8)
    }
}

/// The captured picture with its translations.
struct LensPicture: View {
    let model: ResultModel
    /// Plain text that ignores the mouse and always shows the translation.
    var isPreview = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(decorative: model.capture.image, scale: 1).resizable()
            if !isPreview { DragArea() }
            if model.phase == .working {
                Color.black.opacity(0.25)
            } else if isPreview || !model.showsOriginal {
                // All covers first, so none hides a neighboring translation.
                ForEach(Array(model.patches.enumerated()), id: \.offset) { _, patch in
                    if let picture = patch.picture {
                        Image(decorative: picture.image, scale: 1).resizable().interpolation(.high)
                            .frame(width: picture.area.width, height: picture.area.height)
                            .offset(x: picture.area.minX, y: picture.area.minY)
                            .allowsHitTesting(false)
                    }
                }
                ForEach(Array(model.patches.enumerated()), id: \.offset) { _, patch in PatchView(patch: patch, isPreview: isPreview) }
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.phase)
        .animation(.easeOut(duration: 0.12), value: model.showsOriginal)
    }
}

private struct PatchView: View {
    let patch: ResultModel.Patch
    let isPreview: Bool

    var body: some View {
        let rect = patch.placement.rect
        let text = NSColor(Color(patch.colors.text)), background = NSColor(Color(patch.colors.background))
        let font = patch.style.font(size: patch.placement.fontSize)
        Group {
            if isPreview {
                plain(font).foregroundStyle(Color(text)).background {
                    if let outline {
                        ForEach(0..<12) { step in
                            let angle = Double(step) * .pi / 6
                            plain(font).foregroundStyle(Color(outline.color)).offset(x: cos(angle) * outline.width, y: sin(angle) * outline.width)
                        }
                    }
                }
            } else {
                // Inverted highlight, so it is visible on any background.
                SelectableText(text: patch.text, font: font, color: text, alignment: alignment.native,
                               highlight: (background: text, text: background), outline: outline)
            }
        }
            .frame(width: rect.width, height: rect.height, alignment: alignment.frame)
            .padding(2)
            .background(patch.picture == nil ? Color(patch.colors.background) : .clear, in: .rect(cornerRadius: 3))
            .offset(x: rect.minX - 2, y: rect.minY - 2)
    }
}

private extension PatchView {
    func plain(_ font: NSFont) -> some View {
        Text(patch.text).font(Font(font)).multilineTextAlignment(alignment.text)
            // Never cut off with an ellipsis.
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Keeps letters readable over a picture, as games and subtitles do.
    var outline: (color: NSColor, width: CGFloat)? {
        guard patch.picture != nil else { return nil }
        return (patch.colors.text.isLight ? NSColor(white: 0.06, alpha: 1) : .white, max(1, patch.placement.fontSize * 0.07))
    }

    var alignment: (frame: Alignment, text: TextAlignment, native: NSTextAlignment) {
        switch patch.style.alignment {
        case .left: (.leading, .leading, .left)
        case .center: (.center, .center, .center)
        case .right: (.trailing, .trailing, .right)
        }
    }
}

private extension Color {
    init(_ rgb: RGB) { self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue) }
}
