import AppKit
import EzTranslateCore
import SwiftUI

@MainActor
@Observable
final class ResultModel {
    enum Phase: Equatable {
        case working
        case translated
        case failed(title: String, detail: String, settings: SystemSettings?)
    }

    enum Mode: String {
        case lens, text
    }

    enum Copied {
        case text, image
    }

    struct Patch {
        let text: String
        let placement: LensPlacement
        let colors: TextColors
        let style: TextStyle
    }

    let capture: Capture
    /// Fixed when the result opens, so changing the setting never moves it.
    let toolbarPosition: ToolbarPosition
    private(set) var phase = Phase.working { didSet { onLayoutChange?() } }
    private(set) var direction = Direction.englishToVietnamese
    private(set) var original = ""
    private(set) var patches: [Patch] = []
    /// What was just copied, for the checkmark.
    private(set) var copied: Copied?
    /// Set when another translator than the chosen one was used.
    private(set) var notice: String?
    private(set) var needsGeminiKey = false
    var showsOriginal = false
    private(set) var isPinned = false
    /// Hidden, but still in the list of pinned results.
    var isMinimized = false
    var isHovered = false
    /// A pinned translation gets out of the way until the pointer is over it.
    var showsToolbar: Bool { !isPinned || isHovered }
    var mode: Mode {
        didSet {
            settings.lastMode = mode
            onLayoutChange?()
        }
    }

    /// The text of the side being shown.
    var visibleText: String { showsOriginal ? original : patches.map(\.text).joined(separator: "\n") }

    /// macOS is asking for Touch ID or the password in front of the result.
    var isUnlockingKey: Bool { settings.geminiKey.isUnlocking }

    /// Failures need room for text, so they always use the card.
    var usesLens: Bool {
        if case .failed = phase { false } else { mode == .lens }
    }

    @ObservationIgnored var setUpGemini: (() -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onMinimize: (() -> Void)?
    @ObservationIgnored var onLayoutChange: (() -> Void)?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private var blocks: [TextBlock] = []
    @ObservationIgnored private var colors: [TextColors] = []
    @ObservationIgnored private var clearAreas: [CGRect] = []
    @ObservationIgnored private var styles: [TextStyle] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var hideCheckmark: Task<Void, Never>?

    init(capture: Capture, settings: AppSettings, pasteboard: NSPasteboard = .general) {
        self.capture = capture
        self.settings = settings
        self.pasteboard = pasteboard
        mode = settings.startMode
        toolbarPosition = settings.toolbarPosition
    }

    func start() {
        run { [self] in
            let image = capture.image
            blocks = try await TextRecognizer.blocks(in: image)
            guard !blocks.isEmpty else {
                phase = .failed(title: "No text found", detail: "Try a slightly larger area around the text.", settings: nil)
                return
            }
            (colors, clearAreas, styles) = await Task.detached(priority: .userInitiated) { [blocks] in
                let colors = blocks.map { TextColors.sample(image, in: $0.box) }
                let clear = zip(blocks, colors).map { TextColors.clearArea(image, around: $0.box, background: $1.background) }
                let styles = blocks.indices.map { index in
                    var style = TextStyle.detect(blocks[index], in: image, colors: colors[index])
                    if TextStyle.isCenteredLabel(blocks[index], within: clear[index], imageWidth: CGFloat(image.width)) { style.alignment = .center }
                    return style
                }
                return (colors, clear, styles)
            }.value
            original = blocks.map(\.text).joined(separator: "\n")
            direction = settings.translateTo.direction ?? Direction.detect(original)
            try await translate()
        }
    }

    func swap() {
        guard phase == .translated else { return }
        direction = direction.swapped
        showsOriginal = false
        phase = .working
        run { [self] in try await translate() }
    }

    func copy() {
        guard phase == .translated else { return }
        if copy(visibleText) { confirm(.text) }
    }

    /// The side being shown as a picture, at the sharpness of the capture.
    func copyImage() {
        guard let image = visibleImage else { return }
        let bitmap = NSBitmapImageRep(cgImage: image)
        // Points, not pixels, so it pastes at the size it had on screen.
        bitmap.size = capture.frame.size
        guard let png = bitmap.representation(using: .png, properties: [:]), let tiff = bitmap.tiffRepresentation else { return }
        pasteboard.clearContents()
        if pasteboard.setData(png, forType: .png), pasteboard.setData(tiff, forType: .tiff) { confirm(.image) }
    }

    private var visibleImage: CGImage? {
        guard phase == .translated, !showsOriginal else { return capture.image }
        let size = capture.frame.size
        let renderer = ImageRenderer(content: LensPicture(model: self, isPreview: true).frame(width: size.width, height: size.height))
        renderer.scale = CGFloat(capture.image.width) / size.width
        return renderer.cgImage
    }

    private func confirm(_ what: Copied) {
        copied = what
        hideCheckmark?.cancel()
        hideCheckmark = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copied = nil }
        }
    }

    @discardableResult
    func copy(_ text: String) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    /// The first words, for lists.
    var title: String {
        switch phase {
        case .working: "Translating…"
        case .failed(let title, _, _): title
        case .translated: String(patches.map(\.text).joined(separator: " ").prefix(80))
        }
    }

    func togglePin() {
        if case .failed = phase { return }
        isPinned.toggle()
    }

    func cancel() { task?.cancel() }

    private func run(_ work: @escaping () async throws -> Void) {
        task?.cancel()
        task = Task {
            do { try await work() } catch {
                guard !Task.isCancelled else { return }
                let missing = error is TranslatorError
                phase = .failed(
                    title: missing ? "Languages not installed" : "Couldn’t translate",
                    detail: error.localizedDescription,
                    settings: missing ? .languages : nil)
            }
        }
    }

    private func translate() async throws {
        let result = try await Translator.translate(blocks.map(\.text), direction, with: settings.engine())
        try Task.checkCancellation()
        let texts = result.texts
        notice = result.notice
        needsGeminiKey = result.needsGeminiKey
        let scale = CGFloat(capture.image.width) / capture.frame.width
        func points(_ box: CGRect) -> CGRect {
            CGRect(x: box.minX / scale, y: capture.frame.height - box.maxY / scale, width: box.width / scale, height: box.height / scale)
        }
        let placements = LensLayout.place(
            texts, over: blocks.map { points($0.box) }, lineHeights: blocks.map { $0.lineHeight / scale },
            within: clearAreas.map(points), styles: styles, in: capture.frame.size)
        patches = texts.indices.map { Patch(text: texts[$0], placement: placements[$0], colors: colors[$0], style: styles[$0]) }
        phase = .translated
        if settings.copiesAutomatically { copy() }
    }
}
