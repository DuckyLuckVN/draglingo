import DragLingoCore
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

enum TranslatorChoice: Hashable, RawRepresentable {
    case apple, appleIntelligence, service(AIService)

    init?(rawValue: String) {
        switch rawValue {
        case "apple": self = .apple
        case "appleIntelligence": self = .appleIntelligence
        default:
            guard let service = AIService(rawValue: rawValue) else { return nil }
            self = .service(service)
        }
    }

    var rawValue: String {
        switch self {
        case .apple: "apple"
        case .appleIntelligence: "appleIntelligence"
        case .service(let service): service.rawValue
        }
    }
}

extension TranslatorChoice {
    var title: String {
        switch self {
        case .apple: "Apple Translate"
        case .appleIntelligence: "Apple Intelligence"
        case .service(let service): service.title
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

    /// Model names the user has chosen, by service.
    private var models: [String: String] { didSet { defaults.set(models, forKey: "models") } }
    private(set) var customAddress: URL? { didSet { defaults.set(customAddress?.absoluteString, forKey: "customAddress") } }

    private(set) var script: URL? { didSet { defaults.set(script?.path, forKey: "script") } }
    private var scriptFingerprint: String? { didSet { defaults.set(scriptFingerprint, forKey: "scriptFingerprint") } }

    func key(for service: AIService) -> KeyFile { keys[service]! }
    func model(for service: AIService) -> String? { models[service.rawValue] ?? service.models.first }
    func setModel(_ model: String, for service: AIService) { models[service.rawValue] = model }
    var isUnlockingKey: Bool { keys.values.contains(where: \.isUnlocking) }

    func isSetUp(_ service: AIService) -> Bool {
        if service == .script { return script != nil }
        if service == .custom { return customAddress != nil && model(for: service) != nil }
        return service.isLocal ? model(for: service) != nil : key(for: service).hint != nil
    }

    /// May ask for Touch ID or the password when the chosen service has a protected key.
    func engine() async -> Engine {
        switch translator {
        case .apple: return .apple
        case .appleIntelligence: return .appleIntelligence
        case .service(let service):
            do {
                return .service(try await connection(for: service))
            } catch {
                return .failed(error as? ServiceError ?? ServiceError(.locked, service))
            }
        }
    }

    func connection(for service: AIService) async throws -> AIConnection {
        if service == .script {
            guard let script else { throw ServiceError(.noKey, service) }
            return AIConnection(service, address: script, model: "", key: nil, fingerprint: scriptFingerprint)
        }
        guard let address = service.address ?? customAddress, let model = model(for: service) else { throw ServiceError(.noKey, service) }
        return AIConnection(service, address: address, model: model, key: try await key(for: service).key())
    }

    func save(_ connection: AIConnection) -> Bool {
        let service = connection.service, file = key(for: service)
        if service == .script {
            script = connection.address
            scriptFingerprint = connection.fingerprint
            return true
        }
        do { if let key = connection.key { try file.save(key) } else { try file.delete() } } catch { return false }
        if connection.model != service.models.first { setModel(connection.model, for: service) }
        if service == .custom { customAddress = connection.address }
        return true
    }

    func remove(_ service: AIService) -> Bool {
        do { try key(for: service).delete() } catch { return false }
        models[service.rawValue] = nil
        if service == .script { (script, scriptFingerprint) = (nil, nil) }
        if service == .custom { customAddress = nil }
        if translator == .service(service) { translator = .apple }
        return true
    }

    @ObservationIgnored private let keys: [AIService: KeyFile]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, keys: (AIService) -> KeyFile) {
        self.keys = Dictionary(uniqueKeysWithValues: AIService.allCases.map { ($0, keys($0)) })
        self.defaults = defaults
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        translator = defaults.string(forKey: "translator").flatMap(TranslatorChoice.init) ?? .apple
        models = defaults.dictionary(forKey: "models") as? [String: String] ?? [:]
        script = defaults.string(forKey: "script").map { URL(filePath: $0) }
        scriptFingerprint = defaults.string(forKey: "scriptFingerprint")
        customAddress = defaults.string(forKey: "customAddress").flatMap(AIConnection.address)
        translateTo = defaults.string(forKey: "translateTo").flatMap(TranslateTo.init) ?? .automatic
        openIn = defaults.string(forKey: "openIn").flatMap(OpenIn.init) ?? .lastUsed
        toolbarPosition = defaults.string(forKey: "toolbarPosition").flatMap(ToolbarPosition.init) ?? .topRight
        copiesAutomatically = defaults.bool(forKey: "copiesAutomatically")
        lastMode = defaults.string(forKey: "mode").flatMap(ResultModel.Mode.init) ?? .lens
    }
}
