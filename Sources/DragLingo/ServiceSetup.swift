import DragLingoCore
import SwiftUI

/// Connects a service. Nothing is saved or switched until it has really answered.
@MainActor
@Observable
final class ServiceSetup {
    let service: AIService
    var key = ""
    var address = ""
    var model = ""
    var script: URL? { didSet { problem = nil } }
    /// The models installed on this Mac; nil while looking or when the app is not running.
    private(set) var installed: [String]?
    private(set) var isChecking = false
    private(set) var problem: String?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let check: (AIConnection) async throws -> Void
    @ObservationIgnored private let findModels: (AIService) async throws -> [String]
    @ObservationIgnored private let onFinish: () -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ service: AIService, settings: AppSettings,
         check: @escaping (AIConnection) async throws -> Void = ServiceSetup.check,
         findModels: @escaping (AIService) async throws -> [String] = AIConnection.installedModels,
         onFinish: @escaping () -> Void) {
        self.service = service
        self.settings = settings
        self.check = check
        self.findModels = findModels
        self.onFinish = onFinish
        model = settings.model(for: service) ?? ""
        script = settings.script
        if service == .custom { address = settings.customAddress?.absoluteString ?? "" }
    }

    /// Gemini can check a key without translating, which its free tier sometimes makes slow.
    nonisolated static func check(_ connection: AIConnection) async throws {
        if connection.service == .gemini {
            try await GeminiTranslator(key: connection.key).checkKey()
        } else {
            _ = try await connection.test()
        }
    }

    var canSubmit: Bool {
        guard !isChecking else { return false }
        if service == .script { return script != nil }
        if service == .custom { return !trimmed(address).isEmpty && !trimmed(model).isEmpty }
        return service.isLocal ? !model.isEmpty : !trimmed(key).isEmpty
    }

    func lookForModels() async {
        guard service.isLocal else { return }
        problem = nil
        do {
            let found = try await findModels(service)
            installed = found
            if !found.contains(model) { model = found.first ?? "" }
        } catch {
            installed = nil
            problem = error.localizedDescription
        }
    }

    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard canSubmit else { return nil }
        if service == .script { return submitScript() }
        guard let url = service.address ?? AIConnection.address(from: address) else {
            problem = "Enter an address that starts with https://, or http://localhost for an app on this Mac."
            return nil
        }
        let key = trimmed(key)
        let connection = AIConnection(service, address: url, model: trimmed(model), key: key.isEmpty ? nil : key)
        return use(connection)
    }

    private func submitScript() -> Task<Void, Never>? {
        guard let script, let connection = AIConnection.script(script) else {
            problem = "Your script could not be read."
            return nil
        }
        // Scripts written by an AI or sent by a friend often lack the permission to run.
        let files = FileManager.default
        if !files.isExecutableFile(atPath: script.path), let mode = try? files.attributesOfItem(atPath: script.path)[.posixPermissions] as? Int {
            try? files.setAttributes([.posixPermissions: mode | 0o100], ofItemAtPath: script.path)
        }
        return use(connection)
    }

    private func use(_ connection: AIConnection) -> Task<Void, Never>? {
        isChecking = true
        problem = nil
        task = Task {
            var problem: String?
            do {
                try await check(connection)
            } catch {
                let isNewKey = (error as? ServiceError)?.kind == .badKey
                problem = error.localizedDescription + (isNewKey ? " A new key can take a minute to start working." : " Nothing was saved.")
            }
            guard !Task.isCancelled else { return }
            isChecking = false
            if problem == nil, !settings.save(connection) { problem = "Could not save this on your Mac." }
            self.problem = problem
            guard problem == nil else { return }
            settings.translator = .service(service)
            finish()
        }
        return task
    }

    func cancel() {
        task?.cancel()
        isChecking = false
        finish()
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func finish() {
        key = ""
        onFinish()
    }
}

struct ServiceSetupView: View {
    @Bindable var setup: ServiceSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Set up \(setup.service == .custom ? "a custom service" : setup.service == .script ? "your script" : setup.service.title)").font(.title2.weight(.semibold))
            if setup.service == .script {
                ScriptSteps(setup: setup)
            } else if setup.service == .custom {
                customFields
            } else if setup.service.isLocal {
                localSteps
            } else {
                keySteps
            }
            if let problem = setup.problem {
                Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Label {
                Text(setup.service.note).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: setup.service.isLocal ? "lock.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(setup.service.isLocal ? .green : .orange)
            }
            .font(.callout)
            HStack {
                Spacer()
                if setup.isChecking { ProgressView().controlSize(.small).padding(.trailing, 4) }
                Button("Cancel") { setup.cancel() }.keyboardShortcut(.cancelAction)
                Button("Check & Use") { setup.submit() }.keyboardShortcut(.defaultAction).disabled(!setup.canSubmit)
            }
        }
        .padding(22)
        .frame(width: 430)
        .fixedSize()
        .task { await setup.lookForModels() }
    }

    @ViewBuilder private var keySteps: some View {
        SetupStep(1, "Get your key", setup.service == .gemini ? "It’s free. Sign in, create a key, then copy it. You don’t need to set up billing."
                                                        : "Sign in, create a key, then copy it.") {
            if let page = setup.service.page { Link(setup.service == .gemini ? "Open Google AI Studio" : "Open \(setup.service.title)", destination: page) }
        }
        SetupStep(2, "Paste it here", "It is saved only on this Mac.") { keyField("Key") }
    }

    @ViewBuilder private var localSteps: some View {
        SetupStep(1, "Open \(setup.service.title)", setup.service == .ollama ? "You also need a model, for example: ollama pull qwen3.5:4b"
                                                                         : "Download a model in it, then start its local server.") {
            if let page = setup.service.page { Link("Get \(setup.service.title)", destination: page) }
        }
        SetupStep(2, "Choose a model", nil) {
            if let installed = setup.installed, !installed.isEmpty {
                Picker("Model", selection: $setup.model) {
                    ForEach(installed, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .disabled(setup.isChecking)
            } else {
                HStack {
                    Text(setup.installed == nil ? "Waiting for \(setup.service.title)…" : "No models yet.").foregroundStyle(.secondary)
                    Button("Look Again") { Task { await setup.lookForModels() } }
                }
            }
        }
    }

    private var customFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("For any service that works like OpenAI’s.").font(.callout).foregroundStyle(.secondary)
            TextField("Address", text: $setup.address, prompt: Text("Address, such as https://example.com/v1"))
            TextField("Model", text: $setup.model, prompt: Text("Model name"))
            keyField("Key, if it needs one")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .disabled(setup.isChecking)
    }

    private func keyField(_ title: String) -> some View {
        SecureField(title, text: $setup.key, prompt: Text(title))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .disabled(setup.isChecking)
            .onSubmit { setup.submit() }
    }
}

/// A numbered step of a setup window.
struct SetupStep<Content: View>: View {
    let number: Int
    let title: String
    let detail: String?
    @ViewBuilder let content: Content

    init(_ number: Int, _ title: String, _ detail: String?, @ViewBuilder content: () -> Content) {
        self.number = number
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number).").font(.headline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                if let detail {
                    Text(detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                content
            }
        }
    }
}

extension AIService {
    var title: String {
        switch self {
        case .gemini: "Google Gemini"
        case .custom: "Custom"
        case .script: "My script"
        default: name
        }
    }

    /// Nobody has tried these with a real account yet.
    var isBeta: Bool { self != .gemini }

    /// Where to get a key or the app.
    var page: URL? {
        switch self {
        case .ollama: URL(string: "https://ollama.com/download")
        case .lmStudio: URL(string: "https://lmstudio.ai/download")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .openAI: URL(string: "https://platform.openai.com/settings/organization/api-keys")
        case .deepSeek: URL(string: "https://platform.deepseek.com/api_keys")
        case .openRouter: URL(string: "https://openrouter.ai/settings/keys")
        case .custom, .script: nil
        }
    }

    /// What happens to the text, and who pays.
    var note: String {
        switch self {
        case .ollama, .lmStudio: "Text stays on your Mac. The first translation can take a minute while the model loads."
        case .gemini: "Captured text is sent to Google, never the picture. With a free key, Google may use it and people may read it, so avoid private or work text."
        case .openAI: "Captured text is sent to OpenAI, never the picture. OpenAI charges your account for each translation."
        case .deepSeek: "Captured text is sent to DeepSeek, never the picture, and may be used to train its models, so avoid private or work text. DeepSeek charges your account for each translation."
        case .openRouter: "Captured text is sent to OpenRouter and the company running the model, never the picture. OpenRouter charges your account for each translation."
        case .script: "A script can do anything you can do on this Mac. Only use one you trust. It decides where the text goes."
        case .custom: "Captured text is sent to this address, never the picture. The service may charge you."
        }
    }

    /// One line for Settings.
    var summary: String {
        switch self {
        case .ollama, .lmStudio: "Private, on your Mac."
        case .gemini: "Sends captured text to Google. Avoid private or work text."
        case .deepSeek: "Sends captured text to DeepSeek. Avoid private or work text."
        case .openAI, .openRouter: "Sends captured text to \(name). Charges your account."
        case .script: "Runs your own script, which decides where the text goes."
        case .custom: "Sends captured text to the address you chose."
        }
    }
}
