import Foundation

actor CookieArchive {
    enum Decision: Equatable {
        case allowed(Data?)
        case denied
        case unavailable
    }

    private let store: CredentialStore
    private let logger = DiagnosticsLogger.webKit

    init(store: CredentialStore) {
        self.store = store
    }

    func decision() -> Decision {
        if case .data = self.store.read(.tombstone) {
            return .denied
        }
        switch self.store.read(.restorePolicy) {
        case .data(Data([1])):
            return self.allowedArchive()
        case .data(Data([0])):
            return .denied
        case .data, .unreadable:
            return .unavailable
        case .missing:
            return self.migrateMissingPolicy()
        }
    }

    func save(_ data: Data) -> Bool {
        let saved = self.store.write(.archive, data)
        if !saved {
            self.logger.error("Could not save the authentication-cookie archive")
        }
        return saved
    }

    func allowRestore() -> Bool {
        self.store.delete(.tombstone) && self.store.write(.restorePolicy, Data([1]))
    }

    func denyRestore() -> Bool {
        let tombstoned = self.store.write(.tombstone, Data([1]))
        return self.store.write(.restorePolicy, Data([0])) && tombstoned
    }

    func invalidate() -> Bool {
        self.logger.notice("Invalidating the authentication-cookie archive")
        let denied = self.denyRestore()
        let deletedArchive = self.store.delete(.archive)
        return self.store.delete(.legacyArchive) && deletedArchive && denied
    }

    private func allowedArchive() -> Decision {
        switch self.store.read(.archive) {
        case let .data(data): .allowed(data)
        case .missing: .allowed(self.migrateLegacyArchive())
        case .unreadable: .unavailable
        }
    }

    private func migrateMissingPolicy() -> Decision {
        switch self.store.read(.archive) {
        case .missing:
            return .allowed(self.migrateLegacyArchive())
        case .unreadable:
            return .unavailable
        case let .data(data):
            guard AuthCookies.isRestorableArchive(data) else { return .denied }
            return self.store.write(.restorePolicy, Data([1])) ? .allowed(data) : .unavailable
        }
    }

    private func migrateLegacyArchive() -> Data? {
        guard case let .data(legacy) = self.store.read(.legacyArchive) else { return nil }
        guard let data = AuthCookies.encodeArchive(AuthCookies.decodeArchive(legacy)) else {
            _ = self.store.delete(.legacyArchive)
            return nil
        }
        guard self.store.write(.archive, data) else { return nil }
        self.logger.info("Migrated the legacy cookie file to secure storage")
        _ = self.store.delete(.legacyArchive)
        return data
    }
}
