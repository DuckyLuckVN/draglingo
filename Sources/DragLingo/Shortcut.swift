import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    static let standard = Shortcut(keyCode: kVK_ANSI_T, modifiers: optionKey | shiftKey, key: "T")

    let keyCode: Int
    /// Carbon modifier flags.
    let modifiers: Int
    /// What the key is called on the user's keyboard.
    let key: String

    var label: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + key
    }

    var menuModifiers: NSEvent.ModifierFlags {
        let flags: [(Int, NSEvent.ModifierFlags)] = [(controlKey, .control), (optionKey, .option), (shiftKey, .shift), (cmdKey, .command)]
        return flags.filter { modifiers & $0.0 != 0 }.reduce(into: []) { $0.insert($1.1) }
    }

    /// Why this can't be a global shortcut, or nil when it can.
    var problem: String? {
        // Plain typing, and app shortcuts such as ⌘C, must keep working everywhere.
        if !key.hasPrefix("F") || key.count == 1 {
            if modifiers & (controlKey | optionKey | cmdKey) == 0 { return "Add ⌃, ⌥ or ⌘" }
            if modifiers == cmdKey { return "Add ⌃, ⌥ or ⇧, so app shortcuts keep working" }
        }
        return isUsedByMacOS ? "\(label) is used by macOS" : nil
    }

    private var isUsedByMacOS: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return entries.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && $0[kHISymbolicHotKeyCode] as? Int == keyCode
                && $0[kHISymbolicHotKeyModifiers] as? Int == modifiers
        }
    }
}

extension Shortcut {
    private static let names = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    init?(event: NSEvent) {
        let code = Int(event.keyCode)
        guard let key = Self.names[code] ?? event.characters(byApplyingModifiers: [])?.uppercased(), !key.isEmpty else { return nil }
        let flags: [(NSEvent.ModifierFlags, Int)] = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
        self.init(keyCode: code, modifiers: flags.filter { event.modifierFlags.contains($0.0) }.reduce(0) { $0 | $1.1 }, key: key)
    }
}

/// Keeps the global shortcut in step with the settings.
@MainActor
@Observable
final class ShortcutController {
    private(set) var problem: String?
    private(set) var isRecording = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let action: () -> Void
    @ObservationIgnored private var hotKey: HotKey?
    @ObservationIgnored private var monitor: Any?

    init(settings: AppSettings, action: @escaping () -> Void) {
        self.settings = settings
        self.action = action
        activate()
    }

    func record() {
        guard !isRecording else { return stopRecording() }
        isRecording = true
        problem = nil
        // Otherwise pressing the current shortcut would start a translation.
        hotKey = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.record(event) }
            return nil
        }
    }

    func stopRecording() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        activate()
    }

    func use(_ shortcut: Shortcut) {
        stopRecording()
        if let problem = shortcut.problem {
            self.problem = problem
            return
        }
        let previous = settings.shortcut
        settings.shortcut = shortcut
        activate()
        if let problem {
            settings.shortcut = previous
            activate()
            self.problem = problem
        }
    }

    private func record(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { return stopRecording() }
        if let shortcut = Shortcut(event: event) { use(shortcut) }
    }

    private func activate() {
        hotKey = nil
        let shortcut = settings.shortcut
        hotKey = HotKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            MainActor.assumeIsolated { self?.action() }
        }
        problem = hotKey == nil ? "\(shortcut.label) is used by another app" : nil
    }
}
