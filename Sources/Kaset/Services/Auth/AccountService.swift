import Foundation
import Observation

@MainActor
@Observable
@dynamicMemberLookup
final class AccountService {
    enum VerificationSource {
        case restoration, identityChange
    }

    private(set) var verifiedAccountId: String?

    @ObservationIgnored var onVerificationLost: (@MainActor (VerificationSource) -> Void)?
    @ObservationIgnored var onBrowserSessionReady: (@MainActor (VerificationSource) -> Void)?
    @ObservationIgnored var onIdentityVerified: (@MainActor (String, VerificationSource) -> Void)?
    private(set) var verifiedIdentitySequence = 0
    private(set) var failure: AccountFailure?
    private var selection: AccountSelection
    private var switchInFlight: UUID?
    @ObservationIgnored private let fetchFlight = SingleFlight<Void>()
    @ObservationIgnored private var pinTask: Task<Void, Never>?
    @ObservationIgnored private var observedIdentity: UInt64
    @ObservationIgnored private var boundary: AccountBoundary?
    private let navigator: SessionNavigator
    private let ytMusicClient: any YTMusicClientProtocol
    private let authService: AuthService
    private let logger = DiagnosticsLogger.auth

    init(
        ytMusicClient: any YTMusicClientProtocol,
        authService: AuthService,
        webKitManager: (any WebKitManagerProtocol)? = nil,
        favoritesOwnerDefaults: UserDefaults? = nil
    ) {
        self.ytMusicClient = ytMusicClient
        self.authService = authService
        self.navigator = SessionNavigator(webKitManager: webKitManager)
        self.observedIdentity = authService.accountIdentityGeneration
        let isTesting = UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests
        self.selection = AccountSelection(defaults: favoritesOwnerDefaults ?? (isTesting ? nil : .standard))
        authService.onPhaseChange = { [weak self] previous in
            guard let self else { return }
            if self.authService.state == .loggedOut, !self.authService.needsReauth {
                AccountSelection.forgetSavedAccount()
            }
            let identityChanged = self.observedIdentity != self.authService.accountIdentityGeneration
            if identityChanged {
                self.reset()
            }
            let personal = self.authService.hasPersonalAccount
            guard identityChanged || personal != previous.hasPersonalAccount else { return }
            if previous.hasPersonalAccount || (personal && self.verifiedAccountId == nil) || (previous.isGuestModeEnabled && self.authService.needsReauth) {
                self.onVerificationLost?(.identityChange)
            }
            if personal, self.verifiedAccountId == nil, previous != .initializing {
                Task { await self.fetchAccounts() }
            }
        }
        authService.signOutPreparation = { [weak self] in
            await self?.prepareForReauthentication()
        }
    }

    subscript<Value>(dynamicMember keyPath: KeyPath<AccountSelection, Value>) -> Value {
        self.selection[keyPath: keyPath]
    }

    var isLoading: Bool {
        self.switchInFlight != nil || self.fetchFlight.isRunning
    }

    var lastError: (any Error)? {
        self.failure?.error
    }

    var lastErrorWasFetch: Bool {
        self.failure?.isFetch ?? false
    }

    var errorSequence: UUID? {
        self.failure?.id
    }

    func setAccountBoundaryHandlers(
        willBegin: @escaping @MainActor () -> Void,
        didEnd: @escaping @MainActor () -> Void,
        drain: @escaping @MainActor () async -> Void
    ) {
        self.boundary = AccountBoundary(willBegin: willBegin, didEnd: didEnd, drain: drain)
    }

    func clearError() {
        self.failure = nil
    }

    func fetchAccounts() async {
        guard self.authService.hasPersonalAccount, self.switchInFlight == nil else { return }
        await self.fetchFlight.run { await self.loadAccounts() }
    }

    func switchAccount(to target: UserAccount) async throws {
        self.authService.cancelPendingGuestModeTransition()
        let identity = self.authService.accountIdentityGeneration
        guard self.authService.state.isLoggedIn, self.selection.loadedIdentity == identity,
              let account = self.accounts.first(where: { $0.id == target.id })
        else { throw CancellationError() }
        let token = UUID()
        let isCurrentSwitch = { self.switchInFlight == token && self.isCurrent(identity) }
        let interrupted = self.switchInFlight != nil || self.pinTask != nil
        self.switchInFlight = token
        self.fetchFlight.cancel()
        defer {
            if self.switchInFlight == token {
                self.switchInFlight = nil
            }
        }
        self.pinTask?.cancel()
        self.pinTask = nil
        self.navigator.cancel()
        await self.navigator.waitForCancellation()
        guard isCurrentSwitch() else { throw CancellationError() }
        let candidate = try await self.switchTarget(account, isCurrent: isCurrentSwitch)
        guard isCurrentSwitch() else { throw CancellationError() }
        guard let (target, source) = candidate else {
            self.switchInFlight = nil
            await self.authService.exitGuestMode(activeAccountID: account.id)
            return
        }
        try await self.performSwitch(to: target, via: source, interrupted: interrupted, isCurrentSwitch: isCurrentSwitch)
    }

    func prepareForReauthentication() async {
        await self.boundary?.drained()
        self.pinTask?.cancel()
        await self.pinTask?.value
        self.navigator.cancel()
        await self.navigator.waitForCancellation()
    }

    func waitForSessionPin() async {
        await self.pinTask?.value
    }

    private func isCurrent(_ identity: UInt64, account: UserAccount? = nil) -> Bool {
        identity == self.authService.accountIdentityGeneration && self.authService.state.isLoggedIn
            && (account == nil || (!Task.isCancelled && self.currentAccount?.id == account?.id))
    }

    private func canApplyFetch(_ identity: UInt64) -> Bool {
        !Task.isCancelled && self.isCurrent(identity) && self.authService.hasPersonalAccount && self.switchInFlight == nil
    }

    private func reset() {
        self.observedIdentity = self.authService.accountIdentityGeneration
        self.switchInFlight = nil
        self.fetchFlight.cancel()
        self.pinTask?.cancel()
        self.navigator.cancel()
        self.verifiedAccountId = nil
        self.selection.reset()
    }

    private func loadAccounts() async {
        let identity = self.authService.accountIdentityGeneration
        await self.navigator.waitForCancellation()
        guard self.canApplyFetch(identity) else { return }
        self.logger.info("AccountService: Fetching accounts list")
        do {
            let response = try await self.ytMusicClient.fetchAccountsList()
            guard self.canApplyFetch(identity) else { return }
            await self.apply(response, identity: identity)
        } catch is CancellationError {
            return
        } catch {
            guard self.canApplyFetch(identity) else { return }
            self.logger.error("AccountService: Failed to fetch accounts: \(error.localizedDescription)")
            self.failure = AccountFailure(error: error, isFetch: true)
            self.selection.markFailed()
        }
    }

    private func validateAccounts(_ response: AccountsListResponse) -> Bool {
        guard response.accounts.isEmpty else { return true }
        self.authService.sessionExpired()
        return false
    }

    private func apply(_ response: AccountsListResponse, identity: UInt64) async {
        guard self.validateAccounts(response) else { return }
        let sapisid = self.authService.state.sapisid
        let next = self.selection.preferredAccount(in: response, verifiedID: self.verifiedAccountId)
        if self.selection.requiresBoundary(for: response, sapisid: sapisid, next: next) {
            await self.boundary?.drained()
            guard self.canApplyFetch(identity) else { return }
        }
        let previousScope = self.currentAccountScopeID
        let ownerChanged = self.selection.load(response, identity: identity, sapisid: sapisid)
        self.selection.select(next, isGuest: self.authService.isGuestModeEnabled, persists: false)
        let changedScope = previousScope != nil && self.currentAccountScopeID != previousScope
        let differentSelection = (response.selectedAccount?.id ?? self.verifiedAccountId) != next?.id
        let source: VerificationSource = ownerChanged ? .identityChange : .restoration
        if ownerChanged || changedScope || differentSelection {
            self.markIdentityVerified(nil, via: source)
        }
        self.logger.info("AccountService: Fetched \(response.accounts.count) accounts (brandId=\(next?.brandId ?? "primary"))")
        if let next, self.verifiedAccountId != next.id, self.navigator.isEnabled {
            self.pinTask?.cancel()
            self.pinTask = Task { await self.pinSession(to: next, identity: identity, via: source) }
        }
    }

    private func pinSession(to account: UserAccount, identity: UInt64, via source: VerificationSource) async {
        guard self.isCurrent(identity, account: account) else { return }
        guard let signinURL = account.signinURL else {
            if account.isPrimary {
                self.useBrowserSession(for: account, via: source)
            } else {
                await self.fallBackToPrimary(from: account, error: SessionSwitchError.identityNotApplied(expectedBrandId: account.brandId), identity: identity, via: source)
            }
            return
        }
        await self.boundary?.drained()
        guard self.isCurrent(identity, account: account) else { return }
        do {
            try await self.navigator.navigate(to: signinURL, brandId: account.brandId)
            guard self.isCurrent(identity, account: account) else { return }
            self.logger.info("AccountService: Restored session identity for \(account.name)")
            self.markIdentityVerified(account.id, via: source)
        } catch {
            guard self.isCurrent(identity, account: account) else { return }
            await self.fallBackToPrimary(from: account, error: error, identity: identity, via: source)
        }
    }
}

private extension AccountService {
    func fallBackToPrimary(from account: UserAccount, error: any Error, identity: UInt64, via source: VerificationSource) async {
        self.logger.error("AccountService: Could not restore session identity: \(error.localizedDescription)")
        self.failure = AccountFailure(error: error, isFetch: false)
        guard let fallback = self.accounts.first(where: \.isPrimary) ?? self.accounts.first,
              fallback.isPrimary || fallback.id != account.id
        else { return }
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        await self.boundary?.drain()
        guard self.isCurrent(identity, account: account) else { return }
        let verified = fallback.id == account.id ? false : await self.navigator.attempt(fallback)
        guard self.isCurrent(identity, account: account) else { return }
        self.ytMusicClient.resetSessionStateForAccountSwitch()
        if verified {
            self.selection.select(fallback, isGuest: self.authService.isGuestModeEnabled, persists: true)
            self.markIdentityVerified(fallback.id, via: source)
            return
        }
        if fallback.isPrimary, account.signinURL != nil || fallback.signinURL != nil {
            await self.refreshAfterFailedPin(from: account, fallback: fallback, identity: identity, via: source)
            return
        }
        self.selection.select(fallback, isGuest: self.authService.isGuestModeEnabled, persists: fallback.isPrimary && fallback.isSelected)
        self.useBrowserSession(for: fallback.isPrimary ? fallback : nil, via: source)
    }

    func refreshAfterFailedPin(from account: UserAccount, fallback: UserAccount, identity: UInt64, via source: VerificationSource) async {
        let response = try? await self.ytMusicClient.fetchAccountsList()
        guard self.isCurrent(identity, account: account) else { return }
        guard let response else {
            self.selection.select(fallback, isGuest: self.authService.isGuestModeEnabled, persists: false)
            self.markIdentityVerified(nil, via: source)
            return
        }
        guard self.validateAccounts(response) else { return }
        let preferred = self.selection.preferredAccount(in: response)
        let primary = response.accounts.first(where: \.isPrimary)
        let target = preferred?.isSelected == true ? preferred : primary ?? preferred
        let ownerChanged = self.selection.load(response, identity: identity, sapisid: self.authService.state.sapisid)
        let recovery: VerificationSource = ownerChanged ? .identityChange : source
        if ownerChanged {
            self.markIdentityVerified(nil, via: recovery)
        }
        self.selection.select(target, isGuest: self.authService.isGuestModeEnabled, persists: primary?.isSelected == true)
        guard let target, !target.isPrimary, target.isSelected else {
            self.useBrowserSession(for: primary, via: recovery)
            return
        }
        let verified = await self.navigator.attempt(target)
        guard self.isCurrent(identity, account: target) else { return }
        self.ytMusicClient.resetSessionStateForAccountSwitch()
        self.markIdentityVerified(verified ? target.id : nil, via: recovery)
    }

    func useBrowserSession(for account: UserAccount?, via source: VerificationSource) {
        if self.verifiedAccountId != nil || account?.isSelected != true {
            self.markIdentityVerified(nil, via: source)
        }
        if account?.isSelected == true, self.authService.hasPersonalAccount {
            self.onBrowserSessionReady?(source)
        }
    }

    func switchTarget(_ account: UserAccount, isCurrent: () -> Bool) async throws -> (UserAccount, VerificationSource)? {
        guard account.id == self.currentAccount?.id else { return (account, .identityChange) }
        guard self.verifiedAccountId != account.id else { return nil }
        let scope = self.currentAccountScopeID
        let needsRefresh = account.isPrimary || account.signinURL == nil
        let refreshed = needsRefresh ? try await self.refreshSelection(account, isCurrent: isCurrent) : account
        guard isCurrent(), let candidate = refreshed else { return nil }
        let sameProfile = candidate.isSelected && scope == self.currentAccountScopeID && self.authService.hasPersonalAccount
        let source: VerificationSource = sameProfile ? .restoration : .identityChange
        if candidate.isPrimary, candidate.signinURL == nil {
            if candidate.isSelected {
                self.selection.select(candidate, isGuest: self.authService.isGuestModeEnabled, persists: true)
            }
            self.useBrowserSession(for: candidate, via: source)
        }
        guard self.navigator.isEnabled, candidate.signinURL != nil else { return nil }
        return (candidate, source)
    }

    func refreshSelection(_ account: UserAccount, isCurrent: () -> Bool) async throws -> UserAccount? {
        guard let response = try? await self.ytMusicClient.fetchAccountsList(allowGuestMode: self.authService.isGuestModeEnabled) else { return nil }
        guard isCurrent() else { throw CancellationError() }
        guard self.validateAccounts(response), let candidate = response.accounts.first(where: { $0.id == account.id }) else { return nil }
        let sapisid = self.authService.state.sapisid
        if self.selection.requiresBoundary(for: response, sapisid: sapisid, next: candidate) {
            await self.boundary?.drained()
            guard isCurrent() else { throw CancellationError() }
            self.markIdentityVerified(nil)
            self.selection.load(response, identity: self.authService.accountIdentityGeneration, sapisid: sapisid)
            self.selection.select(candidate, isGuest: self.authService.isGuestModeEnabled, persists: false)
        }
        return candidate
    }

    func performSwitch(to account: UserAccount, via source: VerificationSource, interrupted: Bool, isCurrentSwitch: () -> Bool) async throws {
        let exitsGuestMode = self.authService.isGuestModeEnabled
        self.logger.info("AccountService: Switching to account: \(account.name)")
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        await self.boundary?.drain()
        guard isCurrentSwitch() else { throw CancellationError() }
        do {
            if self.navigator.isEnabled, account.signinURL != nil {
                self.markIdentityVerified(nil, via: source)
            }
            let confirmation = PrimaryAccountConfirmation(owner: self.selection.ownerAliasID, client: self.ytMusicClient, allowGuest: exitsGuestMode)
            try await self.navigator.switchIdentity(to: account, confirmation: confirmation)
            guard isCurrentSwitch(), self.accounts.contains(where: { $0.id == account.id }) else { throw CancellationError() }
            self.ytMusicClient.resetSessionStateForAccountSwitch()
            self.selection.select(account, isGuest: self.authService.isGuestModeEnabled, persists: true)
            self.markIdentityVerified(account.id, via: source)
            if exitsGuestMode {
                await self.authService.exitGuestMode(activeAccountID: account.id)
            }
        } catch {
            guard isCurrentSwitch() else { throw CancellationError() }
            await self.recoverFailedSwitch(error, via: source, navigated: account.signinURL != nil || interrupted, isCurrent: isCurrentSwitch)
            guard isCurrentSwitch() else { throw CancellationError() }
            throw error
        }
    }

    func recoverFailedSwitch(_ error: any Error, via source: VerificationSource, navigated: Bool, isCurrent: () -> Bool) async {
        self.logger.error("AccountService: Failed to switch account: \(error.localizedDescription)")
        let navigated = navigated && self.navigator.isEnabled
        let scope = self.currentAccountScopeID
        let refreshed: UserAccount? = if navigated, let previous = self.currentAccount {
            try? await self.refreshSelection(previous, isCurrent: isCurrent)
        } else {
            nil
        }
        guard isCurrent() else { return }
        if let refreshed {
            let recovery = scope == self.currentAccountScopeID ? source : .identityChange
            let verified = await self.navigator.attempt(refreshed)
            guard isCurrent() else { return }
            if verified {
                self.markIdentityVerified(refreshed.id, via: recovery)
            } else if refreshed.isPrimary, refreshed.signinURL == nil {
                self.useBrowserSession(for: refreshed, via: recovery)
            }
        }
        self.selection.select(refreshed ?? self.currentAccount, isGuest: self.authService.isGuestModeEnabled, persists: false)
        self.failure = AccountFailure(error: error, isFetch: false)
        if navigated {
            Task { await self.fetchAccounts() }
        }
    }

    func markIdentityVerified(_ accountID: String?, via source: VerificationSource = .identityChange) {
        self.verifiedAccountId = accountID
        self.verifiedIdentitySequence = Int.random(in: 1 ... .max)
        if let accountID {
            guard self.authService.hasPersonalAccount else { return }
            self.onIdentityVerified?(accountID, source)
        } else {
            self.onVerificationLost?(source)
        }
    }
}
