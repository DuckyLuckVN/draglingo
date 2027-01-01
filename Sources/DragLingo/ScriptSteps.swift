import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The files that explain hooks and get people started, inside the app.
enum HookFile: String {
    case guide = "HOOK.md", claudeCode = "claude-code.sh", webAPI = "web-api.sh", empty = "empty.sh"

    static let guidePage = URL(string: "https://github.com/DuckyLuckVN/draglingo/blob/main/Resources/Hooks/HOOK.md")!

    var data: Data? { Bundle.main.url(forResource: "Hooks/\(rawValue)", withExtension: nil).flatMap { try? Data(contentsOf: $0) } }
}

struct ScriptSteps: View {
    let setup: ServiceSetup
    @State private var hasCopied = false

    var body: some View {
        SetupStep(1, "Get a script", "It can connect an API, a program on your Mac or anything else that translates.") {
            HStack {
                Menu("Use an Example") {
                    Button("Web API…") { save(.webAPI) }
                    Button("Claude Code…") { save(.claudeCode) }
                    Button("Empty Script…") { save(.empty) }
                }
                .fixedSize()
                Button(hasCopied ? "Copied" : "Copy Guide") {
                    guard let data = HookFile.guide.data else { return }
                    NSPasteboard.general.clearContents()
                    hasCopied = NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
                }
                .help("Paste it to a developer or an AI to have the script written for you")
                Link("Read Guide", destination: HookFile.guidePage)
            }
            .disabled(setup.isChecking)
        }
        SetupStep(2, "Choose it", nil) {
            HStack {
                Text(setup.script?.lastPathComponent ?? "No script yet").foregroundStyle(setup.script == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                Button("Choose…", action: choose)
                if let script = setup.script {
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([script]) }
                }
            }
            .disabled(setup.isChecking)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.message = "Choose a script you trust."
        if panel.runModal() == .OK { setup.script = panel.url }
    }

    private func save(_ example: HookFile) {
        guard let data = example.data else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = example.rawValue
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
            setup.script = url
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
