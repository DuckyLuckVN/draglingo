import Foundation

/// Google Gemini. Sends the text, never the screenshot, using the user's own key.
public struct GeminiTranslator: Sendable {
    /// The low-latency model. Larger ones think first, which can take over 20 seconds.
    public static let model = "gemini-3.5-flash-lite"
    private static let api = URL(string: "https://generativelanguage.googleapis.com/v1beta")!

    private let key: String?
    private let send: Send

    public init(key: String?) {
        self.init(key: key, send: Network.send)
    }

    init(key: String?, send: @escaping Send) {
        self.key = key
        self.send = send
    }

    /// Throws when Google does not accept the key. Quick, because nothing is translated.
    public func checkKey() async throws {
        _ = try await answer { Self.authorized("models/\(Self.model)", key: $0, timeout: 10) }
    }

    func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        let data = try await answer { try Self.request(texts, direction, context: context, key: $0) }
        return try Self.translations(from: data, count: texts.count)
    }

    private func answer(to request: (String) throws -> URLRequest) async throws -> Data {
        guard let key, !key.isEmpty else { throw ServiceError(.noKey, .gemini) }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await send(try request(key))
        } catch let error as URLError {
            throw ServiceError(error.code == .timedOut ? .slow : .offline, .gemini)
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401, 403: throw ServiceError(.badKey, .gemini)
        // Google's docs say 401 for bad keys, but the server answers 400.
        case 400 where String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("api key"): throw ServiceError(.badKey, .gemini)
        case 429: throw ServiceError(.limitReached, .gemini)
        case 500...599: throw ServiceError(.busy, .gemini)
        case let status: throw ServiceError(.failed(status), .gemini)
        }
    }

    static func request(_ texts: [String], _ direction: Direction, context: [String], key: String) throws -> URLRequest {
        var request = authorized("interactions", key: key, timeout: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2026-05-20", forHTTPHeaderField: "Api-Revision")
        let input = try JSONSerialization.data(withJSONObject: ["screen": context, "translate": texts])
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model,
            "store": false,
            "system_instruction": Prompt.instructions(direction)
                + " You get JSON: \"screen\" is everything on the screen, for context only. Return one translation for each item of \"translate\", in the same order.",
            "input": String(decoding: input, as: UTF8.self),
            "generation_config": ["thinking_level": "minimal"],
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": [
                    "type": "object",
                    "properties": ["translations": ["type": "array", "items": ["type": "string"]]],
                    "required": ["translations"],
                ],
            ],
        ] as [String: Any])
        return request
    }

    private static func authorized(_ path: String, key: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: api.appending(path: path), timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        return request
    }

    static func translations(from data: Data, count: Int) throws -> [String?] {
        struct Reply: Decodable {
            struct Step: Decodable {
                struct Content: Decodable { let type: String; let text: String? }
                let type: String
                let content: [Content]?
            }
            let steps: [Step]
        }
        struct Output: Decodable { let translations: [String] }

        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw ServiceError(.failed(200), .gemini) }
        let text = reply.steps.filter { $0.type == "model_output" }.flatMap { $0.content ?? [] }
            .filter { $0.type == "text" }.compactMap(\.text).joined()
        // With a wrong count there is no telling which translation belongs where.
        guard let output = try? JSONDecoder().decode(Output.self, from: Data(text.utf8)), output.translations.count == count
        else { throw ServiceError(.failed(200), .gemini) }
        return output.translations.map { $0.isEmpty ? nil : $0 }
    }
}
