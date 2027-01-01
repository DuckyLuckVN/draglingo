import DragLingoCore
import Foundation
import Testing
@testable import DragLingo

extension KeyFile {
    /// Away from the user's real key. Without `asks` the enclave decrypts on its own.
    static func temporary(_ url: URL = .temporaryDirectory.appending(path: "DragLingoTests-\(UUID().uuidString)/key.json"),
                          asks: Bool = false) -> KeyFile {
        KeyFile(url: url, access: asks ? [.privateKeyUsage, .userPresence] : .privateKeyUsage, mayAsk: false)
    }
}

@MainActor
struct ServiceSetupTests {
    private let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
    private let settings: AppSettings
    private static let online: [AIService] = [.gemini, .openAI, .deepSeek, .openRouter]

    init() { settings = AppSettings(defaults: defaults, keys: { _ in .temporary() }) }

    private func save(_ service: AIService, key: String? = "my-long-key-1234", model: String? = nil) -> Bool {
        settings.save(AIConnection(service, address: service.address ?? URL(string: "https://example.com/v1")!,
                                   model: model ?? service.models.first ?? "some-model", key: key))
    }

    @Test(arguments: online) func acceptedKeyIsSavedAndUsed(service: AIService) async throws {
        var finished = false
        let setup = ServiceSetup(service, settings: settings, check: { #expect($0.key == "my-long-key-1234") }) { finished = true }
        #expect(!setup.canSubmit)
        setup.key = "  my-long-key-1234\n"
        await setup.submit()?.value
        #expect(finished)
        #expect(settings.translator == .service(service))
        #expect(await settings.engine() == .service(AIConnection(service, address: service.address!, model: service.models[0], key: "my-long-key-1234")))
        #expect(settings.key(for: service).hint == "••••1234")
        #expect(setup.key.isEmpty)
        // Each service has its own key.
        #expect(AIService.allCases.filter(settings.isSetUp) == [service])
    }

    @Test(arguments: [ServiceError.Kind.badKey, .offline, .busy, .limitReached, .noCredit, .unknownModel])
    func failedCheckChangesNothing(kind: ServiceError.Kind) async {
        let setup = ServiceSetup(.openAI, settings: settings, check: { _ in throw ServiceError(kind, .openAI) }) { Issue.record("should stay open") }
        setup.key = "key"
        await setup.submit()?.value
        #expect(setup.problem != nil)
        #expect(setup.canSubmit)
        #expect(settings.translator == .apple)
        #expect(!settings.isSetUp(.openAI))
    }

    @Test func cancelWhileCheckingChangesNothing() async {
        let setup = ServiceSetup(.gemini, settings: settings, check: { _ in try? await Task.sleep(for: .seconds(5)) }) {}
        setup.key = "key"
        let task = setup.submit()
        setup.cancel()
        await task?.value
        #expect(settings.translator == .apple)
        #expect(!settings.isSetUp(.gemini))
    }

    @Test func localServiceNeedsNoKeyOnlyAModel() async {
        let setup = ServiceSetup(.ollama, settings: settings, check: { #expect($0.key == nil) }, findModels: { _ in ["a", "b"] }) {}
        #expect(!setup.canSubmit)
        await setup.lookForModels()
        #expect(setup.model == "a")
        setup.model = "b"
        await setup.submit()?.value
        #expect(await settings.engine() == .service(AIConnection(.ollama, address: AIService.ollama.address!, model: "b", key: nil)))
    }

    @Test func closedOrEmptyLocalServiceSaysSo() async {
        let closed = ServiceSetup(.ollama, settings: settings, findModels: { throw ServiceError(.offline, $0) }) {}
        await closed.lookForModels()
        #expect(closed.problem == "Ollama is not running.")
        #expect(closed.installed == nil && !closed.canSubmit)
        let empty = ServiceSetup(.lmStudio, settings: settings, findModels: { _ in [] }) {}
        await empty.lookForModels()
        #expect(empty.installed == [] && !empty.canSubmit)
    }

    @Test func customServiceSurvivesARestart() async {
        let setup = ServiceSetup(.custom, settings: settings, check: { _ in }) {}
        setup.address = "http://example.com/v1"
        setup.model = "my-model"
        #expect(setup.submit() == nil)
        #expect(setup.problem?.contains("https://") == true)
        setup.address = "https://example.com/v1/"
        await setup.submit()?.value
        let reloaded = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        #expect(await reloaded.engine() == .service(AIConnection(.custom, address: URL(string: "https://example.com/v1")!, model: "my-model", key: nil)))
    }

    @Test func modelChoiceIsKeptPerService() {
        #expect(save(.openAI) && save(.deepSeek))
        settings.setModel("other", for: .openAI)
        let reloaded = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        #expect(reloaded.model(for: .openAI) == "other")
        #expect(reloaded.model(for: .deepSeek) == AIService.deepSeek.models[0])
    }

    @Test(arguments: AIService.allCases) func removingGoesBackToAppleTranslate(service: AIService) {
        #expect(save(service))
        settings.translator = .service(service)
        #expect(settings.isSetUp(service))
        #expect(settings.remove(service))
        #expect(settings.translator == .apple)
        #expect(!settings.isSetUp(service))
        #expect(settings.key(for: service).hint == nil)
    }

    @Test func removingKeepsAnotherChosenTranslator() {
        #expect(save(.gemini))
        settings.translator = .appleIntelligence
        #expect(settings.remove(.gemini))
        #expect(settings.translator == .appleIntelligence)
    }

    /// Versions before 0.13 knew only Gemini; its choice and key file must still be found.
    @Test func olderGeminiSettingsStillWork() {
        defaults.set("gemini", forKey: "translator")
        #expect(AppSettings(defaults: defaults, keys: { _ in .temporary() }).translator == .service(.gemini))
        #expect(AIService.gemini.rawValue.lowercased() + "-key.json" == "gemini-key.json")
    }

    @Test func scriptIsApprovedAsItIsAndSurvivesARestart() async throws {
        let file = URL.temporaryDirectory.appending(path: "hook-\(UUID().uuidString).sh")
        try Data("#!/bin/zsh\njq '{translations: .translate}'\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(!FileManager.default.isExecutableFile(atPath: file.path))
        // Runs the script for real.
        let setup = ServiceSetup(.script, settings: settings) {}
        #expect(!setup.canSubmit)
        setup.script = file
        await setup.submit()?.value
        #expect(setup.problem == nil)
        #expect(settings.translator == .service(.script))
        let reloaded = AppSettings(defaults: defaults, keys: { _ in .temporary() })
        let approved = try #require(AIConnection.script(file))
        #expect(await reloaded.engine() == .service(approved))

        try Data("#!/bin/zsh\necho changed\n".utf8).write(to: file)
        let result = try await Translator.translate(["The weather is nice today"], .englishToVietnamese, with: await reloaded.engine())
        #expect(result.needsSetup)
        #expect(result.notice?.contains("has changed") == true)
    }

    @Test func shortKeysAreNotRevealed() {
        #expect(save(.gemini, key: "abcd"))
        #expect(settings.key(for: .gemini).hint == "••••")
    }
}
