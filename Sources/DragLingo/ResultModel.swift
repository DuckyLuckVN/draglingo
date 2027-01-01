import AppKit
import DragLingoCore
import SwiftUI

@MainActor
@Observable
final class ResultModel {
    enum Phase: Equatable {
        case working
        case translated
        case failed(title: String, detail: String, settings: SystemSettings?)
    }

    enum Mode: String, Codable {
        case lens, text
    }

    enum Copied {
        case text, image
    }

    /// What was read and its translation. Everything else is worked out again from the picture.
    struct Result: Codable {
        var blocks: [TextBlock]
        var colors: [TextColors]
        var clearAreas: [CGRect]
        var styles: [TextStyle]
        var direction: Direction
        var texts: [String]
        /// Missing in pins from before 0.15.4.
        var translator: String?
    }

    struct Patch {
        let text: String
        let placement: LensPlacement
        let colors: TextColors
        let style: TextStyle
        /// Covers the original over a picture, where one plain color would stand out. In points.
        var picture: (image: CGImage, area: CGRect)?
    }

    let capture: Capture
    /// Fixed when the result opens, so changing the setting never moves it.
    let toolbarPosition: ToolbarPosition
    private(set) var phase = Phase.working {
        didSet {
            onLayoutChange?()
            if phase == .translated { onChange?() }
        }
    }
    private(set) var direction = Direction.englishToVietnamese
    private(set) var original = ""
    private(set) var patches: [Patch] = []
    /// What was just copied, for the checkmark.
    private(set) var copied: Copied?
    /// Set when another translator than the chosen one was used.
    private(set) var notice: String?
    /// Who is translating, or did.
    private(set) var translator: String?
    private var needsSetup = false
    /// Opens the setup of the chosen service; nil when that would not help.
    var setUpAgain: (() -> Void)? {
        guard needsSetup, case .service(let service) = settings.translator, let setUpService else { return nil }
        return { setUpService(service) }
    }
    var showsOriginal = false { didSet { onChange?() } }
    private(set) var isPinned = false { didSet { onChange?() } }
    /// Hidden, but still in the list of pinned results.
    var isMinimized = false { didSet { onChange?() } }
    var isHovered = false
    /// A pinned translation gets out of the way until the pointer is over it.
    var showsToolbar: Bool { !isPinned || isHovered }
    var mode: Mode {
        didSet {
            settings.lastMode = mode
            onLayoutChange?()
            onChange?()
        }
    }

    /// The text of the side being shown.
    var visibleText: String { showsOriginal ? original : patches.map(\.text).joined(separator: "\n") }

    /// macOS is asking for Touch ID or the password in front of the result.
    var isUnlockingKey: Bool { settings.isUnlockingKey }

    /// Failures need room for text, so they always use the card.
    var usesLens: Bool {
        if case .failed = phase { false } else { mode == .lens }
    }

    @ObservationIgnored var setUpService: ((AIService) -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onMinimize: (() -> Void)?
    @ObservationIgnored var onLayoutChange: (() -> Void)?
    /// Something a pin has to remember.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onTranslated: (() -> Void)?
    /// The last finished translation; nil before the first.
    @ObservationIgnored private(set) var result: Result?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let pasteboard: NSPasteboard
    @ObservationIgnored private var blocks: [TextBlock] = []
    @ObservationIgnored private var colors: [TextColors] = []
    @ObservationIgnored private var clearAreas: [CGRect] = []
    @ObservationIgnored private var styles: [TextStyle] = []
    @ObservationIgnored private var pictures: [(image: CGImage, area: CGRect)?] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var hideCheckmark: Task<Void, Never>?

    init(capture: Capture, settings: AppSettings, pasteboard: NSPasteboard = .general) {
        self.capture = capture
        self.settings = settings
        self.pasteboard = pasteboard
        mode = settings.startMode
        toolbarPosition = settings.toolbarPosition
    }

    /// A pin from the last time the app ran.
    init(_ pin: SavedPin, picture: CGImage, settings: AppSettings, pasteboard: NSPasteboard = .general) {
        capture = Capture(image: picture, frame: pin.frame, visibleFrame: pin.visibleFrame)
        self.settings = settings
        self.pasteboard = pasteboard
        mode = pin.mode
        toolbarPosition = pin.toolbarPosition
        result = pin.result
        direction = pin.result.direction
        translator = pin.result.translator
        showsOriginal = pin.showsOriginal
        isMinimized = pin.isMinimized
        isPinned = true
    }

    func start() {
        if let result { return show(again: result) }
        run { [self] in
            let image = capture.image
            blocks = try await TextRecognizer.blocks(in: image)
            guard !blocks.isEmpty else {
                phase = .failed(title: "No text found", detail: "Try a slightly larger area around the text.", settings: nil)
                return
            }
            let (colors, clearAreas, styles, pictures) = await Task.detached(priority: .userInitiated) { [blocks] in
                let colors = blocks.map { TextColors.sample(image, in: $0.box) }
                let clear = zip(blocks, colors).map {
                    // Outlined text is readable on any part of a picture.
                    $0.isOverPicture ? CGRect(x: 0, y: 0, width: image.width, height: image.height)
                        : TextColors.clearArea(image, around: $0.box, background: $1.background)
                }
                let styles = blocks.indices.map { index in
                    // A busy background hides how heavy the letters are, and bold stays readable.
                    if blocks[index].isOverPicture { return TextStyle(isBold: true, alignment: PictureText.alignment(of: blocks[index], among: blocks)) }
                    var style = TextStyle.detect(blocks[index], in: image, colors: colors[index])
                    if TextStyle.isCenteredLabel(blocks[index], within: clear[index], imageWidth: CGFloat(image.width)) { style.alignment = .center }
                    return style
                }
                return (colors, clear, styles, Self.pictures(behind: blocks, colors, in: image))
            }.value
            (self.colors, self.clearAreas, self.styles, self.pictures) = (colors, clearAreas, styles, pictures)
            original = blocks.map(\.text).joined(separator: "\n")
            direction = settings.translateTo.direction ?? Direction.detect(original)
            try await translate()
        }
    }

    private nonisolated static func pictures(behind blocks: [TextBlock], _ colors: [TextColors], in image: CGImage) -> [(image: CGImage, area: CGRect)?] {
        zip(blocks, colors).map { $0.isOverPicture ? PictureText.background(behind: $0.box, in: image, text: $1.text) : nil }
    }

    private func show(again result: Result) {
        (blocks, colors, clearAreas, styles) = (result.blocks, result.colors, result.clearAreas, result.styles)
        original = blocks.map(\.text).joined(separator: "\n")
        run { [self] in
            let image = capture.image
            pictures = await Task.detached { Self.pictures(behind: result.blocks, result.colors, in: image) }.value
            try Task.checkCancellation()
            show(result.texts)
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
        let chosen = settings.translator.title
        translator = chosen
        let result = try await Translator.translate(blocks.map(\.text), direction, with: settings.engine())
        try Task.checkCancellation()
        notice = result.notice
        needsSetup = result.needsSetup
        translator = result.usedFallback ? TranslatorChoice.apple.title : chosen
        show(result.texts)
        onTranslated?()
        if settings.copiesAutomatically { copy() }
    }

    private func show(_ texts: [String]) {
        let scale = CGFloat(capture.image.width) / capture.frame.width
        func points(_ box: CGRect) -> CGRect {
            CGRect(x: box.minX / scale, y: capture.frame.height - box.maxY / scale, width: box.width / scale, height: box.height / scale)
        }
        let placements = LensLayout.place(
            texts, over: blocks.map { points($0.box) }, lineHeights: blocks.map { $0.lineHeight / scale },
            within: clearAreas.map(points), styles: styles, in: capture.frame.size)
        patches = texts.indices.map { index in
            Patch(text: texts[index], placement: placements[index], colors: colors[index], style: styles[index],
                  picture: pictures[index].map { ($0.image, points($0.area)) })
        }
        result = Result(blocks: blocks, colors: colors, clearAreas: clearAreas, styles: styles, direction: direction, texts: texts, translator: translator)
        phase = .translated
    }
}
