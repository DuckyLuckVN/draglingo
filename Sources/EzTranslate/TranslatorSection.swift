import EzTranslateCore
import SwiftUI

/// Settings for choosing the translator and managing the saved Gemini key.
struct TranslatorSection: View {
    private enum Check: Equatable {
        case none, running, works(Duration), failed(String)
    }

    let settings: AppSettings
    let setUpGemini: () -> Void
    @State private var check = Check.none
    @State private var isConfirmingDelete = false

    var body: some View {
        Section {
            Picker(selection: Binding(get: { settings.translator }, set: choose)) {
                Text("Apple Translate").tag(TranslatorChoice.apple)
                Text("Apple Intelligence").tag(TranslatorChoice.appleIntelligence)
                Text(settings.geminiKeyHint == nil ? "Google Gemini…" : "Google Gemini").tag(TranslatorChoice.gemini)
            } label: {
                Text("Translator")
                Text(explanation)
            }
            if settings.translator == .appleIntelligence, let problem = AppleIntelligenceTranslator.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if let hint = settings.geminiKeyHint { savedGemini(hint) }
        }
        .onAppear { settings.refreshGeminiKey() }
        .onChange(of: settings.geminiKeyHint) { check = .none }
    }

    private var explanation: String {
        switch settings.translator {
        case .apple: "Private and offline."
        case .appleIntelligence: "Private and offline. Often more natural, but may change details."
        case .gemini: "Sends captured text to Google. Avoid private or work text."
        }
    }

    private func choose(_ choice: TranslatorChoice) {
        if choice == .gemini, settings.geminiKeyHint == nil { setUpGemini() } else { settings.translator = choice }
    }

    @ViewBuilder private func savedGemini(_ hint: String) -> some View {
        LabeledContent {
            Text(hint).monospaced()
        } label: {
            Text("Gemini key")
            switch check {
            case .none: Text("Saved in this Mac’s Keychain")
            case .running: Text("Translating a test phrase…")
            case .works(let time):
                Text("Works, answered in \(time.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))))").foregroundStyle(.green)
            case .failed(let problem): Text(problem).foregroundStyle(.red)
            }
        }
        LabeledContent("Gemini model", value: GeminiTranslator.model)
        HStack {
            Spacer()
            Button("Check", action: runCheck).disabled(check == .running)
            Button("Replace…", action: setUpGemini)
            Button("Delete…", role: .destructive) { isConfirmingDelete = true }
        }
        .confirmationDialog("Delete the Gemini key from this Mac?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) {
                if !settings.deleteGeminiKey() { check = .failed("Could not delete the key from your Keychain.") }
            }
        } message: {
            Text("The key itself keeps working at Google until you delete it there too.")
        }
    }

    private func runCheck() {
        check = .running
        Task {
            do {
                check = .works(try await GeminiTranslator(key: settings.geminiKey.read()).test())
            } catch {
                check = .failed(error.localizedDescription)
            }
        }
    }
}
