import Foundation
import Testing
@testable import DragLingoCore

private func connection(_ service: AIService, key: String? = "secret") -> AIConnection {
    AIConnection(service, address: service.address ?? URL(string: "https://example.com/v1")!, model: "some-model", key: key)
}

private func chat(_ service: AIService, key: String? = "secret", _ answer: @escaping @Sendable ([String: Any]) -> (Int, String)) -> ChatTranslator {
    ChatTranslator(connection(service, key: key)) { request in
        let body = try request.httpBody.map { try JSONSerialization.jsonObject(with: $0) as? [String: Any] ?? [:] } ?? [:]
        let (status, text) = answer(body)
        return (Data(text.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private func reply(_ content: String) -> String {
    String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]]), as: UTF8.self)
}

private let shared = AIService.allCases.filter { $0 != .gemini && $0 != .script }

@Test(arguments: shared) func chatReadsTranslations(service: AIService) async throws {
    for content in [#"{"translations":["Một","Hai"]}"#, "```json\n{\"translations\": [\"Một\", \"Hai\"]}\n```",
                    #"<think>maybe {this}</think> {"translations":["Một","Hai"]}"#] {
        let translator = chat(service) { _ in (200, reply(content)) }
        #expect(try await translator.translate(["One", "Two"], .englishToVietnamese, context: []) == ["Một", "Hai"])
    }
}

@Test func chatRejectsWrongCountsAndJunk() async {
    for body in [reply(#"{"translations":["Một"]}"#), reply("Sorry, I can't."), reply("} {"), "not json"] {
        await #expect(throws: ServiceError(.failed(200), .openAI)) {
            try await chat(.openAI) { _ in (200, body) }.translate(["One", "Two"], .englishToVietnamese, context: [])
        }
    }
}

@Test(arguments: [(401, "", ServiceError.Kind.badKey), (402, "", .noCredit), (429, "slow down", .limitReached),
                  (429, #"{"error":{"code":"insufficient_quota"}}"#, .noCredit), (429, #"{"error":{"code":"credit_balance_exhausted"}}"#, .noCredit),
                  (404, "", .unknownModel), (400, "x is not a valid model ID", .unknownModel), (400, "other", .failed(400)),
                  (302, "", .failed(302)), (503, "", .busy)])
func chatExplainsErrors(status: Int, body: String, expected: ServiceError.Kind) async {
    await #expect(throws: ServiceError(expected, .openRouter)) {
        try await chat(.openRouter) { _ in (status, body) }.translate(["Hi"], .englishToVietnamese, context: [])
    }
}

@Test(arguments: shared) func chatWorksWithModelsThatRejectOptions(service: AIService) async throws {
    let translator = chat(service) { body in
        let extras = ["reasoning_effort", "reasoning", "thinking", "response_format"].filter { body[$0] != nil }
        // Privacy is not an option to drop.
        if service == .openRouter, (body["provider"] as? [String: Any])?["data_collection"] as? String != "deny" { return (500, "") }
        return extras.isEmpty ? (200, reply(#"{"translations":["Chào"]}"#)) : (400, "unsupported parameter")
    }
    #expect(try await translator.translate(["Hi"], .englishToVietnamese, context: []) == ["Chào"])
}

@Test func thinkingIsOffWhereItCanBe() {
    #expect(ChatTranslator.options(for: .openAI)["reasoning_effort"] as? String == "none")
    #expect(ChatTranslator.options(for: .ollama)["reasoning_effort"] as? String == "none")
    #expect((ChatTranslator.options(for: .deepSeek)["thinking"] as? [String: String])?["type"] == "disabled")
    #expect((ChatTranslator.options(for: .openRouter)["reasoning"] as? [String: String])?["effort"] == "none")
}

@Test func keyTravelsOnlyInTheHeader() throws {
    let request = try ChatTranslator(connection(.openAI)).chat(["Hi"], .englishToVietnamese, context: ["Hi"], options: [:])
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
    #expect(!String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("secret"))
    let local = try ChatTranslator(connection(.ollama, key: nil)).chat(["Hi"], .englishToVietnamese, context: [], options: [:])
    #expect(local.value(forHTTPHeaderField: "Authorization") == nil)
}

@Test func onlineServicesNeedAKeyAndLocalOnesDoNot() async throws {
    let good: @Sendable ([String: Any]) -> (Int, String) = { _ in (200, reply(#"{"translations":["Chào"]}"#)) }
    for service in [AIService.openAI, .deepSeek, .openRouter] {
        await #expect(throws: ServiceError(.noKey, service)) { try await chat(service, key: nil, good).translate(["Hi"], .englishToVietnamese, context: []) }
    }
    for service in [AIService.ollama, .lmStudio, .custom] {
        #expect(try await chat(service, key: nil, good).translate(["Hi"], .englishToVietnamese, context: []) == ["Chào"])
    }
}

@Test func listsInstalledModels() async throws {
    let some = chat(.ollama) { _ in (200, #"{"data":[{"id":"qwen3.5:4b"},{"id":"nomic-embed-text"},{"id":"gemma4"},{"id":"gpt-oss:120b-cloud"},{"id":"glm:cloud"}]}"#) }
    #expect(try await some.models() == ["gemma4", "qwen3.5:4b"])
    // Ollama answers null when nothing is installed.
    #expect(try await chat(.ollama) { _ in (200, #"{"data":null}"#) }.models() == [])
    let closed = ChatTranslator(connection(.ollama)) { _ in throw URLError(.cannotConnectToHost) }
    await #expect(throws: ServiceError(.offline, .ollama)) { try await closed.models() }
}

@Test func acceptsOnlySafeAddresses() {
    #expect(AIConnection.address(from: " https://example.com/v1/ ")?.absoluteString == "https://example.com/v1")
    #expect(AIConnection.address(from: "https://example.com/v1/chat/completions")?.absoluteString == "https://example.com/v1")
    #expect(AIConnection.address(from: "http://localhost:8080/v1")?.absoluteString == "http://localhost:8080/v1")
    for bad in ["", "example.com/v1", "http://example.com/v1", "http://localhost.evil.com/v1", "https://me:pass@example.com", "ftp://localhost", "https://"] {
        #expect(AIConnection.address(from: bad) == nil, "\(bad)")
    }
}
