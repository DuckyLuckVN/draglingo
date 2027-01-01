import Foundation

/// A translator that needs setting up: an app on this Mac, an online service with the user's own key, or their own script.
public enum AIService: String, CaseIterable, Sendable {
    case ollama, lmStudio, gemini, openAI, deepSeek, openRouter, custom, script

    public var name: String {
        switch self {
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .gemini: "Gemini"
        case .openAI: "OpenAI"
        case .deepSeek: "DeepSeek"
        case .openRouter: "OpenRouter"
        case .custom: "The custom service"
        case .script: "Your script"
        }
    }

    /// Runs on this Mac and needs no key.
    public var isLocal: Bool { self == .ollama || self == .lmStudio }

    /// nil when the user has to enter it.
    public var address: URL? {
        switch self {
        case .ollama: URL(string: "http://localhost:11434/v1")
        case .lmStudio: URL(string: "http://localhost:1234/v1")
        case .gemini: URL(string: "https://generativelanguage.googleapis.com/v1beta")
        case .openAI: URL(string: "https://api.openai.com/v1")
        case .deepSeek: URL(string: "https://api.deepseek.com")
        case .openRouter: URL(string: "https://openrouter.ai/api/v1")
        case .custom, .script: nil
        }
    }

    /// Fast models that suit short texts, best choice first. Empty when it depends on what the user has.
    public var models: [String] {
        switch self {
        case .gemini: [GeminiTranslator.model]
        case .openAI: ["gpt-6-luna", "gpt-6.1-terra"]
        case .deepSeek: ["deepseek-flash", "deepseek-v4-pro"]
        case .openRouter: ["google/gemini-3.1-flash-lite", "openai/gpt-6-luna", "google/gemma-4-26b-a4b-it"]
        case .ollama, .lmStudio, .custom, .script: []
        }
    }
}

public struct ServiceError: LocalizedError, Equatable {
    public enum Kind: Equatable, Sendable {
        case noKey, locked, badKey, noCredit, limitReached, unknownModel, busy, slow, offline, failed(Int)
        /// The script is not the one the user approved.
        case changed
        case message(String)
    }

    public let kind: Kind
    public let service: AIService

    public init(_ kind: Kind, _ service: AIService) {
        self.kind = kind
        self.service = service
    }

    public var errorDescription: String? {
        let name = service.name
        return switch kind {
        case .noKey: "\(name) needs a key."
        case .locked: "Your \(name) key is locked."
        case .badKey: "\(name) did not accept the key."
        case .noCredit: "Your \(name) account has no credit left."
        case .limitReached: "The \(name) limit is reached for now."
        case .unknownModel: "\(name) does not have this model."
        case .busy: "\(name) is busy right now."
        case .slow: "\(name) took too long to answer."
        case .offline: service.isLocal ? "\(name) is not running." : "\(name) could not be reached."
        case .changed: "Your script has changed. Check it again to keep using it."
        case .message(let text): text
        case .failed(let status): "\(name) did not answer correctly (\(status))."
        }
    }
}

/// Everything needed to translate with a service.
public struct AIConnection: Equatable, Sendable {
    public let service: AIService
    /// For a script, the file.
    public let address: URL
    public let model: String
    public let key: String?
    /// Identifies the script's contents the user approved.
    public let fingerprint: String?

    public init(_ service: AIService, address: URL, model: String, key: String?, fingerprint: String? = nil) {
        self.service = service
        self.address = address
        self.model = model
        self.key = key
        self.fingerprint = fingerprint
    }

    /// Approves the script as it is now. nil when it can't be read.
    public static func script(_ file: URL) -> AIConnection? {
        ScriptTranslator.fingerprint(of: file).map { AIConnection(.script, address: file, model: "", key: nil, fingerprint: $0) }
    }

    func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        switch service {
        case .gemini: try await GeminiTranslator(key: key).translate(texts, direction, context: context)
        case .script: try await ScriptTranslator(script: address, fingerprint: fingerprint).translate(texts, direction, context: context)
        default: try await ChatTranslator(self).translate(texts, direction, context: context)
        }
    }

    /// Translates a short text and returns how long it took.
    public func test() async throws -> Duration {
        // More than one text shows whether a script keeps them apart.
        let texts = service == .script ? ["Good morning", "Your order has shipped"] : ["Good morning"]
        return try await ContinuousClock().measure { _ = try await translate(texts, .englishToVietnamese, context: texts) }
    }

    /// The models an app on this Mac has installed.
    public static func installedModels(_ service: AIService) async throws -> [String] {
        guard let address = service.address else { return [] }
        return try await ChatTranslator(AIConnection(service, address: address, model: "", key: nil)).models()
    }

    /// Cleans up an address the user typed. nil when it is not one, or would send text and key unencrypted.
    public static func address(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for ending in ["/", "/chat/completions", "/"] where text.hasSuffix(ending) { text.removeLast(ending.count) }
        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.query == nil, parts.fragment == nil else { return nil }
        let isOnThisMac = ["localhost", "127.0.0.1", "[::1]"].contains(host)
        guard parts.scheme == "https" || (parts.scheme == "http" && isOnThisMac) else { return nil }
        return parts.url
    }
}

typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)

/// Shared by all services. Ephemeral: nothing about a request is written to disk.
enum Network {
    /// A redirect could carry the key and text to somewhere the user did not choose.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
    static let send: Send = { try await session.data(for: $0) }
}
