import Foundation

@MainActor
struct AccountSelection {
    private enum Snapshot: Equatable {
        case unresolved
        case failed
        case loaded(identity: UInt64, accounts: [UserAccount], current: UserAccount?)
    }

    private static let savedAccountKey = "selectedBrandId"
    private static let lastAccountKey = "localData.lastAccountID"

    private var snapshot = Snapshot.unresolved
    private var scopes: AccountScopes
    private var reportedAccountID: String?
    var browserIdentity = BrowserIdentity.unconfirmed

    init(defaults: UserDefaults?) {
        let standard: UserDefaults? = UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests ? nil : .standard
        self.scopes = AccountScopes(defaults: defaults ?? standard)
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

    var changedUser: Bool {
        self.scopes.changedUser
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
        self.activateLocalData(for: auth)
    }

    private func activateLocalData(for auth: AuthService) {
        let owner = self.localDataOwner(for: auth)
        let unowned = self.scopes.unownedLocalData
        let adopts = switch owner {
        case .unknown: false
        case .guest: unowned.belongsToGuest && auth.sapisid == nil
        case .channel: auth.principal.channel?.ownerID.map(unowned.belongsToUser) ?? false
        }
        SidebarPinnedItemsManager.shared.activate(owner, adoptsUnowned: adopts && owner != .guest)
        YouTubeSearchHistoryStore.shared.activate(owner, adoptsUnowned: adopts)
        if let accountID = auth.principal.channel?.id {
            UserDefaults.standard.set(accountID, forKey: Self.lastAccountKey)
        }
    }

    private func localDataOwner(for auth: AuthService) -> LocalDataOwner {
        switch auth.settled {
        case .initializing, .signingIn, .restoreUnavailable, .cleanupRequired(.sessionLost), .signedOut(.sessionLost):
            return .unknown
        case .cleanupRequired, .signedOut, .signedIn(_, guest: true):
            return .guest
        case let .signedIn(sapisid, _):
            let accountID = self.currentAccount?.id ?? UserDefaults.standard.string(forKey: Self.lastAccountKey)
            let ownerID = self.currentAccount == nil ? self.ownerID(signedInWith: sapisid) : self.ownerID
            guard let accountID, let ownerID else { return .unknown }
            return .channel(FavoritesManager.accountScopeID(ownerID: ownerID, accountID: accountID))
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
        UserDefaults.standard.removeObject(forKey: self.lastAccountKey)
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
        return preferred != nil && preferred?.id == response.selectedAccountID ? preferred : response.accounts.first(where: \.isPrimary) ?? preferred
    }

    func requiresBoundary(for response: AccountsListResponse, sapisid: String?, next: UserAccount?) -> Bool {
        self.scopes.requiresBoundary(response: response, sapisid: sapisid, currentAccountID: self.currentAccount?.id, nextAccountID: next?.id)
    }

    mutating func load(_ response: AccountsListResponse, identity: UInt64, sapisid: String?, selecting account: UserAccount?) {
        self.scopes.update(from: response, sapisid: sapisid)
        self.record(response)
        self.snapshot = .loaded(identity: identity, accounts: response.accounts, current: account)
    }

    mutating func record(_ response: AccountsListResponse) {
        self.reportedAccountID = response.selectedAccountID
    }

    func isReported(_ account: UserAccount?) -> Bool {
        account != nil && account?.id == self.reportedAccountID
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
        self.reportedAccountID = nil
        self.browserIdentity = .unconfirmed
        self.scopes.reset()
    }
}
