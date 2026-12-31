import Foundation
import FoundationModels

/// Apple's on-device language model: private and offline.
public enum AppleIntelligenceTranslator {
    /// Why it can't be used on this Mac, or nil when it can.
    public static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is turned off in System Settings."
        case .unavailable(.modelNotReady): "Apple Intelligence is still downloading."
        case .unavailable: "Apple Intelligence is not available on this Mac."
        }
    }

    struct Unavailable: LocalizedError {
        let errorDescription: String?
    }

    /// nil marks texts the model refused or failed on.
    static func translate(_ texts: [String], _ direction: Direction, context: [String]) async throws -> [String?] {
        if let problem { throw Unavailable(errorDescription: problem) }
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let target = direction == .englishToVietnamese ? "Vietnamese" : "English"
        // Neighboring text tells the model what a short label means.
        let screen = String(context.joined(separator: "\n").prefix(600))

        var output: [String?] = []
        for text in texts {
            try Task.checkCancellation()
            let isShort = text.count < 40 && context.count > 1
            let prompt = (isShort ? "Other text on the same screen, for context only:\n\(screen)\n\n" : "")
                + "Reply with only the \(target) translation of this text:\n\(text)"
            let session = LanguageModelSession(model: model, instructions: Prompt.instructions(direction))
            let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: max(60, text.count * 2))
            let reply = try? await session.respond(to: prompt, options: options).content.trimmingCharacters(in: .whitespacesAndNewlines)
            // A much longer reply is an explanation, not a translation.
            output.append(reply.flatMap { $0.isEmpty || $0.count > text.count * 3 + 30 ? nil : $0 })
        }
        return output
    }
}
