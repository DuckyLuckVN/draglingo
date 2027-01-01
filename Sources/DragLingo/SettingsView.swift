import DragLingoCore
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: AppSettings
    let shortcut: ShortcutController
    let updates: Updates
    let setUp: (AIService) -> Void

    @State private var launchesAtLogin = LoginItem.isOn
    @State private var loginProblem: String?
    @State private var canRecordScreen = CGPreflightScreenCaptureAccess()
    @State private var hasLanguages = true
    /// Leaves room for the title bar.
    var maxHeight = (NSScreen.main?.visibleFrame.height ?? 800) - 40

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { launchesAtLogin }, set: setLaunchAtLogin)) {
                    Text("Launch at login")
                    if let loginProblem { Text(loginProblem) }
                }
                if LoginItem.needsApproval {
                    LabeledContent("Blocked in Login Items") { Button("Open Settings") { SystemSettings.loginItems.open() } }
                }
                LabeledContent {
                    HStack {
                        if settings.shortcut != .standard, !shortcut.isRecording {
                            Button("Reset") { shortcut.use(.standard) }.buttonStyle(.link)
                        }
                        Button { shortcut.record() } label: {
                            Text(shortcut.isRecording ? "Press new keys…" : settings.shortcut.label).frame(minWidth: 90)
                        }
                        .accessibilityLabel(shortcut.isRecording ? "Press new keys, or Escape to cancel" : "Change shortcut, now \(settings.shortcut.label)")
                    }
                } label: {
                    Text("Shortcut")
                    if let problem = shortcut.problem { Text(problem).foregroundStyle(.red) }
                }
            }
            TranslatorSection(settings: settings, setUp: setUp)
            Section {
                Picker("Translate", selection: $settings.translateTo) {
                    Text("Detect automatically").tag(TranslateTo.automatic)
                    Text("Always to Vietnamese").tag(TranslateTo.vietnamese)
                    Text("Always to English").tag(TranslateTo.english)
                }
                Picker("Open results", selection: $settings.openIn) {
                    Text("In the last used view").tag(OpenIn.lastUsed)
                    Text("In place").tag(OpenIn.lens)
                    Text("As text").tag(OpenIn.text)
                }
                Picker("Toolbar position", selection: $settings.toolbarPosition) {
                    Text("Top left").tag(ToolbarPosition.topLeft)
                    Text("Top center").tag(ToolbarPosition.topCenter)
                    Text("Top right").tag(ToolbarPosition.topRight)
                    Divider()
                    Text("Bottom left").tag(ToolbarPosition.bottomLeft)
                    Text("Bottom center").tag(ToolbarPosition.bottomCenter)
                    Text("Bottom right").tag(ToolbarPosition.bottomRight)
                }
                Toggle(isOn: $settings.copiesAutomatically) {
                    Text("Copy translation automatically")
                    Text("Replaces what is on your clipboard")
                }
            }
            Section {
                status("Screen Recording", ok: canRecordScreen, good: "Allowed", bad: "Not allowed", fix: .screenRecording)
                status("English and Vietnamese", ok: hasLanguages, good: "Installed", bad: "Not installed", fix: .languages)
            }
            UpdateSection(updates: updates)
        }
        .formStyle(.grouped)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 460)
        // As tall as its content, but never taller than the screen.
        .frame(maxHeight: maxHeight)
        .fixedSize()
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refresh() }
        }
        .onDisappear { shortcut.stopRecording() }
    }

    private func status(_ title: String, ok: Bool, good: String, bad: String, fix: SystemSettings) -> some View {
        LabeledContent(title) {
            HStack {
                Label(ok ? good : bad, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(ok ? .green : .orange)
                if !ok { Button("Open Settings") { fix.open() } }
            }
        }
    }

    private func setLaunchAtLogin(_ isOn: Bool) {
        do {
            try LoginItem.set(isOn)
            loginProblem = nil
        } catch {
            loginProblem = error.localizedDescription
        }
        launchesAtLogin = LoginItem.isOn
    }

    private func refresh() async {
        launchesAtLogin = LoginItem.isOn
        canRecordScreen = CGPreflightScreenCaptureAccess()
        hasLanguages = await AppleTranslator.isReady()
    }
}

final class SettingsWindow: DialogWindow {
    private let settings: AppSettings

    init(settings: AppSettings, shortcut: ShortcutController, updates: Updates) {
        self.settings = settings
        super.init(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        title = "DragLingo Settings"
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(
            rootView: SettingsView(settings: settings, shortcut: shortcut, updates: updates) { [weak self] in self?.setUp($0) })
        center()
    }

    func setUp(_ service: AIService) {
        guard attachedSheet == nil else { return }
        let sheet = DialogWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        let setup = ServiceSetup(service, settings: settings) { [weak self, weak sheet] in
            if let sheet { self?.endSheet(sheet) }
        }
        sheet.contentViewController = NSHostingController(rootView: ServiceSetupView(setup: setup))
        beginSheet(sheet)
    }
}
