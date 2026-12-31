import Foundation
import Translation

public enum TranslatorError: LocalizedError {
    case languagesNotInstalled

    public var errorDescription: String? {
        "In System Settings → General → Language & Region → Translation Languages, "
            + "download English and Vietnamese, then try again."
    }
}

/// The translation engine. Swap this file's implementation to use another one.
public enum Translator {
    /// Whether both directions work without downloading anything.
    public static func isReady() async -> Bool {
        for direction in [Direction.englishToVietnamese, .vietnameseToEnglish] where await !isInstalled(direction) { return false }
        return true
    }

    private static func isInstalled(_ direction: Direction) async -> Bool {
        await LanguageAvailability().status(from: direction.source, to: direction.target) == .installed
    }

    /// Returns one translation per input text, in the same order.
    public static func translate(_ texts: [String], _ direction: Direction) async throws -> [String] {
        guard await isInstalled(direction) else { throw TranslatorError.languagesNotInstalled }
        let session = TranslationSession(installedSource: direction.source, target: direction.target)
        let results = try await session.translations(from: texts.map { .init(sourceText: $0) })
        return zip(texts, results).map { keepCapital(of: $0, in: $1.targetText) }
    }

    /// The engine often lowercases short labels such as "Dashboard".
    private static func keepCapital(of source: String, in translation: String) -> String {
        guard source.first?.isUppercase == true, let first = translation.first else { return translation }
        return first.uppercased() + translation.dropFirst()
    }
}
