import CryptoKit
import Foundation
import LocalAuthentication
import EzTranslateCore

/// The user's Gemini key, in a private file outside the app and the project.
///
/// Unprotected, the file can be read by anything running as this user. Protected, the key is
/// encrypted for this Mac's Secure Enclave, which only decrypts it after Touch ID or the Mac password.
@MainActor
@Observable
final class KeyFile {
    private struct Contents: Codable {
        var hint: String
        var key: String?
        var sealed: Sealed?
    }

    private struct Sealed: Codable {
        /// The enclave's own encrypted reference to its private key; useless on another Mac.
        let enclaveKey: Data
        let sender: Data
        let box: Data
    }

    enum Problem: LocalizedError {
        case noSecureEnclave

        var errorDescription: String? { "This Mac can’t protect the key with Touch ID or a password." }
    }

    static let standard = URL.applicationSupportDirectory.appending(path: "EzTranslate/gemini-key.json")

    private var contents: Contents?
    /// True while macOS asks for Touch ID or the password.
    private(set) var isUnlocking = false

    @ObservationIgnored private let url: URL
    @ObservationIgnored private let access: SecAccessControlCreateFlags
    @ObservationIgnored private let mayAsk: Bool
    /// Kept until the app quits, so the user is asked once.
    @ObservationIgnored private var unlocked: String?
    @ObservationIgnored private var unlocking: Task<String, Error>?

    init(url: URL = standard, access: SecAccessControlCreateFlags = [.privateKeyUsage, .userPresence], mayAsk: Bool = true) {
        self.url = url
        self.access = access
        self.mayAsk = mayAsk
        contents = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }
    }

    /// The end of the key, enough to recognize it; readable without unlocking. nil when there is none.
    var hint: String? { contents?.hint }
    var isProtected: Bool { contents?.sealed != nil }

    /// Asks for Touch ID or the password when the key is protected and not yet unlocked.
    func key() async throws -> String? {
        if let key = contents?.key ?? unlocked { return key }
        guard let sealed = contents?.sealed else { return nil }
        // Several translations can wait for the same answer.
        if let unlocking { return try await unlocking.value }
        let mayAsk = mayAsk
        let task = Task { try await Self.open(sealed, mayAsk: mayAsk) }
        unlocking = task
        isUnlocking = true
        defer {
            unlocking = nil
            isUnlocking = false
        }
        let key = try await task.value
        // Deleted or replaced while macOS was asking.
        guard contents?.sealed?.box == sealed.box else { return contents?.key ?? unlocked }
        unlocked = key
        return key
    }

    /// Whether the file on disk holds this key, readable without asking.
    func isSaved(_ key: String) async -> Bool {
        (try? await KeyFile(url: url, mayAsk: false).key()) == key
    }

    /// Keeps the current protection.
    func save(_ key: String) throws { try write(key, isProtected: isProtected) }

    func setProtected(_ isProtected: Bool) async throws {
        guard isProtected != self.isProtected, let key = try await key() else { return }
        try write(key, isProtected: isProtected)
    }

    func delete() throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        contents = nil
        unlocked = nil
    }

    private func write(_ key: String, isProtected: Bool) throws {
        let hint = "••••" + (key.count >= 12 ? key.suffix(4) : "")
        let new = Contents(hint: hint, key: isProtected ? nil : key, sealed: isProtected ? try Self.seal(key, access: access) : nil)
        let folder = url.deletingLastPathComponent(), files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Private from the first byte, and never half written.
        let draft = folder.appending(path: ".\(UUID().uuidString)")
        guard files.createFile(atPath: draft.path, contents: try JSONEncoder().encode(new), attributes: [.posixPermissions: 0o600]),
              rename(draft.path, url.path) == 0 else {
            try? files.removeItem(at: draft)
            throw CocoaError(.fileWriteUnknown)
        }
        contents = new
        unlocked = key
    }

    private static func seal(_ key: String, access: SecAccessControlCreateFlags) throws -> Sealed {
        guard SecureEnclave.isAvailable,
              let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, access, nil)
        else { throw Problem.noSecureEnclave }
        let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: control)
        let sender = P256.KeyAgreement.PrivateKey()
        let secret = try sender.sharedSecretFromKeyAgreement(with: enclaveKey.publicKey)
        let box = try AES.GCM.seal(Data(key.utf8), using: symmetricKey(secret)).combined!
        return Sealed(enclaveKey: enclaveKey.dataRepresentation, sender: sender.publicKey.rawRepresentation, box: box)
    }

    private nonisolated static func open(_ sealed: Sealed, mayAsk: Bool) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            // Blocks until the user answers, so it needs its own thread.
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let context = LAContext()
                    context.localizedReason = "use your Gemini key"
                    context.interactionNotAllowed = !mayAsk
                    do {
                        let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation: sealed.enclaveKey, authenticationContext: context)
                        let secret = try enclaveKey.sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PublicKey(rawRepresentation: sealed.sender))
                        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: sealed.box), using: symmetricKey(secret))
                        return String(decoding: data, as: UTF8.self)
                    } catch {
                        throw GeminiError.locked
                    }
                })
            }
        }
    }

    private nonisolated static func symmetricKey(_ secret: SharedSecret) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: Data("EzTranslate Gemini key".utf8), outputByteCount: 32)
    }
}
