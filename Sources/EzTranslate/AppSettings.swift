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

    /// May ask for Touch ID or the password when Gemini is chosen and its key is protected.
    func engine() async -> Engine {
        switch translator {
        case .apple: return .apple
        case .appleIntelligence: return .appleIntelligence
        case .gemini:
            do { return .gemini(key: try await geminiKey.key()) } catch { return .geminiLocked }
        }
    }

    func saveGeminiKey(_ key: String) -> Bool {
        do { try geminiKey.save(key) } catch { return false }
        oldGeminiKey?.delete()
        return true
    }

    func deleteGeminiKey() -> Bool {
        do { try geminiKey.delete() } catch { return false }
        if translator == .gemini { translator = .apple }
        return oldGeminiKey?.delete() ?? true
    }

    /// Asks at most once ever; the Keychain copy goes only after the new one can be read back.
    func moveGeminiKeyFromKeychain() async {
        guard let oldGeminiKey, geminiKey.hint == nil, !defaults.bool(forKey: "askedToMoveGeminiKey"), oldGeminiKey.exists else { return }
        defaults.set(true, forKey: "askedToMoveGeminiKey")
        // The user may have pasted a key while macOS was asking.
        guard let key = await oldGeminiKey.read(), geminiKey.hint == nil else { return }
        do { try geminiKey.save(key) } catch { return }
        if await geminiKey.isSaved(key) { oldGeminiKey.delete() }
    }

    let geminiKey: KeyFile
    @ObservationIgnored private let oldGeminiKey: KeychainItem?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, geminiKey: KeyFile, oldGeminiKey: KeychainItem? = nil) {
        self.geminiKey = geminiKey
        self.oldGeminiKey = oldGeminiKey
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
