import EzTranslateCore
import Foundation
import Testing
@testable import EzTranslate

/// Stands in for the keychain.
final class MemoryStore: SecretStore {
    private var secret: String?
    init(_ secret: String? = nil) { self.secret = secret }
    func read() -> String? { secret }
    func write(_ secret: String?) -> Bool { self.secret = secret; return true }
}

@MainActor
struct GeminiSetupTests {
    private let settings = AppSettings(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!, geminiKey: MemoryStore())

    @Test func acceptedKeyIsSavedAndUsed() async {
        var finished = false
        let setup = GeminiSetup(settings: settings, check: { #expect($0 == "my-long-key-1234") }) { finished = true }
        setup.key = "  my-long-key-1234\n"
        await setup.submit()?.value
        #expect(finished)
        #expect(settings.engine == .gemini(key: "my-long-key-1234"))
        #expect(settings.geminiKeyHint == "••••1234")
        #expect(setup.key.isEmpty)
    }

    @Test(arguments: [GeminiError.badKey, .offline, .busy, .limitReached])
    func failedCheckChangesNothing(error: GeminiError) async {
        let setup = GeminiSetup(settings: settings, check: { _ in throw error }) { Issue.record("should stay open") }
        setup.key = "key"
        await setup.submit()?.value
        #expect(setup.problem != nil)
        #expect(setup.canSubmit)
        #expect(settings.translator == .apple)
        #expect(settings.geminiKey.read() == nil)
    }

    @Test func cancelWhileCheckingChangesNothing() async {
        let setup = GeminiSetup(settings: settings, check: { _ in try? await Task.sleep(for: .seconds(5)) }) {}
        setup.key = "key"
        let task = setup.submit()
        setup.cancel()
        await task?.value
        #expect(settings.translator == .apple)
        #expect(settings.geminiKey.read() == nil)
    }

    @Test func emptyKeyCannotBeSubmitted() {
        let setup = GeminiSetup(settings: settings, check: { _ in }) {}
        setup.key = " \n"
        #expect(setup.submit() == nil)
    }

    @Test func deletingGoesBackToAppleTranslate() {
        #expect(settings.saveGeminiKey("my-long-key-1234"))
        settings.translator = .gemini
        #expect(settings.deleteGeminiKey())
        #expect(settings.translator == .apple)
        #expect(settings.geminiKeyHint == nil)
        #expect(settings.geminiKey.read() == nil)
    }

    @Test func deletingKeepsAnotherChosenTranslator() {
        #expect(settings.saveGeminiKey("my-long-key-1234"))
        settings.translator = .appleIntelligence
        #expect(settings.deleteGeminiKey())
        #expect(settings.translator == .appleIntelligence)
    }

    @Test func shortKeysAreNotRevealed() {
        #expect(settings.saveGeminiKey("abcd"))
        #expect(settings.geminiKeyHint == "••••")
    }
}
