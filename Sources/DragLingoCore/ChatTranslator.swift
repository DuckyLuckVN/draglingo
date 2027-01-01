import Foundation

/// Any service that speaks OpenAI's chat format. Sends the text, never the screenshot.
struct ChatTranslator: Sendable {
    private let connection: AIConnection
    private let send: Send
    private var service: AIService { connection.service }

    init(_ connection: AIConnection, send: @escaping Send = Network.send) {
        self.connection = connection
        self.send = send
    }

    func models() async throws -> [String] {
        struct Reply: Decodable { let data: [Model]? }
        struct Model: Decodable { let id: String }
        let (data, status) = try await answer(to: request("models", timeout: 5))
        guard status == 200, let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw error(.failed(status)) }
        // Ollama also lists models that run on its servers, which would send the text away.
        return (reply.data ?? []).map(\.id).filter { !$0.localizedCaseInsensitiveContains("embed") && !$0.hasSuffix("cloud") }.sorted()
    }

    func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        if service.address != nil, !service.isLocal, connection.key?.isEmpty != false { throw error(.noKey) }
        let options = Self.options(for: service)
        var (data, status) = try await answer(to: chat(texts, direction, context: context, options: options))
        // Not every model knows every option, and translating works without them.
        if [400, 404, 422].contains(status), !options.isEmpty {
            (data, status) = try await answer(to: chat(texts, direction, context: context, options: [:]))
        }
        guard status == 200 else { throw error(Self.problem(status, String(decoding: data, as: UTF8.self))) }
        guard let translations = Self.translations(from: data, count: texts.count) else { throw error(.failed(200)) }
        return translations
    }

    func chat(_ texts: [String], _ direction: Direction, context: [String], options: [String: Any]) throws -> URLRequest {
        let input = try JSONSerialization.data(withJSONObject: ["screen": context, "translate": texts])
        var body: [String: Any] = [
            "model": connection.model,
            "stream": false,
            "messages": [
                ["role": "system", "content": Prompt.instructions(direction) + """
                 You get JSON: "screen" is everything on the screen, for context only. Translate each item of "translate", in the same order. \
                Reply with only JSON like this, with exactly \(texts.count) item\(texts.count == 1 ? "" : "s"): {"translations": ["…"]}
                """],
                ["role": "user", "content": String(decoding: input, as: UTF8.self)],
            ],
        ]
        // Never dropped: keeps the text away from companies that collect it.
        if service == .openRouter { body["provider"] = ["sort": "latency", "data_collection": "deny"] }
        body.merge(options) { $1 }
        // A model on this Mac may have to load first.
        var request = request("chat/completions", timeout: service.isLocal ? 120 : 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Turns off thinking, which takes far longer than translating, and asks for strict JSON.
    static func options(for service: AIService) -> [String: Any] {
        let schema: [String: Any] = ["type": "json_schema", "json_schema": ["name": "translations", "strict": true, "schema": [
            "type": "object",
            "properties": ["translations": ["type": "array", "items": ["type": "string"]]],
            "required": ["translations"],
            "additionalProperties": false,
        ] as [String: Any]] as [String: Any]]
        return switch service {
        case .openAI, .ollama: ["reasoning_effort": "none", "response_format": schema]
        case .openRouter: ["reasoning": ["effort": "none"], "response_format": schema]
        case .deepSeek: ["thinking": ["type": "disabled"], "response_format": ["type": "json_object"]]
        case .lmStudio: ["response_format": schema]
        case .gemini, .custom, .script: [:]
        }
    }

    static func problem(_ status: Int, _ body: String) -> ServiceError.Kind {
        func mentions(_ words: String...) -> Bool { words.contains { body.localizedCaseInsensitiveContains($0) } }
        return switch status {
        case 401: .badKey
        case 402: .noCredit
        // OpenAI uses one status for both.
        case 429: mentions("insufficient_quota", "credit_balance", "spend_limit") ? .noCredit : .limitReached
        case 404: .unknownModel
        case 400 where mentions("model_not_found", "model not exist", "not a valid model"): .unknownModel
        case 500...599: .busy
        default: .failed(status)
        }
    }

    /// nil when the reply is not one translation per text, since there is no telling which belongs where.
    static func translations(from data: Data, count: Int) -> [String?]? {
        struct Reply: Decodable { let choices: [Choice] }
        struct Choice: Decodable { let message: Message }
        struct Message: Decodable { let content: String? }

        guard let text = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first?.message.content,
              let translations = list(in: text), translations.count == count else { return nil }
        return translations.map { $0.isEmpty ? nil : $0 }
    }

    /// Finds {"translations": […]} in a reply.
    static func list(in text: String) -> [String]? {
        struct Output: Decodable { let translations: [String] }
        var text = text
        // Small models may think out loud or wrap the JSON in a code block.
        if let end = text.range(of: "</think>", options: .backwards) { text = String(text[end.upperBound...]) }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return (try? JSONDecoder().decode(Output.self, from: Data(text[start...end].utf8)))?.translations
    }

    private func request(_ path: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: connection.address.appending(path: path), timeoutInterval: timeout)
        if let key = connection.key, !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private func answer(to request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await send(request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let failure as URLError {
            throw error(failure.code == .timedOut ? .slow : .offline)
        }
    }

    private func error(_ kind: ServiceError.Kind) -> ServiceError { ServiceError(kind, service) }
}
