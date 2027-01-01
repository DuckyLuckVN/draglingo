import Foundation
import NaturalLanguage

public enum Direction: String, Equatable, Codable, Sendable {
    case englishToVietnamese
    case vietnameseToEnglish

    public var source: Locale.Language { .init(identifier: self == .englishToVietnamese ? "en" : "vi") }
    public var target: Locale.Language { .init(identifier: self == .englishToVietnamese ? "vi" : "en") }
    public var sourceName: String { self == .englishToVietnamese ? "English" : "Tiếng Việt" }
    public var targetName: String { swapped.sourceName }
    public var swapped: Direction { self == .englishToVietnamese ? .vietnameseToEnglish : .englishToVietnamese }

    /// Many accented words means Vietnamese. A few may just be a name inside English
    /// text, and none may be Vietnamese typed without accents, so ask the recognizer.
    public static func detect(_ text: String) -> Direction {
        let words = text.split { !$0.isLetter }
        guard !words.isEmpty else { return .englishToVietnamese }
        let accented = words.filter { $0.contains(where: isVietnameseAccented) }.count
        if Double(accented) / Double(words.count) >= 0.4 { return .vietnameseToEnglish }

        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .vietnamese]
        recognizer.processString(text)
        let confidence = recognizer.languageHypotheses(withMaximum: 2)[.vietnamese] ?? 0
        return confidence > 0.8 ? .vietnameseToEnglish : .englishToVietnamese
    }

    private static let accentedLetters = Set(
        "àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ"
    )

    private static func isVietnameseAccented(_ c: Character) -> Bool {
        accentedLetters.contains(Character(c.lowercased().precomposedStringWithCanonicalMapping))
    }
}
