import DragLingoCore
import SwiftUI

/// Settings for choosing the translator and managing the chosen service.
struct TranslatorSection: View {
    private enum Check: Equatable {
        case none, running, works(Duration), failed(String)
    }

    let settings: AppSettings
    let setUp: (AIService) -> Void
    @State private var check = Check.none
    @State private var installed: [String] = []
    @State private var isConfirmingRemoval = false
    @State private var isNamingModel = false
    @State private var modelName = ""

    var body: some View {
        Section {
            Picker(selection: Binding(get: { settings.translator }, set: choose)) {
                Section("On this Mac") {
                    Text("Apple Translate").tag(TranslatorChoice.apple)
                    Text("Apple Intelligence").tag(TranslatorChoice.appleIntelligence)
                    ForEach(AIService.allCases.filter(\.isLocal), id: \.self, content: item)
                }
                Section("Online, with your own key") {
                    ForEach(AIService.allCases.filter { !$0.isLocal && $0 != .custom && $0 != .script }, id: \.self, content: item)
                }
                Section("Your own") {
                    ForEach([AIService.custom, .script], id: \.self, content: item)
                }
            } label: {
                Text("Translator")
                Text(explanation)
            }
            if settings.translator == .appleIntelligence, let problem = AppleIntelligenceTranslator.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if case .service(let service) = settings.translator, settings.isSetUp(service) { details(service) }
        }
        .task(id: settings.translator) {
            check = .none
            installed = []
            if case .service(let service) = settings.translator, service.isLocal {
                installed = (try? await AIConnection.installedModels(service)) ?? []
            }
        }
    }

    private var explanation: String {
        switch settings.translator {
        case .apple: "Private and offline."
        case .appleIntelligence: "Private and offline. Often more natural, but may change details."
        case .service(let service): service.summary
        }
    }

    private func item(_ service: AIService) -> some View {
        Text(service.title + (service.isBeta ? " (Beta)" : "") + (settings.isSetUp(service) ? "" : "…")).tag(TranslatorChoice.service(service))
    }

    private func choose(_ choice: TranslatorChoice) {
        if case .service(let service) = choice, !settings.isSetUp(service) { setUp(service) } else { settings.translator = choice }
    }

    @ViewBuilder private func details(_ service: AIService) -> some View {
        let key = settings.key(for: service)
        if service == .custom, let address = settings.customAddress {
            LabeledContent("Address", value: address.absoluteString)
        }
        if let hint = key.hint {
            LabeledContent {
                Text(hint).monospaced()
            } label: {
                Text("Key")
                Text(key.isProtected ? "Saved on this Mac, encrypted" : "Saved in a private file on this Mac")
            }
            Toggle(isOn: Binding(get: { key.isProtected }, set: { protect(key, $0) })) {
                Text("Ask for Touch ID or password")
                Text("Once each time the app is opened, when the key is first used.")
            }
            .disabled(key.isUnlocking)
        }
        if service == .script, let script = settings.script {
            LabeledContent("Script") {
                Text(script.lastPathComponent)
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([script]) }
            }
        } else {
            model(service)
        }
        HStack {
            switch check {
            case .none: EmptyView()
            case .running: Text("Translating a test phrase…").foregroundStyle(.secondary)
            case .works(let time):
                Text("Works, answered in \(time.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))").foregroundStyle(.green)
            case .failed(let problem): Text(problem).foregroundStyle(.red)
            }
            Spacer()
            Button("Check") { runCheck(service) }.disabled(check == .running)
            Button("Change…") { setUp(service) }
            Button("Remove…", role: .destructive) { isConfirmingRemoval = true }
        }
        .confirmationDialog("Remove \(service.title) from DragLingo?", isPresented: $isConfirmingRemoval) {
            Button("Remove", role: .destructive) {
                if !settings.remove(service) { check = .failed("Could not delete the key.") }
            }
        } message: {
            Text(service == .script ? "The script itself is not deleted." : key.hint == nil ? "You can set it up again at any time." : "This deletes the key from this Mac. It keeps working until you delete it at the service too.")
        }
        .alert("Model name", isPresented: $isNamingModel) {
            TextField("Model name", text: $modelName)
            Button("Use") { use(modelName.trimmingCharacters(in: .whitespacesAndNewlines), service) }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func model(_ service: AIService) -> some View {
        let current = settings.model(for: service) ?? ""
        if service == .gemini {
            LabeledContent("Model", value: current)
        } else {
            let known = service.models + installed
            // An empty tag stands for typing another name.
            Picker("Model", selection: Binding(get: { current }, set: { $0.isEmpty ? nameModel(current) : use($0, service) })) {
                ForEach(known.contains(current) ? known : [current] + known, id: \.self) { Text($0).tag($0) }
                Divider()
                Text("Other…").tag("")
            }
        }
    }

    private func nameModel(_ current: String) {
        modelName = current
        isNamingModel = true
    }

    private func use(_ model: String, _ service: AIService) {
        guard !model.isEmpty else { return }
        settings.setModel(model, for: service)
        check = .none
    }

    private func protect(_ key: KeyFile, _ isProtected: Bool) {
        check = .none
        Task {
            do { try await key.setProtected(isProtected) } catch { check = .failed(error.localizedDescription) }
        }
    }

    private func runCheck(_ service: AIService) {
        check = .running
        Task {
            let result: Check
            do { result = .works(try await settings.connection(for: service).test()) } catch { result = .failed(error.localizedDescription) }
            if settings.translator == .service(service) { check = result }
        }
    }
}
