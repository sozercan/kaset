import Foundation
import Security
import Synchronization

struct CredentialStore: Sendable {
    enum Slot: Hashable, Sendable {
        case archive
        case restorePolicy
        case tombstone
        case legacyArchive
    }

    enum Item: Equatable, Sendable {
        case data(Data)
        case missing
        case unreadable
    }

    let read: @Sendable (Slot) -> Item
    let write: @Sendable (Slot, Data) -> Bool
    let delete: @Sendable (Slot) -> Bool

    static func inMemory() -> CredentialStore {
        let box = InMemorySlots()
        return CredentialStore(
            read: { slot in box.items.withLock { $0[slot].map(Item.data) ?? .missing } },
            write: { slot, data in box.items.withLock { $0[slot] = data }
                return true
            },
            delete: { slot in box.items.withLock { $0[slot] = nil }
                return true
            }
        )
    }

    static var live: CredentialStore {
        #if DEBUG
            if ProcessInfo.processInfo.environment["KASET_DEBUG_COOKIE_STORAGE"]?.lowercased() != "keychain" {
                return self.debugFile
            }
            return self.keychain(mirrorsArchiveToFile: true)
        #else
            return self.keychain(mirrorsArchiveToFile: false)
        #endif
    }

    static func tombstoneKey(usesDebugFileStorage: Bool) -> String {
        usesDebugFileStorage ? "authCookieBackupInvalidated.debugFileStorage" : "authCookieBackupInvalidated"
    }

    private static func keychain(mirrorsArchiveToFile: Bool) -> CredentialStore {
        let tombstoneKey = self.tombstoneKey(usesDebugFileStorage: false)
        let legacyFile = SecureFile(name: "cookies.dat")
        return CredentialStore(
            read: { slot in
                switch slot {
                case .archive: KeychainItem.archive.read()
                case .restorePolicy: KeychainItem.restorePolicy.read()
                case .tombstone: UserDefaults.standard.bool(forKey: tombstoneKey) ? .data(Data([1])) : .missing
                case .legacyArchive: legacyFile.read()
                }
            },
            write: { slot, data in
                switch slot {
                case .archive:
                    if mirrorsArchiveToFile {
                        _ = legacyFile.write(data)
                    }
                    return KeychainItem.archive.write(data)
                case .restorePolicy: return KeychainItem.restorePolicy.write(data)
                case .tombstone: return Self.setTombstone(true, key: tombstoneKey)
                case .legacyArchive: return legacyFile.write(data)
                }
            },
            delete: { slot in
                switch slot {
                case .archive: KeychainItem.archive.delete() && (!mirrorsArchiveToFile || legacyFile.delete())
                case .restorePolicy: KeychainItem.restorePolicy.delete()
                case .tombstone: Self.setTombstone(false, key: tombstoneKey)
                case .legacyArchive: mirrorsArchiveToFile || legacyFile.delete()
                }
            }
        )
    }

    private static var debugFile: CredentialStore {
        let tombstoneKey = self.tombstoneKey(usesDebugFileStorage: true)
        let files: [Slot: SecureFile] = [
            .archive: SecureFile(name: "cookies.dat"),
            .restorePolicy: SecureFile(name: "cookies.dat.restore-policy"),
        ]
        return CredentialStore(
            read: { slot in
                if slot == .tombstone {
                    return UserDefaults.standard.bool(forKey: tombstoneKey) ? .data(Data([1])) : .missing
                }
                return files[slot]?.read() ?? .missing
            },
            write: { slot, data in
                slot == .tombstone ? Self.setTombstone(true, key: tombstoneKey) : files[slot]?.write(data) ?? true
            },
            delete: { slot in
                slot == .tombstone ? Self.setTombstone(false, key: tombstoneKey) : files[slot]?.delete() ?? true
            }
        )
    }

    private static func setTombstone(_ present: Bool, key: String) -> Bool {
        if present {
            UserDefaults.standard.set(true, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
        return UserDefaults.standard.synchronize()
    }
}

private final class InMemorySlots: Sendable {
    let items = Mutex<[CredentialStore.Slot: Data]>([:])
}

private struct KeychainItem {
    static let archive = KeychainItem(account: "youtube-music-cookies")
    static let restorePolicy = KeychainItem(account: "youtube-music-cookies-restore-policy")

    let account: String

    private var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.kaset.auth-cookies", kSecAttrAccount: self.account]
    }

    func read() -> CredentialStore.Item {
        var query = self.query
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: AnyObject?
        switch SecItemCopyMatching(query as CFDictionary, &result) {
        case errSecSuccess: return (result as? Data).map(CredentialStore.Item.data) ?? .unreadable
        case errSecItemNotFound: return .missing
        default: return .unreadable
        }
    }

    func write(_ data: Data) -> Bool {
        let attributes: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleWhenUnlocked]
        let status = SecItemUpdate(self.query as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(self.query.merging(attributes) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    func delete() -> Bool {
        let status = SecItemDelete(self.query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

private struct SecureFile {
    let name: String

    private var url: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kaset", isDirectory: true)
            .appendingPathComponent(self.name)
    }

    func read() -> CredentialStore.Item {
        guard let url else { return .unreadable }
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        return (try? Data(contentsOf: url)).map(CredentialStore.Item.data) ?? .unreadable
    }

    func write(_ data: Data) -> Bool {
        guard let url else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return true
        } catch {
            return false
        }
    }

    func delete() -> Bool {
        guard let url else { return false }
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }
}
