import AppKit
import DragLingoCore
import Testing
@testable import DragLingo

@MainActor
@Suite(.serialized)
struct ResultPanelTests {
    private let pasteboard = NSPasteboard.withUniqueName()
    private let settings = AppSettings(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!,
                                       keys: { _ in .temporary() })

    /// Shows a finished translation of "Good morning", away from the visible screen.
    private func makePanel(_ mode: ResultModel.Mode? = nil) async throws -> (ResultPanel, ResultModel) {
        let model = makeModel()
        if let mode { model.mode = mode }
        let panel = ResultPanel(model: model)
        panel.show()
        for _ in 0..<200 where model.phase == .working { try await Task.sleep(for: .milliseconds(50)) }
        try #require(model.phase == .translated)
        try await Task.sleep(for: .milliseconds(300))
        return (panel, model)
    }

    private func makeModel() -> ResultModel {
        _ = NSApplication.shared
        let image = NSImage(size: NSSize(width: 300, height: 80), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            ("Good morning" as NSString).draw(at: NSPoint(x: 20, y: 20), withAttributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
            return true
        }
        let far = NSRect(x: -20000, y: -20000, width: 1000, height: 1000)
        return ResultModel(capture: Capture(image: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!,
                                            frame: NSRect(x: -19500, y: -19500, width: 300, height: 80), visibleFrame: far),
                           settings: settings, pasteboard: pasteboard)
    }

    private func textViews(in view: NSView?) -> [NSTextView] {
        guard let view else { return [] }
        return (view as? NSTextView).map { [$0] } ?? view.subviews.flatMap { textViews(in: $0) }
    }

    private func press(_ key: String, _ modifiers: NSEvent.ModifierFlags = [], in panel: NSPanel) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: panel.windowNumber,
                                     context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false,
                                     keyCode: key == " " ? 49 : key == "\u{1b}" ? 53 : key == "c" ? 8 : 0)!
        if modifiers.contains(.command) { _ = panel.performKeyEquivalent(with: event) } else { panel.sendEvent(event) }
    }

    @Test(arguments: [ResultModel.Mode.lens, .text])
    func copiesSelectionOrEverything(mode: ResultModel.Mode) async throws {
        let (panel, _) = try await makePanel(mode)
        defer { panel.close() }
        press("c", .command, in: panel)
        #expect(pasteboard.string(forType: .string) == "Chào buổi sáng")

        let text = try #require(textViews(in: panel.contentView).first)
        #expect(panel.makeFirstResponder(text))
        text.setSelectedRange((text.string as NSString).range(of: "buổi"))
        press("c", .command, in: panel)
        #expect(pasteboard.string(forType: .string) == "buổi")

        press("a", .command, in: panel)
        #expect(text.selectedRange().length == (text.string as NSString).length)
    }

    @Test func spaceSwitchesSidesAndCopyFollows() async throws {
        let (panel, model) = try await makePanel(.text)
        defer { panel.close() }
        let text = try #require(textViews(in: panel.contentView).first)
        panel.makeFirstResponder(text)
        press(" ", in: panel)
        #expect(model.showsOriginal)
        press("c", .command, in: panel)
        #expect(pasteboard.string(forType: .string) == "Good morning")
        press(" ", in: panel)
        #expect(!model.showsOriginal)
    }

    @Test func appliesSettings() async throws {
        settings.translateTo = .english
        settings.openIn = .text
        settings.copiesAutomatically = true
        let (panel, model) = try await makePanel()
        defer { panel.close() }
        #expect(model.direction == .vietnameseToEnglish)
        #expect(model.mode == .text)
        #expect(pasteboard.string(forType: .string) == model.visibleText)
    }

    @Test func geminiWithoutKeyFallsBackAndSaysSo() async throws {
        settings.translator = .service(.gemini)
        let (panel, model) = try await makePanel()
        defer { panel.close() }
        #expect(model.visibleText == "Chào buổi sáng")
        #expect(model.notice?.contains("Gemini needs a key") == true)
        // Names who really did it.
        #expect(model.translator == "Apple Translate")
        var asked: AIService?
        model.setUpService = { asked = $0 }
        model.setUpAgain?()
        #expect(asked == .gemini)
    }

    @Test func namesTheTranslatorWhileWorkingAndAfter() async throws {
        settings.translator = .service(.script)
        let script = FileManager.default.temporaryDirectory.appending(path: "hook-\(UUID().uuidString).sh")
        try Data("#!/bin/sh\nsleep 1\necho '{\"translations\":[\"Xin chào\"]}'".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        _ = settings.save(try #require(AIConnection.script(script)))
        let model = makeModel()
        model.start()
        for _ in 0..<200 where model.translator == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.phase == .working && model.translator == AIService.script.title)
        for _ in 0..<200 where model.phase == .working { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.visibleText == "Xin chào" && model.translator == AIService.script.title)
    }

    @Test func leavesClipboardAloneByDefault() async throws {
        pasteboard.clearContents()
        pasteboard.setString("mine", forType: .string)
        let (panel, _) = try await makePanel()
        defer { panel.close() }
        #expect(pasteboard.string(forType: .string) == "mine")
    }

    @Test func rightClickMenuHasNoEditingCommands() async throws {
        let (panel, _) = try await makePanel(.lens)
        defer { panel.close() }
        let text = try #require(textViews(in: panel.contentView).first)
        let click = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: text.convert(NSPoint(x: 5, y: 5), to: nil), modifierFlags: [],
                                                    timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let items = try #require(text.menu(for: click)).items
        print("MENU:", items.map(\.title))
        #expect(items.contains { $0.action == #selector(NSText.copy(_:)) })
        #expect(!items.contains { $0.action == #selector(NSText.paste(_:)) || $0.action == #selector(NSText.cut(_:)) })
    }

    @Test func escapeClosesWhileTextIsFocused() async throws {
        let (panel, _) = try await makePanel(.lens)
        panel.makeFirstResponder(textViews(in: panel.contentView).first)
        press("\u{1b}", in: panel)
        #expect(!panel.isVisible)
    }

    @Test func onlyPinnedResultsSurviveOutsideClicksAndNewTranslations() {
        let results = ResultPanels()
        let first = results.show(makeModel())
        press("p", in: first)
        #expect(results.hasPinned)
        first.clickedOutside()
        let second = results.show(makeModel())
        press("p", in: second)
        let third = results.show(makeModel())
        #expect(results.panels == [first, second, third])

        third.clickedOutside()
        #expect(results.panels == [first, second])
        // Esc only hides a pin; removing it takes the close button.
        press("\u{1b}", in: first)
        #expect(results.panels == [first, second] && first.model.isMinimized)
        first.close()
        #expect(results.panels == [second])
        #expect(!first.isVisible && second.isVisible)
        results.closePinned()
        #expect(results.panels.isEmpty && !second.isVisible)
    }

    @Test func unpinnedResultsCloseAgain() {
        let results = ResultPanels()
        let panel = results.show(makeModel())
        press("p", in: panel)
        press("p", in: panel)
        panel.clickedOutside()
        #expect(results.panels.isEmpty)
    }

    @Test func pinnedToolbarShowsOnlyUnderThePointer() async throws {
        let model = makeModel()
        let panel = ResultPanel(model: model)
        #expect(model.showsToolbar)
        model.togglePin()
        #expect(!model.showsToolbar)
        panel.setHovered(true)
        #expect(model.showsToolbar)
        panel.setHovered(false)
        #expect(model.showsToolbar)
        try await Task.sleep(for: .milliseconds(800))
        #expect(!model.showsToolbar)
    }

    @Test func switchingViewsKeepsADraggedPosition() async throws {
        let (panel, model) = try await makePanel(.lens)
        defer { panel.close() }
        let start = panel.frame
        panel.setFrameOrigin(NSPoint(x: start.minX + 120, y: start.minY + 70))
        model.mode = .text
        try await Task.sleep(for: .milliseconds(300))
        model.mode = .lens
        #expect(panel.frame == start.offsetBy(dx: 120, dy: 70))
    }

    @Test func pinKeyWorksWhileTextIsFocused() async throws {
        let (panel, model) = try await makePanel(.lens)
        defer { panel.close() }
        panel.makeFirstResponder(textViews(in: panel.contentView).first)
        press("p", in: panel)
        #expect(model.isPinned)
    }

    @Test func minimizingPinsAndRestoringBringsItBackAsItWas() async throws {
        let (panel, model) = try await makePanel(.text)
        defer { panel.close() }
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + 50, y: panel.frame.minY + 30))
        let frame = panel.frame
        press("m", in: panel)
        #expect(model.isPinned && model.isMinimized && !panel.isVisible)
        panel.restore()
        #expect(panel.isVisible && !model.isMinimized)
        #expect(panel.frame == frame)
        #expect(model.mode == .text)
    }

    @Test func pinnedListIsNewestFirstAndSkipsUnpinned() {
        let results = ResultPanels()
        let first = results.show(makeModel())
        press("p", in: first)
        let second = results.show(makeModel())
        press("m", in: second)
        let third = results.show(makeModel())
        #expect(results.pinned == [second, first])
        third.close()
        results.closePinned()
        #expect(!results.hasPinned)
    }

    @Test func dragScreenListPreviewsAndLeavesRoomToDrag() async throws {
        let results = ResultPanels()
        let panel = results.show(makeModel())
        press("m", in: panel)
        defer { results.closePinned() }
        var areas: [NSRect?] = []
        let shelf = PinShelf(results: results) { _ in }
        let view = SelectionView(image: makeModel().capture.image, size: NSSize(width: 1200, height: 700), shelf: shelf) { areas.append($0) }
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1200, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }

        let row = try #require(shelf.rowFrames[ObjectIdentifier(panel)])
        // From the shelf's space (top-left origin, inset 16 and 40) to the window's.
        let x = 1200 - 16 - PinShelf.width + row.midX, y = 700 - 40 - row.midY
        view.mouseMoved(with: mouse(.mouseMoved, x, y))
        #expect(shelf.hovered === panel)
        #expect(view.hint.isHidden)
        #expect(view.hitTest(NSPoint(x: x, y: y)) !== view)

        view.mouseMoved(with: mouse(.mouseMoved, 700, 350))
        #expect(shelf.hovered == nil)
        #expect(!view.hint.isHidden)
        #expect(view.hitTest(NSPoint(x: 700, y: 350)) === view)
        view.mouseDown(with: mouse(.leftMouseDown, 700, 350))
        // The list hides while dragging, so its spot can be selected too.
        #expect(view.hitTest(NSPoint(x: x, y: y)) === view)
        view.mouseUp(with: mouse(.leftMouseUp, 1100, 450))
        #expect(areas == [NSRect(x: 700, y: 350, width: 400, height: 100)])
    }

    @Test(arguments: [ResultModel.Mode.lens, .text])
    func emptySpaceMovesTheResultButTextDoesNot(mode: ResultModel.Mode) async throws {
        let (panel, _) = try await makePanel(mode)
        defer { panel.close() }
        let content = try #require(panel.contentView)
        let text = try #require(textViews(in: content).first)
        let onText = text.convert(NSPoint(x: 10, y: text.bounds.midY), to: nil)
        #expect(content.hitTest(onText) === text)

        // Just below the text: picture in one view, card padding in the other.
        let empty = text.convert(NSPoint(x: 10, y: text.bounds.maxY + 8), to: nil)
        let area = try #require(content.hitTest(empty) as? DragView)
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let start = panel.frame
        area.mouseDown(with: mouse(.leftMouseDown, empty))
        area.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: empty.x + 40, y: empty.y - 25)))
        area.mouseUp(with: mouse(.leftMouseUp, empty))
        #expect(panel.frame == start.offsetBy(dx: 40, dy: -25))
    }

    private func copiedImage() throws -> NSBitmapImageRep {
        try #require(pasteboard.data(forType: .png).flatMap(NSBitmapImageRep.init))
    }

    @Test(arguments: [ResultModel.Mode.lens, .text])
    func copiesTheShownSideAsAPicture(mode: ResultModel.Mode) async throws {
        let (panel, model) = try await makePanel(mode)
        defer { panel.close() }
        press("C", [.command, .shift], in: panel)
        #expect(model.copied == .image)
        let translated = try copiedImage()
        #expect(translated.pixelsWide == model.capture.image.width && translated.pixelsHigh == model.capture.image.height)
        #expect(abs(translated.size.width - 300) < 1)
        #expect(pasteboard.data(forType: .tiff) != nil)
        let shown = try await TextRecognizer.blocks(in: #require(translated.cgImage)).map(\.text)
        #expect(shown == ["Chào buổi sáng"])

        press(" ", in: panel)
        press("C", [.command, .shift], in: panel)
        let original = try await TextRecognizer.blocks(in: #require(copiedImage().cgImage)).map(\.text)
        #expect(original == ["Good morning"])

        press("c", .command, in: panel)
        #expect(model.copied == .text)
        #expect(pasteboard.string(forType: .string) == "Good morning")
        #expect(pasteboard.data(forType: .png) == nil)
    }

    @Test func pictureCanBeCopiedBeforeTheTranslationIsReady() throws {
        let model = makeModel()
        model.copyImage()
        #expect(try copiedImage().pixelsWide == model.capture.image.width)
    }
}
