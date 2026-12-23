import Foundation
import Observation

@MainActor
@Observable
@dynamicMemberLookup
final class AccountService {
    private struct Switch {
        let id = UUID()
        var changesChannel = false
    }

    let playbackEvents = AccountPlaybackEvents()
    private(set) var failure: AccountFailure?
    private var selection: AccountSelection {
        didSet { self.selection.publish(to: self.authService) }
    }

    private var switchInFlight: Switch?
    @ObservationIgnored private let fetchFlight = SingleFlight<Void>()
    @ObservationIgnored private let retry: RetrySchedule
    @ObservationIgnored private var pinTask: Task<Void, Never>?
    @ObservationIgnored private var observedIdentity: UInt64
    @ObservationIgnored var boundary: AccountBoundary?
    private let navigator: SessionNavigator
    private let ytMusicClient: any YTMusicClientProtocol
    private let authService: AuthService
    private let logger = DiagnosticsLogger.auth

    init(
        ytMusicClient: any YTMusicClientProtocol,
        authService: AuthService,
        webKitManager: (any WebKitManagerProtocol)? = nil,
        favoritesOwnerDefaults: UserDefaults? = nil,
        retry: RetrySchedule? = nil
    ) {
        self.ytMusicClient = ytMusicClient
        self.authService = authService
        self.navigator = SessionNavigator(webKitManager: webKitManager)
        self.retry = retry ?? RetrySchedule()
        self.observedIdentity = authService.accountIdentityGeneration
        let isTesting = UITestConfig.isUITestMode || UITestConfig.isRunningUnitTests
        self.selection = AccountSelection(defaults: favoritesOwnerDefaults ?? (isTesting ? nil : .standard))
        authService.onPhaseChange = { [weak self] previous in self?.phaseChanged(from: previous) }
        authService.signOutPreparation = { [weak self] in await self?.prepareForReauthentication() }
    }

    subscript<Value>(dynamicMember keyPath: KeyPath<AccountSelection, Value>) -> Value {
        self.selection[keyPath: keyPath]
    }

    var verifiedAccountId: String? {
        self.browserIdentity == .verified ? self.currentAccount?.id : nil
    }

    var isLoading: Bool {
        self.switchInFlight != nil || self.fetchFlight.isRunning
    }

    func clearError() {
        self.failure = nil
    }

    func fetchAccounts() async {
        await self.fetchAccounts(reportsFailure: true)
    }

    private func fetchAccounts(reportsFailure: Bool) async {
        guard self.authService.hasPersonalAccount, self.switchInFlight == nil else { return }
        await self.fetchFlight.run { await self.loadAccounts(reportsFailure: reportsFailure) }
    }

    func switchAccount(to target: UserAccount) async throws {
        self.authService.cancelPendingGuestModeTransition()
        let identity = self.authService.accountIdentityGeneration
        guard self.authService.state.isLoggedIn, self.selection.loadedIdentity == identity,
              let account = self.accounts.first(where: { $0.id == target.id })
        else { throw CancellationError() }
        let current = Switch()
        let isCurrentSwitch = { self.switchInFlight?.id == current.id && self.isCurrent(identity) }
        let interrupted = self.switchInFlight != nil || self.pinTask != nil
        self.switchInFlight = current
        self.fetchFlight.cancel()
        defer {
            if self.switchInFlight?.id == current.id {
                self.switchInFlight = nil
            }
        }
        self.pinTask?.cancel()
        self.pinTask = nil
        await self.navigator.stop()
        guard isCurrentSwitch() else { throw CancellationError() }
        let candidate = try await self.switchTarget(account, isCurrent: isCurrentSwitch)
        guard isCurrentSwitch() else { throw CancellationError() }
        guard let candidate else {
            self.switchInFlight = nil
            await self.authService.exitGuestMode()
            return
        }
        try await self.performSwitch(to: candidate, interrupted: interrupted, isCurrentSwitch: isCurrentSwitch)
    }

    func prepareForReauthentication() async {
        await self.boundary?.drained()
        self.pinTask?.cancel()
        await self.pinTask?.value
        await self.navigator.stop()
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

    private func loadAccounts(reportsFailure: Bool) async {
        let identity = self.authService.accountIdentityGeneration
        await self.navigator.waitForCancellation()
        guard self.canApplyFetch(identity) else { return }
        do {
            let response = try await self.ytMusicClient.fetchAccountsList()
            guard self.canApplyFetch(identity) else { return }
            await self.apply(response, identity: identity)
        } catch is CancellationError {
            return
        } catch {
            guard self.canApplyFetch(identity) else { return }
            self.logger.error("AccountService: Failed to fetch accounts: \(error.localizedDescription)")
            if reportsFailure {
                self.failure = AccountFailure(error: error, isFetch: true)
            }
            self.selection.markFailed()
            guard self.accountResolutionFailed else { return }
            self.retry.schedule { [weak self] in await self?.fetchAccounts(reportsFailure: false) }
        }
    }

    private func validateAccounts(_ response: AccountsListResponse) -> Bool {
        guard response.accounts.isEmpty else { return true }
        self.authService.sessionExpired()
        return false
    }

    private func apply(_ response: AccountsListResponse, identity: UInt64) async {
        guard self.validateAccounts(response) else { return }
        let verified = self.verifiedAccountId
        let next = self.selection.preferredAccount(in: response, verifiedID: verified)
        if self.selection.requiresBoundary(for: response, sapisid: self.authService.state.sapisid, next: next) {
            await self.boundary?.drained()
            guard self.canApplyFetch(identity) else { return }
        }
        self.retry.reset()
        if self.load(response, identity: identity, selecting: next) || (response.selectedAccount?.id ?? verified) != next?.id {
            self.settle(.unconfirmed)
        }
        if let next, self.verifiedAccountId != next.id, self.navigator.isEnabled {
            self.pinTask?.cancel()
            self.pinTask = Task { await self.pinSession(to: next, identity: identity) }
        }
    }

    private func pinSession(to account: UserAccount, identity: UInt64) async {
        guard self.isCurrent(identity, account: account) else { return }
        guard let signinURL = account.signinURL else {
            if account.isPrimary {
                self.useBrowserSession(for: account)
            } else {
                await self.fallBackToPrimary(from: account, error: SessionSwitchError.identityNotApplied(expectedBrandId: account.brandId), identity: identity)
            }
            return
        }
        await self.boundary?.drained()
        guard self.isCurrent(identity, account: account) else { return }
        do {
            try await self.navigator.navigate(to: signinURL, brandId: account.brandId)
            guard self.isCurrent(identity, account: account) else { return }
            self.logger.info("AccountService: Restored the session identity")
            self.settle(.verified)
        } catch {
            guard self.isCurrent(identity, account: account) else { return }
            await self.fallBackToPrimary(from: account, error: error, identity: identity)
        }
    }
}

private extension AccountService {
    func phaseChanged(from previous: AuthPhase) {
        if self.authService.state == .loggedOut, !self.authService.needsReauth {
            AccountSelection.forgetSavedAccount()
        }
        let identityChanged = self.observedIdentity != self.authService.accountIdentityGeneration
        if identityChanged {
            self.reset()
        }
        self.selection.publish(to: self.authService)
        if identityChanged, previous.sapisid != nil {
            self.playbackEvents.onLoginEnded?()
        }
        if self.authService.hasPersonalAccount {
            guard identityChanged || !previous.hasPersonalAccount else { return }
            self.resume(fetching: previous != .initializing)
        } else if previous.hasPersonalAccount || (identityChanged && previous.isGuestModeEnabled && self.authService.needsReauth) {
            self.leave()
        }
    }

    func resume(fetching: Bool) {
        if let ownerID = self.selection.ownerID(signedInWith: self.authService.sapisid) {
            self.playbackEvents.onOwnerIdentified?(ownerID)
        }
        self.announce(self.browserIdentity)
        if fetching, self.browserIdentity != .verified {
            Task { await self.fetchAccounts() }
        }
    }

    func leave() {
        if self.browserIdentity == .reported {
            self.selection.browserIdentity = .unconfirmed
        }
        self.announce(.unconfirmed)
    }

    func reset() {
        self.observedIdentity = self.authService.accountIdentityGeneration
        self.switchInFlight = nil
        self.fetchFlight.cancel()
        self.retry.reset()
        self.pinTask?.cancel()
        self.navigator.cancel()
        self.selection.reset()
    }

    func settle(_ identity: BrowserIdentity) {
        self.selection.browserIdentity = identity
        self.announce(identity)
    }

    func announce(_ identity: BrowserIdentity) {
        guard identity == .unconfirmed || self.authService.hasPersonalAccount else { return }
        self.playbackEvents.browserIdentityChanged(
            to: identity, for: self.authService.principal, changesChannel: self.switchInFlight?.changesChannel == true
        )
    }

    func load(_ response: AccountsListResponse, identity: UInt64, selecting account: UserAccount?) -> Bool {
        let previousScope = self.currentAccountScopeID
        self.selection.load(response, identity: identity, sapisid: self.authService.state.sapisid, selecting: account)
        self.playbackEvents.onOwnerIdentified?(self.selection.ownerID)
        return previousScope != nil && previousScope != self.currentAccountScopeID
    }

    func fallBackToPrimary(from account: UserAccount, error: any Error, identity: UInt64) async {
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
            self.selection.select(fallback, persists: true)
            self.settle(.verified)
            return
        }
        if fallback.isPrimary, account.signinURL != nil || fallback.signinURL != nil {
            await self.refreshAfterFailedPin(from: account, fallback: fallback, identity: identity)
            return
        }
        self.selection.select(fallback, persists: fallback.isPrimary && fallback.isSelected)
        self.useBrowserSession(for: fallback.isPrimary ? fallback : nil)
    }

    func refreshAfterFailedPin(from account: UserAccount, fallback: UserAccount, identity: UInt64) async {
        let response = try? await self.ytMusicClient.fetchAccountsList()
        guard self.isCurrent(identity, account: account) else { return }
        guard let response else {
            self.selection.select(fallback, persists: false)
            self.settle(.unconfirmed)
            return
        }
        guard self.validateAccounts(response) else { return }
        let primary = response.accounts.first(where: \.isPrimary)
        let target = self.selection.fallbackAccount(in: response)
        if self.load(response, identity: identity, selecting: target) {
            self.settle(.unconfirmed)
        }
        self.selection.select(target, persists: primary?.isSelected == true)
        guard let target, !target.isPrimary, target.isSelected else {
            self.useBrowserSession(for: primary)
            return
        }
        let verified = await self.navigator.attempt(target)
        guard self.isCurrent(identity, account: target) else { return }
        self.ytMusicClient.resetSessionStateForAccountSwitch()
        self.settle(verified ? .verified : .unconfirmed)
    }

    func useBrowserSession(for account: UserAccount?) {
        if self.browserIdentity == .verified || account?.isSelected != true {
            self.settle(.unconfirmed)
        }
        if account?.isSelected == true, self.authService.hasPersonalAccount {
            self.settle(.reported)
        }
    }

    func switchTarget(_ account: UserAccount, isCurrent: () -> Bool) async throws -> UserAccount? {
        guard account.id == self.currentAccount?.id else {
            self.switchInFlight?.changesChannel = true
            return account
        }
        guard self.verifiedAccountId != account.id else { return nil }
        let scope = self.currentAccountScopeID
        let needsRefresh = account.isPrimary || account.signinURL == nil
        let refreshed = needsRefresh ? try await self.refreshSelection(account, isCurrent: isCurrent) : account
        guard isCurrent(), let candidate = refreshed else { return nil }
        self.switchInFlight?.changesChannel = !candidate.isSelected || scope != self.currentAccountScopeID || !self.authService.hasPersonalAccount
        if candidate.isPrimary, candidate.signinURL == nil {
            if candidate.isSelected {
                self.selection.select(candidate, persists: true)
            }
            self.useBrowserSession(for: candidate)
        }
        return self.navigator.isEnabled && candidate.signinURL != nil ? candidate : nil
    }

    func refreshSelection(_ account: UserAccount, isCurrent: () -> Bool) async throws -> UserAccount? {
        guard let response = try? await self.ytMusicClient.fetchAccountsList(allowGuestMode: self.authService.isGuestModeEnabled) else { return nil }
        guard isCurrent() else { throw CancellationError() }
        guard self.validateAccounts(response), let candidate = response.accounts.first(where: { $0.id == account.id }) else { return nil }
        if self.selection.requiresBoundary(for: response, sapisid: self.authService.state.sapisid, next: candidate) {
            await self.boundary?.drained()
            guard isCurrent() else { throw CancellationError() }
            _ = self.load(response, identity: self.authService.accountIdentityGeneration, selecting: candidate)
            self.settle(.unconfirmed)
        }
        return candidate
    }

    func performSwitch(to account: UserAccount, interrupted: Bool, isCurrentSwitch: () -> Bool) async throws {
        self.logger.info("AccountService: Switching account")
        self.boundary?.willBegin()
        defer { self.boundary?.didEnd() }
        await self.boundary?.drain()
        guard isCurrentSwitch() else { throw CancellationError() }
        do {
            if self.navigator.isEnabled, account.signinURL != nil {
                self.settle(.unconfirmed)
            }
            try await self.navigator.switchIdentity(to: account)
            guard isCurrentSwitch(), self.accounts.contains(where: { $0.id == account.id }) else { throw CancellationError() }
            self.ytMusicClient.resetSessionStateForAccountSwitch()
            self.selection.select(account, persists: true)
            self.settle(.verified)
            await self.authService.exitGuestMode()
        } catch {
            guard isCurrentSwitch() else { throw CancellationError() }
            await self.recoverFailedSwitch(error, navigated: self.navigator.isEnabled && (account.signinURL != nil || interrupted), isCurrent: isCurrentSwitch)
            guard isCurrentSwitch() else { throw CancellationError() }
            throw error
        }
    }

    func recoverFailedSwitch(_ error: any Error, navigated: Bool, isCurrent: () -> Bool) async {
        self.logger.error("AccountService: Failed to switch account: \(error.localizedDescription)")
        let refreshed: UserAccount? = if navigated, let previous = self.currentAccount {
            try? await self.refreshSelection(previous, isCurrent: isCurrent)
        } else {
            nil
        }
        guard isCurrent() else { return }
        if let refreshed {
            let verified = await self.navigator.attempt(refreshed)
            guard isCurrent() else { return }
            if verified {
                self.settle(.verified)
            } else if refreshed.isPrimary, refreshed.signinURL == nil {
                self.useBrowserSession(for: refreshed)
            }
        }
        self.selection.select(refreshed ?? self.currentAccount, persists: false)
        self.failure = AccountFailure(error: error, isFetch: false)
        if navigated {
            Task { await self.fetchAccounts() }
        }
    }
}
