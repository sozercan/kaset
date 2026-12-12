import SwiftUI

struct SessionLifecycle: ViewModifier {
    let model: MainWindowModel
    @State private var settings = SettingsManager.shared
    @State private var guestRefresh: Task<Void, Never>?

    private var services: AppServices {
        self.model.services
    }

    private var auth: AuthService {
        self.services.auth
    }

    private var accounts: AccountService {
        self.services.accounts
    }

    private var player: PlayerService {
        self.services.player
    }

    private var likes: SongLikeStatusManager {
        SongLikeStatusManager.shared
    }

    func body(content: Content) -> some View {
        content
            .modifier(LibrarySync(model: self.model))
            .onChange(of: self.auth.state) { self.authStateChanged(from: $0, to: $1) }
            .onChange(of: self.auth.isGuestModeEnabled) { self.guestModeChanged(enabled: $1) }
            .onChange(of: self.auth.needsReauth) { _, needsReauth in
                if needsReauth {
                    self.model.sheet = .login
                }
            }
            .onChange(of: self.auth.loginCleanupRequired) { _, required in
                if required {
                    self.reloadPlayback(cookieFree: true)
                }
            }
            .onChange(of: self.accounts.currentAccountScopeID) { self.accountScopeChanged(from: $0, to: $1) }
            .onChange(of: self.accounts.verifiedIdentitySequence) { self.identityVerified() }
            .onChange(of: self.settings.appExperience) { old, new in
                if !old.includesMusic, new.includesMusic {
                    self.loadPersonalCollections(expectedScope: self.accounts.currentAccountScopeID)
                }
            }
    }

    private func authStateChanged(from old: AuthService.State, to new: AuthService.State) {
        self.accounts.authenticationIdentityDidChange()
        switch new {
        case .initializing:
            break
        case .loggingIn:
            self.model.sheet = .login
        case .loggedOut:
            self.signedOut(from: old)
        case .loggedIn:
            self.signedIn(from: old)
        }
    }

    private func signedOut(from old: AuthService.State) {
        self.model.hasRenderedAuthenticatedContent = false
        let isReauth = self.auth.needsReauth
        let crossedSignOut = old.isLoggedIn && !isReauth
        if crossedSignOut {
            self.player.session.clearPlaybackForSignOut()
            self.services.youtubePlayer.stop()
        }
        let refreshesGuestContent = crossedSignOut || old.isInitializing || isReauth
        if refreshesGuestContent {
            self.resetContent(accountId: nil)
            self.services.podcasts.reset()
        }
        if !isReauth {
            self.model.normalizeGuestSelections()
            self.accounts.clearAccounts()
        }
        if refreshesGuestContent {
            self.refreshGuestContent()
        }
    }

    private func signedIn(from old: AuthService.State) {
        self.guestRefresh?.cancel()
        let refreshes = old == .loggingIn || old == .loggedOut
        if refreshes {
            self.resetContent(accountId: self.accounts.currentAccount?.id)
            self.reloadPlayback(cookieFree: false)
        }
        if case .login = self.model.sheet {
            self.model.sheet = nil
        }
        if self.model.sheet == nil {
            Task { await self.model.presentWhatsNew() }
        }
        guard refreshes else { return }
        let identity = self.auth.accountIdentityGeneration
        Task {
            guard await self.waitForAccountResolution(identity: identity) else { return }
            await self.refreshSignedInContent()
        }
    }

    private func guestModeChanged(enabled: Bool) {
        guard self.auth.state.isLoggedIn else { return }
        self.guestRefresh?.cancel()
        self.services.podcasts.reset()
        if enabled {
            self.resetContent(accountId: nil)
            self.player.session.clearPlaybackForGuestStartup()
            self.services.youtubePlayer.stop()
            self.model.normalizeGuestSelections()
            self.refreshGuestContent()
        } else {
            self.resetContent(accountId: self.accounts.currentAccount?.id)
            self.reloadPlayback(cookieFree: false)
            Task {
                await self.accounts.fetchAccounts()
                await self.refreshSignedInContent()
            }
        }
    }

    private func accountScopeChanged(from old: String?, to new: String?) {
        let account = self.accounts.currentAccount
        let isInitialResolution = old == nil && new != nil && !self.model.hasRenderedAuthenticatedContent
        if !isInitialResolution {
            self.services.client.resetSessionStateForAccountSwitch()
            self.services.youtubeClient.resetSessionStateForAccountSwitch()
            self.likes.clearCache()
            LibraryMutationActions.cancelAllPendingLibraryMutations()
            if !self.settings.appExperience.includesMusic {
                self.player.session.clearPlaybackForSignOut()
                self.player.session.preservesSavedSessionWhileDisabled = true
                self.model.rebuildPages(accountId: account?.id)
            }
        }
        self.model.pages.library.activateAccountScope(new, isPrimary: account?.isPrimary == true)
        self.player.library.resetTrackStatus()
        self.model.pages.search.clear()
        self.model.activatePodcasts(for: account?.id)
        if isInitialResolution {
            self.loadPersonalCollections(expectedScope: new)
        } else {
            self.refreshAfterAccountSwitch(hasAccount: account != nil)
        }
    }

    private func refreshAfterAccountSwitch(hasAccount: Bool) {
        Task {
            APICache.shared.invalidateAll()
            URLCache.shared.removeAllCachedResponses()
            guard hasAccount else { return }
            self.model.pages.history.reset()
            self.model.youtube.resetForAccountChange()
            DiagnosticsLogger.auth.info("Account switched, refreshing content and current track metadata...")
            guard self.settings.appExperience.includesMusic else { return }
            let videoId = self.player.currentTrack?.videoId
            async let content: Void = self.model.pages.refreshAll(includingPodcasts: self.services.podcasts.availability != .unavailable)
            if let videoId {
                await self.player.library.fetchSongMetadata(videoId: videoId)
            }
            await content
        }
    }

    private func identityVerified() {
        guard let verifiedId = self.accounts.verifiedAccountId else { return }
        if self.settings.appExperience.includesMusic {
            self.player.session.reloadCurrentTrackForIdentitySwitch(invalidatesLikeSession: self.accounts.currentAccount?.id != verifiedId)
        }
        if self.settings.appExperience.includesVideo, self.services.youtubePlayer.currentVideo != nil {
            self.services.youtubePlayer.reloadCurrentVideoForIdentitySwitch()
        }
    }

    private func resetContent(accountId: String?) {
        self.services.client.resetSessionStateForAccountSwitch()
        self.services.youtubeClient.resetSessionStateForAccountSwitch()
        self.model.rebuildPages(accountId: accountId)
        self.model.youtube.resetForAccountChange()
    }

    private func reloadPlayback(cookieFree: Bool) {
        if self.settings.appExperience.includesMusic {
            self.player.session.reloadCurrentTrackForAuthDataStoreChange(usesCookieFreeDataStore: cookieFree)
        }
        if self.settings.appExperience.includesVideo {
            self.services.youtubePlayer.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: cookieFree)
        }
    }

    private func loadPersonalCollections(expectedScope: String?) {
        Task {
            guard self.settings.appExperience.includesMusic, self.auth.hasPersonalAccount,
                  self.accounts.currentAccountScopeID == expectedScope
            else { return }
            await self.model.pages.loadPersonalCollections()
        }
    }

    private func refreshSignedInContent() async {
        guard self.settings.appExperience.includesMusic else { return }
        await self.model.pages.refreshSignedIn()
    }

    private func refreshGuestContent() {
        self.guestRefresh?.cancel()
        self.guestRefresh = Task {
            if self.settings.appExperience.includesMusic {
                for feed in self.model.pages.publicFeeds {
                    await feed.refresh()
                }
                self.services.podcasts.activateAccount(nil)
                if self.services.podcasts.availability != .unavailable {
                    await self.model.pages.podcasts.refresh()
                }
            }
            if self.settings.appExperience.includesVideo {
                await self.model.youtube.refreshGuestContent()
            }
        }
    }

    private func waitForAccountResolution(identity: UInt64) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        do {
            try await Task.sleep(for: .milliseconds(500))
            while !self.accounts.didCompleteAccountResolution, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
            }
        } catch {
            return false
        }
        return self.auth.hasPersonalAccount && self.auth.accountIdentityGeneration == identity
    }
}

private struct LibrarySync: ViewModifier {
    let model: MainWindowModel
    @State private var settings = SettingsManager.shared

    private var services: AppServices {
        self.model.services
    }

    private var auth: AuthService {
        self.services.auth
    }

    private var accounts: AccountService {
        self.services.accounts
    }

    private var player: PlayerService {
        self.services.player
    }

    private var likes: SongLikeStatusManager {
        SongLikeStatusManager.shared
    }

    func body(content: Content) -> some View {
        content
            .task { NowPlayingManager.shared.configure(playerService: self.player) }
            .task(id: self.accounts.currentAccount?.id) { self.model.activatePodcasts(for: self.accounts.currentAccount?.id) }
            .task(id: self.podcastsProbeID) {
                guard self.podcastsProbeID != nil else { return }
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                await self.services.podcasts.probe(for: self.accounts.currentAccount?.id, using: self.services.client)
            }
            .onChange(of: self.likes.lastLikeEventBatch) { _, batch in
                guard let batch, batch.accountID == self.likes.activeAccountID, let videoId = self.player.currentTrack?.videoId,
                      let event = batch.events.last(where: { $0.videoId == videoId })
                else { return }
                self.player.currentTrackLikeStatus = event.status
            }
            .onChange(of: self.appIntentsLibrary, initial: true) { _, library in
                library.map(AppIntentsBridge.shared.updateLibrary)
            }
            .onChange(of: self.model.pages.library.currentAccountScope) { oldScope, _ in
                if oldScope != nil {
                    AppIntentsBridge.shared.updateLibrary(.empty)
                }
            }
            .onChange(of: self.services.podcasts.availability) { self.podcastsAvailabilityChanged(from: $0, to: $1) }
    }

    private var podcastsProbeID: String? {
        guard self.settings.appExperience.includesMusic, self.auth.hasPersonalAccount, self.accounts.didCompleteAccountResolution
        else { return nil }
        return "\(self.auth.accountIdentityGeneration):\(self.accounts.currentAccount?.id ?? "primary")"
    }

    private var appIntentsLibrary: AppIntentsLibrary? {
        guard !self.auth.state.isInitializing else { return nil }
        guard self.settings.appExperience.includesMusic, self.auth.hasPersonalAccount else { return .empty }
        return self.model.pages.appIntentsLibrary
    }

    private func podcastsAvailabilityChanged(from old: PodcastsAvailabilityService.Availability, to new: PodcastsAvailabilityService.Availability) {
        if new == .unavailable, self.model.musicRoute == .item(.podcasts) {
            self.model.musicRoute = .item(.home)
        }
        if old == .unavailable, new == .available {
            Task { await self.model.pages.podcasts.refresh() }
        }
    }
}
