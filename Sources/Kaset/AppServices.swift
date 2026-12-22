import SwiftUI

@MainActor
struct AppServices {
    let auth = AuthService()
    let player = PlayerService()
    let client: any YTMusicClientProtocol
    let youtubeClient: any YouTubeClientProtocol
    let youtubePlayer = YouTubePlayerService(webKitManager: .shared)
    let arbiter: PlaybackArbiter
    let accounts: AccountService
    let scrobbling: ScrobblingCoordinator
    let tracklist: NowPlayingTracklistProvider
    let syncedLyrics: SyncedLyricsService
    let notifications: NotificationService
    let updater = UpdaterService()
    let podcasts = PodcastsAvailabilityService()

    init() {
        let realClient = YTMusicClient(authService: self.auth, webKitManager: .shared)
        let mockClient = UITestConfig.isUITestMode ? MockUITestYTMusicClient() : nil
        self.client = mockClient ?? realClient
        self.accounts = AccountService(ytMusicClient: self.client, authService: self.auth, webKitManager: WebKitManager.shared)
        self.youtubeClient = UITestConfig.isUITestMode ? MockUITestYouTubeClient() : Self.youtubeClient(self.auth, self.accounts)
        self.arbiter = PlaybackArbiter(playerService: self.player, youtubePlayerService: self.youtubePlayer)
        self.syncedLyrics = SyncedLyricsService(providers: [YTMusicSyncedProvider(client: self.client), LRCLibProvider()])
        self.notifications = NotificationService(playerService: self.player)
        let mixParser = MixTracklistParser(youTubeClient: self.youtubeClient)
        self.tracklist = NowPlayingTracklistProvider(parser: mixParser)
        self.scrobbling = ScrobblingCoordinator(
            playerService: self.player,
            services: [LastFMService(credentialStore: KeychainCredentialStore())],
            mixTracklistParser: mixParser
        )
        let accounts = self.accounts
        realClient.brandIdProvider = { [weak accounts] in accounts?.currentBrandId }
        realClient.accountScopeProvider = { [weak accounts] in accounts?.currentAccountScopeID }
        realClient.transport.accountVerified = { [weak accounts] in
            accounts?.currentAccount.map { $0.id == accounts?.verifiedAccountId } == true
        }
        self.player.transport.resolveAudio = { videoID, low in try await realClient.audioStream(videoID: videoID, low: low) }
        self.player.transport.reportPlay = { [weak accounts, auth = self.auth] videoID in
            let selected = { (auth.accountIdentityGeneration, accounts?.currentAccount?.id) }
            let started = selected()
            guard auth.hasPersonalAccount else { return nil }
            await accounts?.waitForSessionPin()
            guard auth.hasPersonalAccount, started == selected() else { return nil }
            do {
                return try await realClient.playReport(videoID: videoID)
            } catch {
                DiagnosticsLogger.player.error("Native play was not reported: \(String(describing: type(of: error)), privacy: .public)")
                return nil
            }
        }
        mockClient?.activeAccountIdProvider = { [weak accounts] in accounts?.currentAccount?.id }
        self.wire()
    }

    private func wire() {
        SingletonPlayerWebView.shared.bind(player: self.player, webKitManager: .shared)
        self.player.transport.nativeTransition = { SettingsManager.shared.nativeTransition }
        self.player.transport.nativeQuality = {
            guard !UITestConfig.isUITestMode else { return nil }
            return SettingsManager.shared.nativeAudioQuality(equalizerEnabled: EqualizerService.shared.settings.isEnabled)
        }
        self.player.setYTMusicClient(self.client)
        Self.bindPlayback(auth: self.auth, accounts: self.accounts, player: self.player, youtubePlayer: self.youtubePlayer)
        self.player.setNowPlayingTracklistProvider(self.tracklist)
        PlayerService.shared = self.player
        YouTubePlayerService.shared = self.youtubePlayer
        SongLikeStatusManager.shared.setClient(self.client)
        AppIntentsBridge.shared.configureForLaunch(playerService: self.player, client: self.client, authService: self.auth)
        self.youtubePlayer.youtubeClient = self.youtubeClient
        for target in [self.auth.setAccountBoundaryHandlers, self.accounts.setAccountBoundaryHandlers] {
            target(
                { LibraryMutationActions.beginAccountBoundary() },
                { LibraryMutationActions.endAccountBoundary() },
                { await LibraryMutationActions.awaitAccountBoundaryDrain() }
            )
        }
        self.scrobbling.restoreAuthState()
        self.scrobbling.startMonitoring()
    }

    static func bindPlayback(auth: AuthService, accounts: AccountService, player: PlayerService, youtubePlayer: YouTubePlayerService) {
        player.setAuthService(auth)
        youtubePlayer.playbackSession = player.session
        accounts.onVerificationLost = { [weak player, weak youtubePlayer] source in
            player?.session.discardAccountAudio()
            if source == .identityChange {
                player?.session.invalidateQueueWork()
                youtubePlayer?.beginIntent()
            }
            if SettingsManager.shared.appExperience.includesVideo, youtubePlayer?.usesCookieFreeDataStore == false,
               player?.session.usesCookieFreeDataStore == true, player?.authService?.isGuestModeEnabled == false
            {
                youtubePlayer?.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: true, preservingIntent: true)
            }
        }
        accounts.onBrowserSessionReady = { [weak player, weak youtubePlayer] source in
            guard let player, player.session.usesCookieFreeDataStore else { return }
            player.session.reloadCurrentTrackForAuthDataStoreChange(confirmingProfile: source == .restoration)
            guard SettingsManager.shared.appExperience.includesVideo, youtubePlayer?.usesCookieFreeDataStore == true else { return }
            youtubePlayer?.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: source == .restoration)
        }
        accounts.onIdentityVerified = { [weak accounts, weak player, weak youtubePlayer] verifiedID, source in
            player?.session.reloadCurrentTrackForIdentitySwitch(invalidatesLikeSession: accounts?.currentAccount?.id != verifiedID, confirmingProfile: source == .restoration)
            guard SettingsManager.shared.appExperience.includesVideo, let youtubePlayer, youtubePlayer.currentVideo != nil else { return }
            youtubePlayer.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: source == .restoration)
        }
        auth.onSessionChange = { [weak player, weak youtubePlayer] change in
            switch change {
            case .signedOut: player?.session.clearPlaybackForSignOut()
            case .enteredGuestMode: player?.session.clearPlaybackForGuestStartup()
            case let .dataStoreChanged(cookieFree):
                guard cookieFree || player?.session.usesCookieFreeDataStore == false else { return }
                player?.session.reloadCurrentTrackForAuthDataStoreChange()
                if SettingsManager.shared.appExperience.includesVideo {
                    youtubePlayer?.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: cookieFree)
                }
                return
            }
            youtubePlayer?.watchRequest = nil
            youtubePlayer?.stop()
        }
    }

    var routesToVideo: Bool {
        self.arbiter.routesMediaKeysToVideo
    }

    var isPlaying: Bool {
        self.routesToVideo ? self.youtubePlayer.isPlaying : self.player.isPlaying
    }

    var canPlayPause: Bool {
        self.routesToVideo || self.player.currentTrack != nil || self.player.pendingPlayVideoId != nil
    }

    var canSkip: Bool {
        self.routesToVideo || self.player.currentEpisode == nil
    }

    func playPause() {
        if self.routesToVideo {
            self.youtubePlayer.playPause()
        } else {
            Task { await self.player.playPause() }
        }
    }

    func skip(forward: Bool) {
        switch (self.routesToVideo, forward) {
        case (true, true): Task { await self.youtubePlayer.skipForward() }
        case (true, false): self.youtubePlayer.skipBackward()
        case (false, true): Task { await self.player.next() }
        case (false, false): Task { await self.player.previous() }
        }
    }

    func changeVolume(by delta: Double) {
        if !SettingsManager.shared.appExperience.includesMusic || self.routesToVideo {
            self.youtubePlayer.volume = min(1, max(0, self.youtubePlayer.volume + delta))
        } else {
            let volume = min(1, max(0, self.player.volume + delta))
            Task { await self.player.setVolume(volume) }
        }
    }

    func play(_ content: URLHandler.ParsedContent) {
        let settings = SettingsManager.shared
        switch content {
        case let .song(videoId):
            if settings.appSource == .video {
                self.youtubePlayer.prepareForSourceSwitch()
            }
            self.youtubePlayer.watchRequest = nil
            settings.appSource = .music
            let intent = self.player.beginMusicPlaybackIntent()
            Task { await self.player.playWithRadio(song: Song.placeholder(videoId: videoId), intent: intent) }
        case let .youtubeVideo(videoId, startAt):
            settings.appSource = .video
            let video = YouTubeVideo(videoId: videoId, title: String(localized: "YouTube video"))
            self.youtubePlayer.watchRequest = .init(video: video, startAt: startAt)
        case .playlist, .album, .artist:
            DiagnosticsLogger.app.info("URL scheme only supports song playback")
        }
    }

    private static func youtubeClient(_ auth: AuthService, _ accounts: AccountService) -> YouTubeClient {
        let client = YouTubeClient(authService: auth, webKitManager: .shared, askFeatureEnabled: true)
        client.brandIdProvider = { [weak accounts] in accounts?.currentBrandId }
        client.accountCacheIdentityProvider = { [weak accounts] in accounts?.currentAccount?.cacheIdentity }
        client.askAccountBindingProvider = { [weak accounts] in
            guard let accounts, let account = accounts.currentAccount, account.isPrimary,
                  accounts.verifiedAccountId == account.id, let scopeID = accounts.currentAccountScopeID
            else { return nil }
            return YouTubeAskAccountBinding(scopeID: scopeID)
        }
        return client
    }
}

extension View {
    func inject(_ services: AppServices) -> some View {
        self
            .environment(services.auth)
            .environment(WebKitManager.shared)
            .environment(services.player)
            .environment(services.youtubePlayer)
            .environment(services.accounts)
            .environment(services.scrobbling)
            .environment(services.tracklist)
            .environment(services.syncedLyrics)
            .environment(services.updater)
            .environment(services.podcasts)
            .environment(FavoritesManager.shared)
            .environment(SidebarPinnedItemsManager.shared)
            .environment(SongLikeStatusManager.shared)
            .environment(EqualizerService.shared)
    }
}
