import Foundation

public enum GeminiError: LocalizedError, Equatable {
    case noKey, locked, badKey, limitReached, busy, slow, offline, failed(Int)

    public var errorDescription: String? {
        switch self {
        case .noKey: "Gemini needs a key."
        case .locked: "Your Gemini key is locked."
        case .badKey: "Google did not accept the Gemini key."
        case .limitReached: "The free Gemini limit is reached for now."
        case .busy: "Gemini is busy right now."
        case .slow: "Gemini took too long to answer."
        case .offline: "Gemini could not be reached."
        case .failed(let status): "Gemini did not answer correctly (\(status))."
        }
    }
}

/// Google Gemini. Sends the text, never the screenshot, using the user's own key.
public struct GeminiTranslator: Sendable {
    /// The low-latency model. Larger ones think first, which can take over 20 seconds.
    public static let model = "gemini-3.5-flash-lite"
    private static let api = URL(string: "https://generativelanguage.googleapis.com/v1beta")!
    typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let key: String?
    private let send: Send

    public init(key: String?) {
        // Ephemeral: nothing about the request is written to disk.
        let session = URLSession(configuration: .ephemeral)
        self.init(key: key) { try await session.data(for: $0) }
    }

    init(key: String?, send: @escaping Send) {
        self.key = key
        self.send = send
    }

    /// Throws when Google does not accept the key. Quick, because nothing is translated.
    public func checkKey() async throws {
        _ = try await answer { Self.authorized("models/\(Self.model)", key: $0, timeout: 10) }
    }

    /// Translates a short text and returns how long it took.
    public func test() async throws -> Duration {
        try await ContinuousClock().measure {
            _ = try await translate(["Good morning"], .englishToVietnamese, context: [])
        }
    }

    func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        let data = try await answer { try Self.request(texts, direction, context: context, key: $0) }
        return try Self.translations(from: data, count: texts.count)
    }

    private func answer(to request: (String) throws -> URLRequest) async throws -> Data {
        guard let key, !key.isEmpty else { throw GeminiError.noKey }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await send(try request(key))
        } catch let error as URLError {
            throw error.code == .timedOut ? GeminiError.slow : .offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 401, 403: throw GeminiError.badKey
        // Google's docs say 401 for bad keys, but the server answers 400.
        case 400 where String(decoding: data, as: UTF8.self).localizedCaseInsensitiveContains("api key"): throw GeminiError.badKey
        case 429: throw GeminiError.limitReached
        case 500...599: throw GeminiError.busy
        case let status: throw GeminiError.failed(status)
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

        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw GeminiError.failed(200) }
        let text = reply.steps.filter { $0.type == "model_output" }.flatMap { $0.content ?? [] }
            .filter { $0.type == "text" }.compactMap(\.text).joined()
        // With a wrong count there is no telling which translation belongs where.
        guard let output = try? JSONDecoder().decode(Output.self, from: Data(text.utf8)), output.translations.count == count
        else { throw GeminiError.failed(200) }
        return output.translations.map { $0.isEmpty ? nil : $0 }
    }
}
