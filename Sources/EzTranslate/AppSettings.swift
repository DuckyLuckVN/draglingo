import EzTranslateCore
import Foundation

enum TranslateTo: String, CaseIterable {
    case automatic, vietnamese, english

    /// nil means detect from the text.
    var direction: Direction? {
        switch self {
        case .automatic: nil
        case .vietnamese: .englishToVietnamese
        case .english: .vietnameseToEnglish
        }
    }
}

enum TranslatorChoice: String, CaseIterable {
    case apple, appleIntelligence, gemini
}

enum OpenIn: String, CaseIterable {
    case lastUsed, lens, text
}

/// The user's choices, saved as they change.
@MainActor
@Observable
final class AppSettings {
    var shortcut: Shortcut {
        didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") }
    }
    var translator: TranslatorChoice { didSet { defaults.set(translator.rawValue, forKey: "translator") } }
    var translateTo: TranslateTo { didSet { defaults.set(translateTo.rawValue, forKey: "translateTo") } }
    var openIn: OpenIn { didSet { defaults.set(openIn.rawValue, forKey: "openIn") } }
    var toolbarPosition: ToolbarPosition { didSet { defaults.set(toolbarPosition.rawValue, forKey: "toolbarPosition") } }
    var copiesAutomatically: Bool { didSet { defaults.set(copiesAutomatically, forKey: "copiesAutomatically") } }
    var lastMode: ResultModel.Mode { didSet { defaults.set(lastMode.rawValue, forKey: "mode") } }

    var startMode: ResultModel.Mode {
        switch openIn {
        case .lastUsed: lastMode
        case .lens: .lens
        case .text: .text
        }
    }

    var engine: Engine {
        switch translator {
        case .apple: .apple
        case .appleIntelligence: .appleIntelligence
        case .gemini: .gemini(key: geminiKey.read())
        }
    }

    /// The end of the saved Gemini key, enough to recognize it. nil when there is none.
    private(set) var geminiKeyHint: String?

    func refreshGeminiKey() {
        geminiKeyHint = geminiKey.read().map { "••••" + ($0.count >= 12 ? $0.suffix(4) : "") }
    }

    func saveGeminiKey(_ key: String) -> Bool {
        defer { refreshGeminiKey() }
        return geminiKey.write(key)
    }

    func deleteGeminiKey() -> Bool {
        defer { refreshGeminiKey() }
        guard geminiKey.write(nil) else { return false }
        if translator == .gemini { translator = .apple }
        return true
    }

    @ObservationIgnored let geminiKey: any SecretStore
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, geminiKey: any SecretStore = KeychainItem(service: "local.eztranslate.gemini")) {
        self.geminiKey = geminiKey
        self.defaults = defaults
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        translator = defaults.string(forKey: "translator").flatMap(TranslatorChoice.init) ?? .apple
        translateTo = defaults.string(forKey: "translateTo").flatMap(TranslateTo.init) ?? .automatic
        openIn = defaults.string(forKey: "openIn").flatMap(OpenIn.init) ?? .lastUsed
        toolbarPosition = defaults.string(forKey: "toolbarPosition").flatMap(ToolbarPosition.init) ?? .topRight
        copiesAutomatically = defaults.bool(forKey: "copiesAutomatically")
        lastMode = defaults.string(forKey: "mode").flatMap(ResultModel.Mode.init) ?? .lens
    }
}
