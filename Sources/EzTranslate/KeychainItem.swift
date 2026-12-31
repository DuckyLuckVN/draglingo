import Foundation
import Security

/// Where versions before 0.12 kept the Gemini key. Only used to move it out.
struct KeychainItem: Sendable {
    let service: String

    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "api-key"] }

    /// Never asks the user.
    var exists: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess }

    /// macOS may ask for the login password.
    func read() async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var result: CFTypeRef?
                let query = query.merging([kSecReturnData: true]) { $1 }
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                let data = status == errSecSuccess ? result as? Data : nil
                continuation.resume(returning: data.map { String(decoding: $0, as: UTF8.self) })
            }
        }
    }

    @discardableResult
    func delete() -> Bool { [errSecSuccess, errSecItemNotFound].contains(SecItemDelete(query as CFDictionary)) }
}
