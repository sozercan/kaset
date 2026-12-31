import Foundation
import Security

@MainActor
final class KeychainCredentialStore {
    enum Key: String {
        case lastFMSessionKey
        case lastFMUsername
        case listenBrainzToken
        case listenBrainzUsername
    }

    struct SaveError: Error, LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            "Keychain save failed with status: \(self.status)"
        }
    }

    private let servicePrefix: String

    init(servicePrefix: String = "com.sertacozercan.Kaset") {
        self.servicePrefix = servicePrefix
    }

    func value(for key: Key) -> String? {
        var query = self.query(for: key)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String, for key: Key) throws {
        self.remove(key)
        var query = self.query(for: key)
        query[kSecValueData] = Data(value.utf8)
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw SaveError(status: status) }
    }

    func remove(_ key: Key) {
        SecItemDelete(self.query(for: key) as CFDictionary)
    }

    private func query(for key: Key) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: "\(self.servicePrefix).\(key.rawValue)",
            kSecAttrService: self.servicePrefix,
        ]
    }
}
