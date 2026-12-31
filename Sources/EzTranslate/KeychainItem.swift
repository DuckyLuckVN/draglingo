import Foundation
import Security

protocol SecretStore {
    func read() -> String?
    /// nil removes the secret. Returns whether it worked.
    func write(_ secret: String?) -> Bool
}

/// One secret in the user's login keychain.
struct KeychainItem: SecretStore {
    let service: String

    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "api-key"] }

    func read() -> String? {
        var result: CFTypeRef?
        let query = query.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ secret: String?) -> Bool {
        guard let secret else {
            return [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary))
        }
        let value = [kSecValueData: Data(secret.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
