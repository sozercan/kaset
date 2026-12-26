import Foundation

@MainActor
struct AccountScopes {
    private struct Finalization: Codable, Hashable, Comparable {
        let sourceOwnerID: String
        let targetOwnerID: String
        let accountIDs: [String]

        init(sourceOwnerID: String, targetOwnerID: String, accountIDs: Set<String>) {
            self.sourceOwnerID = sourceOwnerID
            self.targetOwnerID = targetOwnerID
            self.accountIDs = accountIDs.sorted()
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.sourceOwnerID, lhs.targetOwnerID) < (rhs.sourceOwnerID, rhs.targetOwnerID)
        }
    }

    private struct Persisted: Codable {
        var ownerIDsByAliasID: [String: String]
        var accountIDsByOwnerID: [String: [String]]
        var emailAliasIDs: [String]
        var pendingFinalizations: [Finalization]

        init(scopes: AccountScopes) {
            self.ownerIDsByAliasID = scopes.ownerIDByAlias
            self.accountIDsByOwnerID = scopes.accountIDsByOwner.mapValues { $0.sorted() }
            self.emailAliasIDs = scopes.emailAliasIDs.sorted()
            self.pendingFinalizations = scopes.pending.sorted()
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.ownerIDsByAliasID = try container.decode([String: String].self, forKey: .ownerIDsByAliasID)
            self.accountIDsByOwnerID = try container.decode([String: [String]].self, forKey: .accountIDsByOwnerID)
            self.emailAliasIDs = try container.decodeIfPresent([String].self, forKey: .emailAliasIDs) ?? []
            self.pendingFinalizations = try container.decodeIfPresent([Finalization].self, forKey: .pendingFinalizations) ?? []
        }
    }

    @MainActor
    private enum ContentScope {
        case durable(String)
        case provisional(id: String, conflict: Bool)
        case promoted(id: String, durable: String)

        var id: String {
            switch self {
            case let .durable(id), let .provisional(id, _), let .promoted(id, _): id
            }
        }

        static func next(after existing: Self?, durable: String?, conflict: Bool, accountID: String) -> Self {
            let fresh = { (conflict: Bool) in
                Self.provisional(id: FavoritesManager.opaqueIdentityID(for: "session-account\u{1F}\(UUID().uuidString)\u{1F}\(accountID)"), conflict: conflict)
            }
            switch (existing, durable) {
            case let (nil, durable?), let (.durable?, durable?), let (.provisional(_, true)?, durable?): return .durable(durable)
            case (nil, nil): return fresh(conflict)
            case let (.provisional(id, false)?, durable?): return .promoted(id: id, durable: durable)
            case let (.promoted(id, old)?, durable?): return old == durable ? .promoted(id: id, durable: old) : .durable(durable)
            case let (.provisional(_, wasConflict)?, nil) where conflict && !wasConflict: return fresh(true)
            case let (.provisional(id, wasConflict)?, nil): return .provisional(id: id, conflict: wasConflict)
            case (.durable?, nil), (.promoted?, nil): return fresh(true)
            }
        }
    }

    static let defaultsKey = "favorites.ownerState"

    private let defaults: UserDefaults?
    private let favorites: FavoritesManager
    private var ownerID: String?
    private var verifiedOwnerID: String?
    private(set) var provenOwnerID: String?
    private(set) var changedUser = false
    private var observedEmailAlias: String?
    private(set) var unownedLocalData = UnownedLocalData()
    private var ownerIDByAlias: [String: String] = [:]
    private var accountIDsByOwner: [String: Set<String>] = [:]
    private var emailAliasIDs: Set<String> = []
    private var pending: Set<Finalization> = []
    private var favoritesScopes: [String: String] = [:]
    private var contentScopes: [String: ContentScope] = [:]
    private let logger = DiagnosticsLogger.auth

    init(defaults: UserDefaults?, favorites: FavoritesManager = .shared) {
        self.defaults = defaults
        self.favorites = favorites
        guard let defaults else { return }
        let candidates = [favorites.loadOwnerStateBackup(), defaults.data(forKey: Self.defaultsKey)]
        for case let data? in candidates {
            guard let state = try? JSONDecoder().decode(Persisted.self, from: data) else { continue }
            self.ownerIDByAlias = state.ownerIDsByAliasID
            self.accountIDsByOwner = state.accountIDsByOwnerID.mapValues(Set.init)
            self.emailAliasIDs = Set(state.emailAliasIDs)
            self.pending = Set(state.pendingFinalizations)
            _ = favorites.saveOwnerStateBackup(data)
            defaults.set(data, forKey: Self.defaultsKey)
            break
        }
        self.unownedLocalData = .recorded(
            in: defaults, ownerIDs: Set(self.ownerIDByAlias.values.filter(self.hasEmailAlias)), hadLogin: !self.ownerIDByAlias.isEmpty
        )
        self.resumePendingFinalizations()
    }

    func favoritesScopeID(for accountID: String?) -> String? {
        accountID.flatMap { self.favoritesScopes[$0] }
    }

    func contentScopeID(for accountID: String?) -> String? {
        accountID.flatMap { self.contentScopes[$0]?.id }
    }

    func ownerID(signedInWith sapisid: String?) -> String? {
        Self.authAliasID(sapisid: sapisid).flatMap { self.ownerIDByAlias[$0] }.flatMap(self.activatableOwnerID)
    }

    mutating func reset() {
        self.ownerID = nil
        self.verifiedOwnerID = nil
        self.provenOwnerID = nil
        self.changedUser = false
        self.observedEmailAlias = nil
        self.favoritesScopes = [:]
        self.contentScopes = [:]
    }

    mutating func update(from response: AccountsListResponse, sapisid: String?) {
        var conflict = false
        if let owner = self.resolveOwnerID(response: response, sapisid: sapisid, conflict: &conflict) {
            let scopes = response.accounts.map { ($0.id, FavoritesManager.accountScopeID(ownerID: owner, accountID: $0.id)) }
            self.favoritesScopes = Dictionary(scopes) { $1 }
            for (accountID, scopeID) in self.favoritesScopes {
                self.favorites.recoverLegacyAccountFavorites(accountID: accountID, toScopeID: scopeID)
            }
        } else {
            self.favoritesScopes = [:]
        }
        self.changedUser = self.isAnotherUser(response)
        self.observedEmailAlias = Self.emailAliasID(response.googleEmail) ?? self.observedEmailAlias
        self.provenOwnerID = self.observedEmailAlias == nil
            ? self.ownerID(signedInWith: sapisid)
            : self.observedEmailAlias.flatMap { self.ownerIDByAlias[$0] }.flatMap(self.activatableOwnerID)
        let existing = self.changedUser ? [:] : self.contentScopes
        let scopes = response.accounts.map { account in
            (account.id, ContentScope.next(after: existing[account.id], durable: self.favoritesScopes[account.id], conflict: conflict, accountID: account.id))
        }
        self.contentScopes = Dictionary(scopes) { $1 }
    }

    func requiresBoundary(response: AccountsListResponse, sapisid: String?, currentAccountID: String?, nextAccountID: String?) -> Bool {
        guard let currentAccountID, currentAccountID == nextAccountID, let scope = self.contentScopes[currentAccountID],
              !self.isAnotherUser(response)
        else { return true }
        if case .provisional(_, conflict: true) = scope {
            return true
        }
        guard let authAlias = Self.authAliasID(sapisid: sapisid),
              let emailAlias = Self.emailAliasID(response.googleEmail),
              let authOwner = self.ownerIDByAlias[authAlias]
        else { return false }
        return self.hasEmailAlias(authOwner) && self.ownerIDByAlias[emailAlias] != authOwner
    }

    private func isAnotherUser(_ response: AccountsListResponse) -> Bool {
        guard let observedEmailAlias, let emailAlias = Self.emailAliasID(response.googleEmail) else { return false }
        return emailAlias != observedEmailAlias
    }

    private mutating func resolveOwnerID(response: AccountsListResponse, sapisid: String?, conflict: inout Bool) -> String? {
        self.resumePendingFinalizations()
        guard let authAlias = Self.authAliasID(sapisid: sapisid) else { return nil }
        let emailAlias = Self.emailAliasID(response.googleEmail)
        let authOwner = self.ownerIDByAlias[authAlias]
        let emailOwner = emailAlias.flatMap { self.ownerIDByAlias[$0] }
        guard let owner = self.selectOwnerID(authOwner: authOwner, emailOwner: emailOwner, conflict: &conflict) else { return nil }
        let accountIDs = Set(response.accounts.map(\.id)).union(self.favoritesScopes.keys)
        let sources = Set([self.ownerID, authOwner].compactMap(\.self)).subtracting([owner])
        for observed in sources.isEmpty ? [owner] : sources {
            self.accountIDsByOwner[observed, default: []].formUnion(accountIDs)
        }
        guard self.persist() else { return nil }
        var finalizations: [Finalization] = []
        for source in sources.sorted() {
            let migrated = self.accountIDsByOwner[source, default: []].union(accountIDs)
            guard self.favorites.prepareAccountScopeMerge(fromOwnerID: source, intoOwnerID: owner, accountIDs: Array(migrated)),
                  self.favorites.commitAccountScopeMerge(fromOwnerID: source, intoOwnerID: owner, accountIDs: Array(migrated))
            else { return self.activatableOwnerID(source) }
            finalizations.append(Finalization(sourceOwnerID: source, targetOwnerID: owner, accountIDs: migrated))
        }
        self.pending.formUnion(finalizations)
        self.adoptSources(sources, into: owner)
        self.bindAliases(owner: owner, authAlias: authAlias, emailAlias: emailAlias, emailOwner: emailOwner)
        if let emailAlias {
            self.verifiedOwnerID = self.ownerIDByAlias[emailAlias] == owner ? owner : nil
        }
        self.accountIDsByOwner[owner, default: []].formUnion(accountIDs)
        guard self.persist() else { return nil }
        self.pending.subtract(finalizations.filter(self.finalize))
        _ = self.persist()
        return self.verifiedOwnerID == owner ? self.activatableOwnerID(owner) : nil
    }

    private mutating func selectOwnerID(authOwner: String?, emailOwner: String?, conflict: inout Bool) -> String? {
        if let authOwner, let emailOwner, emailOwner != authOwner {
            guard !self.hasEmailAlias(authOwner) else {
                self.logger.warning("AccountService: Conflicting durable favorites identities; leaving scope unresolved")
                self.verifiedOwnerID = nil
                conflict = true
                return nil
            }
            return emailOwner
        }
        return authOwner ?? emailOwner ?? self.ownerID ?? UUID().uuidString.lowercased()
    }

    private mutating func adoptSources(_ sources: Set<String>, into owner: String) {
        for source in sources {
            for (alias, mapped) in self.ownerIDByAlias where mapped == source {
                self.ownerIDByAlias[alias] = owner
            }
            self.accountIDsByOwner[owner, default: []].formUnion(self.accountIDsByOwner.removeValue(forKey: source) ?? [])
        }
    }

    private mutating func bindAliases(owner: String, authAlias: String, emailAlias: String?, emailOwner: String?) {
        self.ownerID = owner
        self.ownerIDByAlias[authAlias] = owner
        guard let emailAlias else { return }
        if emailOwner == owner || (emailOwner == nil && !self.hasEmailAlias(owner)) {
            self.ownerIDByAlias[emailAlias] = owner
            self.emailAliasIDs.insert(emailAlias)
        } else {
            self.logger.warning("AccountService: Ignoring conflicting favorites email fingerprint")
        }
    }

    private func activatableOwnerID(_ owner: String) -> String? {
        self.hasEmailAlias(owner) ? owner : nil
    }

    private func hasEmailAlias(_ owner: String) -> Bool {
        self.emailAliasIDs.contains { self.ownerIDByAlias[$0] == owner }
    }

    private mutating func resumePendingFinalizations() {
        let finalized = self.pending.filter(self.finalize)
        guard !finalized.isEmpty else { return }
        self.pending.subtract(finalized)
        _ = self.persist()
    }

    private func persist() -> Bool {
        guard let defaults else { return true }
        guard let data = try? JSONEncoder().encode(Persisted(scopes: self)),
              self.favorites.saveOwnerStateBackup(data)
        else { return false }
        defaults.set(data, forKey: Self.defaultsKey)
        return true
    }

    private func finalize(_ finalization: Finalization) -> Bool {
        self.favorites.finalizeAccountScopeMerge(
            fromOwnerID: finalization.sourceOwnerID,
            intoOwnerID: finalization.targetOwnerID,
            accountIDs: finalization.accountIDs
        )
    }

    private static func authAliasID(sapisid: String?) -> String? {
        sapisid.map { FavoritesManager.opaqueIdentityID(for: "credential\u{1F}\($0)") }
    }

    private static func emailAliasID(_ email: String?) -> String? {
        guard let email = email?.trimmingCharacters(in: .whitespacesAndNewlines), !email.isEmpty else { return nil }
        return FavoritesManager.identityID(for: "email\u{1F}\(email)")
    }
}
