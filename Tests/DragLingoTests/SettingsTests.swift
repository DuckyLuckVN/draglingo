import AppKit
import Carbon.HIToolbox
import Testing
@testable import DragLingo

@MainActor
struct SettingsTests {
    private let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!

    @Test func startsWithTodaysBehavior() async {
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        #expect(settings.shortcut.label == "⌥⇧T")
        #expect(await settings.engine() == .apple)
        #expect(settings.translateTo.direction == nil)
        #expect(settings.startMode == .lens)
        #expect(settings.toolbarPosition == .topRight)
        #expect(!settings.copiesAutomatically)
    }

    @Test func remembersEverything() {
        let new = Shortcut(keyCode: kVK_ANSI_L, modifiers: controlKey | cmdKey, key: "L")
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        settings.shortcut = new
        settings.translator = .service(.gemini)
        settings.translateTo = .english
        settings.openIn = .text
        settings.toolbarPosition = .bottomLeft
        settings.copiesAutomatically = true
        settings.lastMode = .text

        let reloaded = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        #expect(reloaded.shortcut == new)
        #expect(reloaded.translator == .service(.gemini))
        #expect(reloaded.translateTo == .english)
        #expect(reloaded.openIn == .text)
        #expect(reloaded.toolbarPosition == .bottomLeft)
        #expect(reloaded.copiesAutomatically)
        #expect(reloaded.lastMode == .text)
    }

    @Test func ignoresBrokenSavedValues() {
        defaults.set(Data("junk".utf8), forKey: "shortcut")
        defaults.set("junk", forKey: "openIn")
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        #expect(settings.shortcut == .standard)
        #expect(settings.openIn == .lastUsed)
    }

    @Test func fixedViewWinsOverLastUsed() {
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        settings.lastMode = .text
        #expect(settings.startMode == .text)
        settings.openIn = .lens
        #expect(settings.startMode == .lens)
    }

    @Test func rejectsShortcutsThatWouldBreakTyping() {
        #expect(Shortcut(keyCode: kVK_ANSI_T, modifiers: 0, key: "T").problem != nil)
        #expect(Shortcut(keyCode: kVK_ANSI_F, modifiers: shiftKey, key: "F").problem != nil)
        #expect(Shortcut(keyCode: kVK_ANSI_C, modifiers: cmdKey, key: "C").problem != nil)
        #expect(Shortcut.standard.problem == nil)
        #expect(Shortcut(keyCode: kVK_F19, modifiers: 0, key: "F19").problem == nil)
    }

    @Test func readsKeysFromEvents() throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                                                  context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: UInt16(kVK_Space)))
        #expect(Shortcut(event: event)?.label == "⇧⌘Space")
    }

    @Test func badShortcutKeepsTheOldOne() {
        _ = NSApplication.shared
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        settings.shortcut = Shortcut(keyCode: kVK_F19, modifiers: controlKey | optionKey | cmdKey, key: "F19")
        let controller = ShortcutController(settings: settings) {}
        #expect(controller.problem == nil)
        controller.use(Shortcut(keyCode: kVK_ANSI_C, modifiers: cmdKey, key: "C"))
        #expect(controller.problem != nil)
        #expect(settings.shortcut.key == "F19")
        controller.use(Shortcut(keyCode: kVK_F18, modifiers: controlKey | optionKey | cmdKey, key: "F18"))
        #expect(controller.problem == nil)
        #expect(settings.shortcut.key == "F18")
    }

    /// There is no Edit menu, so the window must route these itself.
    @Test func editShortcutsReachTheFocusedField() throws {
        _ = NSApplication.shared
        let settings = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        settings.shortcut = Shortcut(keyCode: kVK_F17, modifiers: controlKey | optionKey | cmdKey, key: "F17")
        let window = SettingsWindow(settings: settings, shortcut: ShortcutController(settings: settings) {}, updates: Updates(defaults: defaults))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        text.string = "key"
        window.contentView?.addSubview(text)
        window.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                                  characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: UInt16(kVK_ANSI_A)))
        #expect(window.performKeyEquivalent(with: event))
        #expect(text.selectedRange().length == 3)
    }
}
