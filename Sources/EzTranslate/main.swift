import AppKit
import Carbon.HIToolbox

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var panel: ResultPanel?
    private var isCapturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let translate = NSMenuItem(title: "Translate Area", action: #selector(translateArea), keyEquivalent: "t")
        translate.keyEquivalentModifierMask = [.option, .shift]
        translate.target = self
        let menu = NSMenu()
        menu.addItem(translate)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit EzTranslate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "translate", accessibilityDescription: "EzTranslate")
        item.menu = menu
        statusItem = item

        hotKey = HotKey(keyCode: kVK_ANSI_T, modifiers: optionKey | shiftKey) { [weak self] in
            MainActor.assumeIsolated { self?.translateArea() }
        }
        if hotKey == nil {
            alert("Shortcut ⌥⇧T is unavailable", "Another app may be using it. You can still use the menu bar icon.")
        }
    }

    @objc private func translateArea() {
        guard !isCapturing else { return }
        // Without permission macOS captures only the wallpaper, so stop early.
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            alert("Allow EzTranslate to read your screen",
                  "Turn on EzTranslate under Screen Recording, then quit and reopen it. Your screen never leaves this Mac.",
                  settings: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
            return
        }
        panel?.close()
        isCapturing = true
        Task {
            defer { isCapturing = false }
            do {
                guard let capture = try await AreaSelector().select() else { return }
                let panel = ResultPanel(model: ResultModel(capture: capture))
                self.panel = panel
                panel.show()
            } catch {
                alert("Couldn’t capture the screen", error.localizedDescription)
            }
        }
    }

    private func alert(_ title: String, _ text: String, settings: String? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if settings != nil {
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Not Now")
        }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn, let url = settings.flatMap(URL.init(string:)) {
            NSWorkspace.shared.open(url)
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // The app only holds its delegate weakly.
    withExtendedLifetime(delegate) { app.run() }
}
