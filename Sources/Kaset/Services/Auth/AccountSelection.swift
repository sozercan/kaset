import Foundation

@MainActor
struct AccountSelection {
    private enum Snapshot: Equatable {
        case unresolved
        case failed
        case loaded(identity: UInt64, accounts: [UserAccount], current: UserAccount?)
    }

    private static let savedAccountKey = "selectedBrandId"

    private var snapshot = Snapshot.unresolved
    private var scopes: AccountScopes
    var browserIdentity = BrowserIdentity.unconfirmed

    init(defaults: UserDefaults?) {
        self.scopes = AccountScopes(defaults: defaults)
    }

    var accounts: [UserAccount] {
        if case let .loaded(_, accounts, _) = self.snapshot {
            accounts
        } else {
            []
        }
    }

    var currentAccount: UserAccount? {
        if case let .loaded(_, _, current) = self.snapshot {
            current
        } else {
            nil
        }
    }

    var hasBrandAccounts: Bool {
        self.accounts.count > 1
    }

    var loadedIdentity: UInt64? {
        if case let .loaded(identity, _, _) = self.snapshot {
            identity
        } else {
            nil
        }
    }

    var didCompleteAccountResolution: Bool {
        self.snapshot != .unresolved
    }

    var accountResolutionFailed: Bool {
        self.snapshot == .failed
    }

    var currentAccountScopeID: String? {
        self.scopes.contentScopeID(for: self.currentAccount?.id)
    }

    var currentFavoritesScopeID: String? {
        self.scopes.favoritesScopeID(for: self.currentAccount?.id)
    }

    var ownerID: String? {
        self.scopes.provenOwnerID
    }

    func publish(to auth: AuthService) {
        auth.publish(self.published)
        let principal = auth.principal
        SongLikeStatusManager.shared.setActiveAccountID(principal.scopeID)
        if auth.settled.isGuestModeEnabled {
            FavoritesManager.shared.enterGuestMode()
        } else {
            let channelID = principal.channel?.id
            FavoritesManager.shared.setActiveAccountScopeID(channelID == nil ? nil : self.currentFavoritesScopeID, legacyAccountID: channelID)
        }
    }

    private var published: ChannelSelection {
        guard let account = self.currentAccount, let scopeID = self.currentAccountScopeID else {
            return self.accountResolutionFailed ? .failed : .unresolved
        }
        let channel = Channel(id: account.id, brandID: account.brandId, scopeID: scopeID, ownerID: self.ownerID)
        return .selected(channel, self.browserIdentity)
    }

    func ownerID(signedInWith sapisid: String?) -> String? {
        self.scopes.ownerID(signedInWith: sapisid)
    }

    static func forgetSavedAccount() {
        UserDefaults.standard.removeObject(forKey: self.savedAccountKey)
    }

    func preferredAccount(in response: AccountsListResponse, verifiedID: String? = nil) -> UserAccount? {
        let saved = UserDefaults.standard.string(forKey: Self.savedAccountKey)
        return response.accounts.first { $0.id == saved }
            ?? response.selectedAccount
            ?? response.accounts.first { $0.id == verifiedID }
            ?? response.accounts.first
    }

    func fallbackAccount(in response: AccountsListResponse) -> UserAccount? {
        let preferred = self.preferredAccount(in: response)
        return preferred?.isSelected == true ? preferred : response.accounts.first(where: \.isPrimary) ?? preferred
    }

    func requiresBoundary(for response: AccountsListResponse, sapisid: String?, next: UserAccount?) -> Bool {
        self.scopes.requiresBoundary(response: response, sapisid: sapisid, currentAccountID: self.currentAccount?.id, nextAccountID: next?.id)
    }

    mutating func load(_ response: AccountsListResponse, identity: UInt64, sapisid: String?, selecting account: UserAccount?) {
        self.scopes.update(from: response, sapisid: sapisid)
        self.snapshot = .loaded(identity: identity, accounts: response.accounts, current: account)
    }

    mutating func markFailed() {
        if case .unresolved = self.snapshot {
            self.snapshot = .failed
        }
    }

    mutating func select(_ account: UserAccount?, persists: Bool) {
        if case let .loaded(identity, accounts, _) = self.snapshot {
            self.snapshot = .loaded(identity: identity, accounts: accounts, current: account)
        }
        if persists, let account {
            UserDefaults.standard.set(account.id, forKey: Self.savedAccountKey)
        }
    }

    mutating func reset() {
        self.snapshot = .unresolved
        self.browserIdentity = .unconfirmed
        self.scopes.reset()
    }
}
