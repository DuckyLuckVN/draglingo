import EzTranslateCore
import SwiftUI

/// Asks for a Gemini key. Nothing is saved or switched until Google accepts it.
@MainActor
@Observable
final class GeminiSetup {
    var key = ""
    private(set) var isChecking = false
    private(set) var problem: String?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let check: (String) async throws -> Void
    @ObservationIgnored private let onFinish: () -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    init(settings: AppSettings, check: @escaping (String) async throws -> Void = { try await GeminiTranslator(key: $0).checkKey() },
         onFinish: @escaping () -> Void) {
        self.settings = settings
        self.check = check
        self.onFinish = onFinish
    }

    var canSubmit: Bool { !isChecking && !trimmedKey.isEmpty }
    private var trimmedKey: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard canSubmit else { return nil }
        let newKey = trimmedKey
        isChecking = true
        problem = nil
        task = Task {
            var problem: String?
            do {
                try await check(newKey)
            } catch GeminiError.badKey {
                problem = "Google did not accept this key. A new key can take a minute to start working."
            } catch {
                problem = "\(error.localizedDescription) The key was not saved. Please try again."
            }
            guard !Task.isCancelled else { return }
            isChecking = false
            if problem == nil, !settings.saveGeminiKey(newKey) { problem = "Could not save the key on this Mac." }
            self.problem = problem
            guard problem == nil else { return }
            settings.translator = .gemini
            finish()
        }
        return task
    }

    func cancel() {
        task?.cancel()
        isChecking = false
        finish()
    }

    private func finish() {
        key = ""
        onFinish()
    }
}

struct GeminiSetupView: View {
    @Bindable var setup: GeminiSetup

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Set up Google Gemini").font(.title2.weight(.semibold))
            step(1, "Get your free key", "Sign in, click “Create API key”, then copy it. You don’t need to set up billing.") {
                Link("Open Google AI Studio", destination: URL(string: "https://aistudio.google.com/apikey")!)
            }
            step(2, "Paste it here", "It is saved only on this Mac. You can protect it with Touch ID or your password in Settings.") {
                SecureField("Gemini key", text: $setup.key, prompt: Text("Gemini key"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .disabled(setup.isChecking)
                    .onSubmit { setup.submit() }
                if let problem = setup.problem {
                    Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            Label {
                Text("Captured text is sent to Google, never the picture. With a free key, Google may use it and people may read it, so avoid private or work text.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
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
    }

    private func step(_ number: Int, _ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number).").font(.headline).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                content()
            }
        }
    }
}
