import Foundation
import Testing
@testable import DragLingoCore

struct ScriptTests {
    private let folder = URL.temporaryDirectory.appending(path: "DragLingoTests-\(UUID().uuidString)")

    private func script(_ body: String, timeout: TimeInterval = 20) throws -> ScriptTranslator {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "my hook.sh")
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return ScriptTranslator(script: url, fingerprint: ScriptTranslator.fingerprint(of: url), timeout: timeout)
    }

    private func message(_ translator: ScriptTranslator, _ texts: [String] = ["One", "Two"]) async -> String {
        do { return "no error: \(try await translator.translate(texts, .englishToVietnamese, context: []))" } catch { return error.localizedDescription }
    }

    /// Everything HOOK.md promises about the input.
    @Test func sendsTheDocumentedInput() async throws {
        let hook = try script("""
        #!/bin/zsh
        jq '{translations: [.version, .from, .to, .translate[0], .screen[1], (.ai_prompt | length > 20), (keys | length)] | map(tostring)}'
        """)
        let text = "Line \"one\"\n$(touch pwned) `id` \\n đ 🎉"
        let result = try await hook.translate([text, "", "", "", "", "", ""], .vietnameseToEnglish, context: ["a", "b"])
        #expect(result == ["1", "vi", "en", text, "b", "true", "6"])
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "pwned").path))
    }

    @Test func explainsWhatToFix() async throws {
        #expect(await message(try script("#!/bin/zsh\necho '{\"translations\":[\"Một\"]}'")) == "Your script returned 1 translation for 2 texts.")
        #expect(await message(try script("#!/bin/zsh\necho hello")).contains("but it printed: hello"))
        #expect(await message(try script("#!/bin/zsh\ntrue")).contains("printed nothing"))
        #expect(await message(try script("#!/bin/zsh\necho '{\"error\":\"Sign in first.\"}'")) == "Your script says: Sign in first.")
        #expect(await message(try script("#!/bin/zsh\necho first >&2\necho 'no network' >&2\nexit 3")) == "Your script stopped with error 3: no network")
        #expect(await message(try script("#!/bin/zsh\necho 'Not logged in'\nexit 1")) == "Your script stopped with error 1: Not logged in")
        #expect(await message(try script("#!/no/such/program\n")).contains("could not be started"))
    }

    @Test func changedOrMissingScriptDoesNotRun() async throws {
        let hook = try script("#!/bin/zsh\necho '{\"translations\":[\"Một\"]}'")
        #expect(try await hook.translate(["One"], .englishToVietnamese, context: []) == ["Một"])
        let handle = try FileHandle(forWritingTo: hook.script)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\ntouch ran\n".utf8))
        try handle.close()
        await #expect(throws: ServiceError(.changed, .script)) { try await hook.translate(["One"], .englishToVietnamese, context: []) }
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "ran").path))
        try FileManager.default.removeItem(at: hook.script)
        #expect(await message(hook) == "Your script could not be found.")
    }

    private func isAlive(_ file: String) throws -> Bool {
        let id = try #require(Int32(String(contentsOf: folder.appending(path: file), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        return kill(id, 0) == 0
    }

    @Test func slowScriptIsStoppedWithItsPrograms() async throws {
        let hook = try script("#!/bin/zsh\nsleep 30 &\necho $! > child\nwait", timeout: 5)
        await #expect(throws: ServiceError(.slow, .script)) { try await hook.translate(["One"], .englishToVietnamese, context: []) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(try !isAlive("child"))
    }

    @Test func cancellingStopsTheScript() async throws {
        let hook = try script("#!/bin/zsh\nsleep 30 &\necho $! > child\nwait")
        let task = Task { try await hook.translate(["One"], .englishToVietnamese, context: []) }
        let child = folder.appending(path: "child"), limit = ContinuousClock.now + .seconds(15)
        while (try? Data(contentsOf: child))?.isEmpty != false, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(50)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        try await Task.sleep(for: .milliseconds(300))
        #expect(try !isAlive("child"))
    }

    @Test func survivesIgnoredInputFloodsAndLeftovers() async throws {
        let big = [String(repeating: "x", count: 300_000)]
        let ignores = try script("#!/bin/zsh\nexec 0<&-\necho '{\"translations\":[\"Một\"]}'")
        #expect(try await ignores.translate(big, .englishToVietnamese, context: big) == ["Một"])
        #expect(await message(try script("#!/bin/zsh\nyes")).contains("stopped with error"))
        // A background program that keeps the output open must not hold up the answer.
        let leftover = try script("#!/bin/zsh\nsleep 8 &\necho '{\"translations\":[\"Một\"]}'")
        let start = ContinuousClock.now
        #expect(try await leftover.translate(["One"], .englishToVietnamese, context: []) == ["Một"])
        let time = ContinuousClock.now - start
        #expect(time < .seconds(5))
    }

    private static let hooks = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Hooks").standardized

    /// The example must keep to the guide. A fake `curl` stands in for the API.
    @Test func webExampleWorks() async throws {
        let example = try String(contentsOf: Self.hooks.appending(path: "web-api.sh"), encoding: .utf8)
        let fake = "curl() { jq '{texts: [.texts[] | \"\\(.)!\"]}' }\nset -eu"
        let hook = try script(example.replacingOccurrences(of: "set -eu", with: fake))
        #expect(try await hook.translate(["One", "Two \\n"], .englishToVietnamese, context: []) == ["One!", "Two \\n!"])
    }

    @Test func emptyExampleReturnsTheTexts() async throws {
        let hook = try script(String(contentsOf: Self.hooks.appending(path: "empty.sh"), encoding: .utf8))
        #expect(try await hook.translate(["One", "Two \\n"], .englishToVietnamese, context: []) == ["One", "Two \\n"])
    }

    @Test func claudeExampleWorks() async throws {
        let example = try String(contentsOf: Self.hooks.appending(path: "claude-code.sh"), encoding: .utf8)
        // Answers only when its tools are off and it runs in an empty folder.
        let fake = "claude() { [[ \" $* \" == *' --tools  '* && -z \"$(ls)\" ]] && jq '{translations: .translate}' }\nset -eu"
        let hook = try script(example.replacingOccurrences(of: "set -eu", with: fake))
        #expect(try await hook.translate(["One", "Two \\n"], .englishToVietnamese, context: []) == ["One", "Two \\n"])
    }
}
