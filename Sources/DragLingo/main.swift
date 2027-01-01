import AppKit
import DragLingoCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let settings = AppSettings(keys: KeyFile.standard)
    private var shortcut: ShortcutController?
    private let results = ResultPanels(store: .standard)
    private let welcome = Welcome()
    private var welcomeWindow: WelcomeWindow?
    private var closePinnedItem: NSMenuItem?
    private var settingsWindow: SettingsWindow?
    private let updates = Updates()
    private var updateItem: NSMenuItem?
    private var updateWindow: UpdateWindow?
    private var isAnnouncing = false
    private var isCapturing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let shortcut = ShortcutController(settings: settings) { [weak self] in self?.translateArea() }
        self.shortcut = shortcut

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Translate Area", action: #selector(translateArea), keyEquivalent: "").target = self
        let closePinned = menu.addItem(withTitle: "Remove All Pinned…", action: #selector(closePinned), keyEquivalent: "")
        closePinned.target = self
        closePinnedItem = closePinned
        menu.addItem(.separator())
        let update = menu.addItem(withTitle: "", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        updateItem = update
        menu.addItem(withTitle: "How to Use", action: #selector(openGuide), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit DragLingo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(named: "MenuBarIcon") ?? NSImage(systemSymbolName: "translate", accessibilityDescription: nil)
        icon?.isTemplate = true
        icon?.accessibilityDescription = "DragLingo"
        item.button?.image = icon
        item.menu = menu
        statusItem = item

        updates.onFound = { [weak self] in self?.announce($0) }
        updates.show = { [weak self] in self?.showUpdate() }
        updates.start()

        results.onTranslated = { [weak self] in self?.welcome.translated() }
        results.restore(settings: settings, prepare: prepare)
        results.panels.forEach { $0.keepReachable() }
        // Always asked, because it also remembers the current version.
        let wasUpdated = updates.wasJustUpdated()
        if welcome.shouldOpen(canRecordScreen: CGPreflightScreenCaptureAccess()) {
            showWelcome()
        } else if wasUpdated, let version = updates.current {
            let window = UpdateWindow(updatedTo: version)
            updateWindow = window
            window.orderFrontRegardless()
        }

        if let problem = shortcut.problem {
            alert("Shortcut unavailable", "\(problem). Choose another one in Settings, or use the menu bar icon.")
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        results.quit()
        welcome.isQuitting = true
        return .terminateNow
    }

    @objc private func openGuide() {
        if welcomeWindow?.isVisible != true { welcome.begin() }
        showWelcome()
    }

    private func showWelcome() {
        let open = welcomeWindow.flatMap { $0.isVisible ? $0 : nil }
        let window = open ?? WelcomeWindow(welcome: welcome, settings: settings)
        welcomeWindow = window
        // Marks it as started, so it goes on after macOS reopens the app.
        welcome.step = welcome.step
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Shows the current shortcut next to Translate Area.
    func menuNeedsUpdate(_ menu: NSMenu) {
        closePinnedItem?.isHidden = !results.hasPinned
        updateItem?.title = updates.menuTitle
        let key = settings.shortcut.key
        menu.items.first?.keyEquivalent = key.count == 1 ? key.lowercased() : ""
        menu.items.first?.keyEquivalentModifierMask = settings.shortcut.menuModifiers
    }

    @objc private func closePinned() {
        let alert = NSAlert()
        alert.messageText = "Remove all \(results.pinned.count) pinned translations?"
        alert.informativeText = "They can’t be brought back."
        alert.addButton(withTitle: "Remove All").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { results.closePinned() }
    }

    @objc private func checkForUpdates() {
        if updates.isOn, updates.available != nil { return showUpdate() }
        Task {
            do {
                try await updates.checkNow()
                if updates.available != nil { return showUpdate() }
                alert("You have the latest version", "DragLingo \(updates.current?.description ?? "")")
            } catch {
                alert("Couldn’t check for updates", error.localizedDescription)
            }
        }
    }

    private func showUpdate() {
        guard let version = updates.available else { return }
        // Keep showing an update that is already under way.
        if updates.isInstalling, let updateWindow {
            NSApp.activate()
            return updateWindow.makeKeyAndOrderFront(nil)
        }
        updates.forgetFailure()
        presentUpdate(version)
        NSApp.activate()
        updateWindow?.makeKey()
    }

    private func presentUpdate(_ version: Version) {
        let window = UpdateWindow(updates: updates, version: version)
        updateWindow?.close()
        updateWindow = window
        updates.messageWasShown(version)
        // Visible, but without taking the keyboard from what the user is doing.
        window.orderFrontRegardless()
    }

    /// Nothing the user would lose when the app reopens. Pins come back by themselves.
    private var isIdle: Bool {
        !isCapturing && results.panels.allSatisfy(\.isPinned) && welcomeWindow?.isVisible != true && settingsWindow?.isVisible != true && updateWindow?.isVisible != true
    }

    private func announce(_ version: Version) {
        guard !isAnnouncing else { return }
        isAnnouncing = true
        Task {
            defer { isAnnouncing = false }
            while updates.installsAutomatically, updates.canInstall, updates.isOn {
                if isIdle {
                    await updates.installNow()
                    break
                }
                try? await Task.sleep(for: .seconds(5))
            }
            // Never in the middle of selecting an area.
            while isCapturing { try? await Task.sleep(for: .seconds(1)) }
            if updates.isOn, updates.needsMessage(version) { presentUpdate(version) }
        }
    }

    @objc private func openSettings() {
        guard let shortcut else { return }
        let window = settingsWindow ?? SettingsWindow(settings: settings, shortcut: shortcut, updates: updates)
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func translateArea() {
        guard !isCapturing else { return }
        // Without permission macOS captures only the wallpaper, so stop early.
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            alert("Allow DragLingo to read your screen",
                  "Turn on DragLingo under Screen Recording, then quit and reopen it. Pictures of your screen never leave this Mac.",
                  settings: .screenRecording)
            return
        }
        results.closeUnpinned()
        isCapturing = true
        Task {
            defer { isCapturing = false }
            do {
                let capture: Capture
                switch try await AreaSelector().select(pins: results) {
                case .area(let area): capture = area
                case .pin(let panel):
                    panel.keepReachable()
                    return panel.restore()
                case nil: return
                }
                let model = ResultModel(capture: capture, settings: settings)
                prepare(model)
                results.show(model)
            } catch {
                alert("Couldn’t capture the screen", error.localizedDescription)
            }
        }
    }

    private func prepare(_ model: ResultModel) {
        model.setUpService = { [weak self] service in
            self?.results.closeUnpinned()
            self?.openSettings()
            self?.settingsWindow?.setUp(service)
        }
    }

    private func alert(_ title: String, _ text: String, settings: SystemSettings? = nil) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if settings != nil {
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Not Now")
        }
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { settings?.open() }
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
