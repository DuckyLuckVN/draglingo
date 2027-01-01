import AppKit
import DragLingoCore
import Testing
@testable import DragLingo

@MainActor
@Suite(.serialized)
struct PinStoreTests {
    private let folder = URL.temporaryDirectory.appending(path: "DragLingoTests-\(UUID().uuidString)")
    private let settings = AppSettings(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!, keys: { _ in .temporary() })

    private func open() -> ResultPanels { ResultPanels(store: PinStore(folder: folder)) }
    private func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    private func translate(_ text: String, in results: ResultPanels) async throws -> ResultPanel {
        _ = NSApplication.shared
        let image = NSImage(size: NSSize(width: 300, height: 80), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            (text as NSString).draw(at: NSPoint(x: 20, y: 20), withAttributes: [.font: NSFont.systemFont(ofSize: 24), .foregroundColor: NSColor.black])
            return true
        }
        let capture = Capture(image: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!, frame: NSRect(x: -19500, y: -19500, width: 300, height: 80),
                              visibleFrame: NSRect(x: -20000, y: -20000, width: 1000, height: 1000))
        let panel = results.show(ResultModel(capture: capture, settings: settings, pasteboard: .withUniqueName()))
        try await finish(panel)
        return panel
    }

    private func finish(_ panel: ResultPanel) async throws {
        for _ in 0..<200 where panel.model.phase == .working { try await Task.sleep(for: .milliseconds(50)) }
        try #require(panel.model.phase == .translated)
    }

    private func reopen(_ results: ResultPanels) async throws -> ResultPanels {
        // As macOS does it: every window is closed on the way out.
        results.quit()
        results.panels.forEach { $0.close() }
        let again = open()
        again.restore(settings: settings)
        for panel in again.panels { try await finish(panel) }
        return again
    }

    @Test func pinsComeBackAsTheyWere() async throws {
        let results = open()
        let first = try await translate("Good morning", in: results)
        first.model.togglePin()
        first.setFrameOrigin(NSPoint(x: first.frame.minX + 60, y: first.frame.minY - 40))
        let second = try await translate("Good night", in: results)
        second.model.mode = .text
        try await Task.sleep(for: .milliseconds(300))
        second.model.showsOriginal = true
        second.minimize()

        let frame = first.frame, placements = first.model.patches.map(\.placement)
        let again = try await reopen(results)
        #expect(again.pinned.map(\.id) == [second.id, first.id])
        let one = again.panels[0], two = again.panels[1]
        #expect(one.isVisible && one.frame == frame)
        #expect(one.model.visibleText == "Chào buổi sáng" && one.model.original == "Good morning")
        #expect(one.model.patches.map(\.placement) == placements)
        #expect(one.model.translator == "Apple Translate")
        #expect(one.model.capture.image.width == first.model.capture.image.width)
        #expect(two.model.isMinimized && !two.isVisible && two.model.mode == .text && two.model.showsOriginal)

        // Still a full result: it can be swapped, and keeps its place a second time.
        one.model.swap()
        try await finish(one)
        #expect(one.model.direction == .vietnameseToEnglish)
        let third = try await reopen(again)
        #expect(third.panels[0].frame == frame && third.panels[0].model.direction == .vietnameseToEnglish)
    }

    @Test func onlyRemovingDeletesTheFiles() async throws {
        let results = open()
        let panel = try await translate("Good morning", in: results)
        results.finishSaving()
        #expect(files().isEmpty)
        panel.model.togglePin()
        results.finishSaving()
        #expect(files() == ["\(panel.id.uuidString).json", "\(panel.id.uuidString).png"])
        for file in files() {
            let mode = try FileManager.default.attributesOfItem(atPath: folder.appending(path: file).path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
        }
        panel.cancelOperation(nil)
        panel.clickedOutside()
        results.finishSaving()
        #expect(files().count == 2)

        let again = try await reopen(results)
        again.panels[0].close()
        again.finishSaving()
        #expect(files().isEmpty)
    }

    @Test func unpinningAlsoForgets() async throws {
        let results = open()
        let panel = try await translate("Good morning", in: results)
        panel.model.togglePin()
        results.finishSaving()
        panel.model.togglePin()
        results.finishSaving()
        #expect(files().isEmpty)
        panel.close()
    }

    @Test func pinningWhileTranslatingSavesWhenReady() async throws {
        let results = open()
        let source = try await translate("Good morning", in: results)
        let panel = results.show(ResultModel(capture: source.model.capture, settings: settings, pasteboard: .withUniqueName()))
        panel.model.togglePin()
        try await finish(panel)
        results.finishSaving()
        #expect(files().count == 2)
        panel.close()
    }

    @Test func damagedFilesAreSkippedAndKept() async throws {
        let results = open()
        let panel = try await translate("Good morning", in: results)
        panel.model.togglePin()
        results.finishSaving()
        try Data("{}".utf8).write(to: folder.appending(path: "other.json"))
        let again = try await reopen(results)
        #expect(again.panels.map(\.id) == [panel.id])
        #expect(files().contains("other.json"))
        again.closePinned()
    }

    @Test func pinFromAMissingScreenMovesToTheMainOne() async throws {
        let results = open()
        let panel = try await translate("Good morning", in: results)
        defer { panel.close() }
        let here = panel.frame.insetBy(dx: -100, dy: -100), gone = panel.frame
        panel.keepReachable(on: [here])
        #expect(panel.frame == gone)
        let other = NSRect(x: -30000, y: -30000, width: 1000, height: 800)
        panel.keepReachable(on: [other])
        #expect(other.contains(panel.frame))
    }
}
