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
    var translateTo: TranslateTo { didSet { defaults.set(translateTo.rawValue, forKey: "translateTo") } }
    var openIn: OpenIn { didSet { defaults.set(openIn.rawValue, forKey: "openIn") } }
    var copiesAutomatically: Bool { didSet { defaults.set(copiesAutomatically, forKey: "copiesAutomatically") } }
    var lastMode: ResultModel.Mode { didSet { defaults.set(lastMode.rawValue, forKey: "mode") } }

    var startMode: ResultModel.Mode {
        switch openIn {
        case .lastUsed: lastMode
        case .lens: .lens
        case .text: .text
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        translateTo = defaults.string(forKey: "translateTo").flatMap(TranslateTo.init) ?? .automatic
        openIn = defaults.string(forKey: "openIn").flatMap(OpenIn.init) ?? .lastUsed
        copiesAutomatically = defaults.bool(forKey: "copiesAutomatically")
        lastMode = defaults.string(forKey: "mode").flatMap(ResultModel.Mode.init) ?? .lens
    }
}
