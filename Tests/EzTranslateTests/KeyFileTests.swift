import EzTranslateCore
import Foundation
import Security
import Testing
@testable import EzTranslate

@MainActor
struct KeyFileTests {
    private let folder = URL.temporaryDirectory.appending(path: "EzTranslateTests-\(UUID().uuidString)")
    private var url: URL { folder.appending(path: "key.json") }
    private let key = "fake-key-for-tests-1234"

    private func permissions(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    @Test func savesPrivatelyAndSurvivesARestart() async throws {
        try KeyFile.temporary(url).save(key)
        #expect(try permissions(url) == 0o600)
        #expect(try permissions(folder) == 0o700)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["key.json"])

        let reopened = KeyFile.temporary(url)
        #expect(reopened.hint == "••••1234")
        #expect(!reopened.isProtected)
        #expect(try await reopened.key() == key)
        try reopened.delete()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try await KeyFile.temporary(url).key() == nil)
    }

    @Test func protectedKeyIsEncryptedAndCanBeUnprotected() async throws {
        let file = KeyFile.temporary(url)
        try file.save(key)
        try await file.setProtected(true)
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("fake-key"))
        #expect(try permissions(url) == 0o600)

        let reopened = KeyFile.temporary(url)
        #expect(reopened.isProtected)
        #expect(reopened.hint == "••••1234")
        #expect(try await reopened.key() == key)
        // Replacing keeps the protection.
        try reopened.save("another-fake-key-5678")
        #expect(reopened.isProtected)
        try await reopened.setProtected(false)
        #expect(try await KeyFile.temporary(url).key() == "another-fake-key-5678")
    }

    @Test func lockedKeyFallsBackToAppleAndStaysLocked() async throws {
        let file = KeyFile.temporary(url, asks: true)
        try file.save(key)
        try await file.setProtected(true)
        // Just protected, so still unlocked until the app quits.
        #expect(try await file.key() == key)

        let reopened = KeyFile.temporary(url, asks: true)
        await #expect(throws: GeminiError.locked) { try await reopened.key() }
        await #expect(throws: GeminiError.locked) { try await reopened.setProtected(false) }
        #expect(reopened.isProtected && !reopened.isUnlocking)

        let settings = AppSettings(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!, geminiKey: reopened)
        settings.translator = .gemini
        let engine = await settings.engine()
        #expect(engine == .geminiLocked)
        let result = try await Translator.translate(["The weather is nice today"], .englishToVietnamese, with: engine)
        #expect(result.texts.first?.isEmpty == false)
        #expect(result.notice?.contains("locked") == true)
        #expect(!result.needsGeminiKey)
        // Forgetting the password must not trap the key here.
        #expect(settings.deleteGeminiKey())
    }

    @Test func movesTheKeyOutOfTheKeychain() async throws {
        let old = KeychainItem(service: "local.eztranslate.test.\(UUID().uuidString)")
        defer { old.delete() }
        #expect(!old.exists)
        let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: old.service, kSecAttrAccount: "api-key",
                                     kSecValueData: Data(key.utf8)]
        try #require(SecItemAdd(item as CFDictionary, nil) == errSecSuccess)
        #expect(old.exists)

        let settings = AppSettings(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!, geminiKey: .temporary(url), oldGeminiKey: old)
        await settings.moveGeminiKeyFromKeychain()
        #expect(try await KeyFile.temporary(url).key() == key)
        #expect(!old.exists)
    }
}
