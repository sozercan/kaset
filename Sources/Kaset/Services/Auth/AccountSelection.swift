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
    private var primaryOwner: String?

    func primaryConfirmation(auth: AuthService) -> PrimaryAccountConfirmation? {
        let primaries = self.accounts.filter(\.isPrimary)
        guard primaries.count == 1, let primary = primaries.first, self.primaryOwner == self.scopes.lastEmailAliasID else { return nil }
        return PrimaryAccountConfirmation(owner: self.primaryOwner, primary: primary, allowGuest: auth.isGuestModeEnabled) {
            YTMusicClient(authService: auth)
        }
    }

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

    var currentBrandId: String? {
        self.currentAccount?.brandId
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

    func requiresBoundary(for response: AccountsListResponse, sapisid: String?, next: UserAccount?) -> Bool {
        self.scopes.requiresBoundary(response: response, sapisid: sapisid, currentAccountID: self.currentAccount?.id, nextAccountID: next?.id)
    }

    @discardableResult
    mutating func load(_ response: AccountsListResponse, identity: UInt64, sapisid: String?) -> Bool {
        let previousOwner = self.scopes.lastEmailAliasID
        self.scopes.update(from: response, sapisid: sapisid)
        self.primaryOwner = AccountScopes.emailAliasID(response.primaryOwnerEmail)
        self.snapshot = .loaded(identity: identity, accounts: response.accounts, current: nil)
        return previousOwner != nil && previousOwner != self.scopes.lastEmailAliasID
    }

    mutating func markFailed() {
        if case .unresolved = self.snapshot {
            self.snapshot = .failed
        }
    }

    mutating func select(_ account: UserAccount?, isGuest: Bool, persists: Bool) {
        if case let .loaded(identity, accounts, _) = self.snapshot {
            self.snapshot = .loaded(identity: identity, accounts: accounts, current: account)
        }
        SongLikeStatusManager.shared.setActiveAccountID(isGuest ? SongLikeStatusManager.guestAccountID : account?.id)
        if isGuest {
            FavoritesManager.shared.setDeferredAccountScopeID(self.currentFavoritesScopeID, legacyAccountID: account?.id)
        } else {
            FavoritesManager.shared.setActiveAccountScopeID(self.currentFavoritesScopeID, legacyAccountID: account?.id)
        }
        if persists, let account {
            UserDefaults.standard.set(account.id, forKey: Self.savedAccountKey)
        }
    }

    mutating func reset() {
        self.snapshot = .unresolved
        self.primaryOwner = nil
        self.scopes.reset()
        SongLikeStatusManager.shared.clearCache()
        SongLikeStatusManager.shared.setActiveAccountID(nil)
        FavoritesManager.shared.setActiveAccountScopeID(nil)
    }
}
