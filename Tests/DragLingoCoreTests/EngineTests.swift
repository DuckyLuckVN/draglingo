import Foundation
import Testing
@testable import DragLingoCore

private struct Broken: LocalizedError { var errorDescription: String? { "It broke." } }

@Test func glossaryFixesLabelsBothWays() {
    #expect(Glossary.translation(of: "Log out", .englishToVietnamese) == "Đăng xuất")
    #expect(Glossary.translation(of: "SAVE", .englishToVietnamese) == "LƯU")
    #expect(Glossary.translation(of: "Save as…", .englishToVietnamese) == "Lưu thành…")
    #expect(Glossary.translation(of: "Đăng xuất", .vietnameseToEnglish) == "Log out")
    #expect(Glossary.translation(of: "Hết hàng", .vietnameseToEnglish) == "Out of stock")
    #expect(Glossary.translation(of: "Save the date", .englishToVietnamese) == nil)
    #expect(Glossary.translation(of: "", .englishToVietnamese) == nil)
}

@Test func engineOnlyGetsWhatTheGlossaryLacks() async throws {
    let result = try await Translator.translate(["Save", "Hello", "Cancel"], .englishToVietnamese, chosen: { texts in
        #expect(texts == ["Hello"])
        return ["Xin chào"]
    }, fallback: { _ in Issue.record("not needed"); return [] })
    #expect(result == TranslationResult(texts: ["Lưu", "Xin chào", "Hủy"], notice: nil))
}

@Test func fallbackFillsGapsAndFailures() async throws {
    let gaps = try await Translator.translate(["One", "Two"], .englishToVietnamese, chosen: { _ in ["Một", nil] }, fallback: { texts in
        #expect(texts == ["Two"])
        return ["Hai"]
    })
    #expect(gaps.texts == ["Một", "Hai"])
    #expect(gaps.notice != nil)

    let failed = try await Translator.translate(["One"], .englishToVietnamese, chosen: { _ in throw Broken() }, fallback: { _ in ["Một"] })
    #expect(failed == TranslationResult(texts: ["Một"], notice: "It broke. Apple Translate was used instead.", usedFallback: true))
}

private func gemini(_ status: Int, _ body: String) -> GeminiTranslator {
    GeminiTranslator(key: "secret") { request in
        (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

private func reply(_ json: String) throws -> String {
    let steps: [[String: Any]] = [["type": "thought"], ["type": "model_output", "content": [["type": "text", "text": json]]]]
    return String(decoding: try JSONSerialization.data(withJSONObject: ["steps": steps]), as: UTF8.self)
}

@Test func geminiReadsTranslations() async throws {
    let good = gemini(200, try reply(#"{"translations":["Một","Hai"]}"#))
    #expect(try await good.translate(["One", "Two"], .englishToVietnamese, context: []) == ["Một", "Hai"])
}

@Test func geminiRejectsWrongCountsAndJunk() async throws {
    for body in [try reply(#"{"translations":["Một"]}"#), try reply("sorry"), "not json"] {
        await #expect(throws: ServiceError(.failed(200), .gemini)) { try await gemini(200, body).translate(["One", "Two"], .englishToVietnamese, context: []) }
    }
}

@Test(arguments: [(401, "", ServiceError.Kind.badKey), (403, "", .badKey), (400, "API key not valid", .badKey), (400, "other", .failed(400)),
                  (429, "", .limitReached), (503, "", .busy)])
func geminiExplainsErrors(status: Int, body: String, expected: ServiceError.Kind) async {
    await #expect(throws: ServiceError(expected, .gemini)) { try await gemini(status, body).checkKey() }
    await #expect(throws: ServiceError(expected, .gemini)) { try await gemini(status, body).translate(["Hi"], .englishToVietnamese, context: []) }
}

@Test func geminiHandlesMissingKeyAndNoInternet() async {
    await #expect(throws: ServiceError(.noKey, .gemini)) { try await GeminiTranslator(key: nil).checkKey() }
    let offline = GeminiTranslator(key: "secret") { _ in throw URLError(.notConnectedToInternet) }
    await #expect(throws: ServiceError(.offline, .gemini)) { try await offline.checkKey() }
}

@Test func geminiKeepsTheKeyOutOfUrlAndBody() throws {
    let request = try GeminiTranslator.request(["Hi"], .englishToVietnamese, context: ["Hi"], key: "secret")
    #expect(request.url?.absoluteString.contains("secret") == false)
    #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("secret") == false)
    #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "secret")
    let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
    #expect(body["store"] as? Bool == false)
}

/// Regression: a slow translation used to reject a good key with "could not be reached".
@Test func slowTranslationsDoNotFailTheKeyCheck() async throws {
    let slow = GeminiTranslator(key: "secret") { request in
        guard request.httpMethod == "GET" else { throw URLError(.timedOut) }
        return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
    try await slow.checkKey()
    await #expect(throws: ServiceError(.slow, .gemini)) { try await slow.translate(["Hi"], .englishToVietnamese, context: []) }
}
