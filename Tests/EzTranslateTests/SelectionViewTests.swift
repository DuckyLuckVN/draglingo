import AppKit
import Testing
@testable import EzTranslate

@MainActor
struct SelectionViewTests {
    private final class Result { var areas: [NSRect?] = [] }
    private let result = Result()
    private let view: SelectionView
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: .borderless, backing: .buffered, defer: true)

    init() {
        _ = NSApplication.shared
        let context = CGContext(data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        view = SelectionView(image: context.makeImage()!, size: NSSize(width: 800, height: 600)) { [result] in result.areas.append($0) }
        window.isReleasedWhenClosed = false
        window.contentView = view
    }

    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func hintFollowsThePointerAndHidesWhileDragging() {
        view.mouseMoved(with: mouse(.mouseMoved, 100, 500))
        let first = view.hint.frame.origin
        #expect(!view.hint.isHidden)
        view.mouseMoved(with: mouse(.mouseMoved, 300, 400))
        #expect(view.hint.frame.origin != first)
        view.mouseDown(with: mouse(.leftMouseDown, 300, 400))
        #expect(view.hint.isHidden)
    }

    @Test func clickKeepsWaitingAndShowsTheHintAgain() {
        view.mouseDown(with: mouse(.leftMouseDown, 300, 400))
        view.mouseUp(with: mouse(.leftMouseUp, 302, 401))
        #expect(result.areas.isEmpty)
        #expect(!view.hint.isHidden)
    }

    @Test func dragInAnyDirectionReturnsTheArea() {
        view.mouseDown(with: mouse(.leftMouseDown, 400, 300))
        view.mouseDragged(with: mouse(.leftMouseDragged, 200, 200))
        view.mouseUp(with: mouse(.leftMouseUp, 100, 100))
        #expect(result.areas == [NSRect(x: 100, y: 100, width: 300, height: 200)])
    }

    @Test func rightClickCancels() {
        view.rightMouseDown(with: mouse(.rightMouseDown, 10, 10))
        #expect(result.areas == [nil])
    }

    @Test func hintNeverSwallowsTheMouse() {
        view.mouseMoved(with: mouse(.mouseMoved, 100, 500))
        #expect(view.hitTest(NSPoint(x: view.hint.frame.midX, y: view.hint.frame.midY)) === view)
    }
}
