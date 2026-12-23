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
        self.youtubeClient = UITestConfig.isUITestMode ? MockUITestYouTubeClient() : YouTubeClient(authService: self.auth, askFeatureEnabled: true)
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
        self.player.transport.resolveAudio = { videoID, low in try await realClient.audioStream(videoID: videoID, low: low) }
        self.player.transport.reportPlay = { [weak accounts, auth = self.auth] videoID in
            let principal = auth.principal
            guard principal != .nobody else { return nil }
            await accounts?.waitForSessionPin()
            guard principal == auth.principal else { return nil }
            do {
                return try await realClient.playReport(videoID: videoID)
            } catch {
                DiagnosticsLogger.player.error("Native play was not reported: \(String(describing: type(of: error)), privacy: .public)")
                return nil
            }
        }
        mockClient?.activeBrandIDProvider = { [auth = self.auth] in auth.principal.channel?.brandID }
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
        let boundary = AccountBoundary(
            willBegin: { LibraryMutationActions.beginAccountBoundary() },
            didEnd: { LibraryMutationActions.endAccountBoundary() },
            drain: { await LibraryMutationActions.awaitAccountBoundaryDrain() }
        )
        self.auth.boundary = boundary
        self.accounts.boundary = boundary
        self.scrobbling.restoreAuthState()
        self.scrobbling.startMonitoring()
    }

    static func bindPlayback(auth: AuthService, accounts: AccountService, player: PlayerService, youtubePlayer: YouTubePlayerService) {
        player.setAuthService(auth)
        youtubePlayer.playbackSession = player.session
        accounts.playbackEvents.onLoginEnded = { [weak player] in player?.session.loginEnded() }
        accounts.playbackEvents.onOwnerIdentified = { [weak player, weak youtubePlayer] ownerID in
            guard player?.session.claim(for: ownerID) == false else { return }
            youtubePlayer?.watchRequest = nil
            youtubePlayer?.stop()
        }
        accounts.playbackEvents.onBrowserIdentityChange = { [weak player, weak youtubePlayer] identity, continuity in
            guard let player else { return }
            switch identity {
            case .unconfirmed: Self.leaveAccount(player: player, youtubePlayer: youtubePlayer, continuity: continuity)
            case .reported, .verified: Self.enterAccount(identity, player: player, youtubePlayer: youtubePlayer, continuity: continuity)
            }
        }
        auth.onSessionChange = { [weak player, weak youtubePlayer] change in
            switch change {
            case .signedOut: player?.session.clearPlaybackForSignOut()
            case .enteredGuestMode: player?.session.clearPlaybackForGuestStartup()
            case .needsLoginCleanup:
                player?.session.reloadCurrentTrackForAuthDataStoreChange()
                if SettingsManager.shared.appExperience.includesVideo {
                    youtubePlayer?.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: true)
                }
                return
            }
            youtubePlayer?.watchRequest = nil
            youtubePlayer?.stop()
        }
    }

    private static func leaveAccount(player: PlayerService, youtubePlayer: YouTubePlayerService?, continuity: AccountPlaybackEvents.Continuity) {
        player.session.discardAccountAudio()
        if continuity == .interrupted {
            player.session.invalidateQueueWork()
            youtubePlayer?.beginIntent()
        }
        if SettingsManager.shared.appExperience.includesVideo, let youtubePlayer, !youtubePlayer.usesCookieFreeDataStore,
           player.session.usesCookieFreeDataStore, player.authService?.isGuestModeEnabled == false
        {
            youtubePlayer.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: true, preservingIntent: true)
        }
    }

    private static func enterAccount(
        _ identity: BrowserIdentity, player: PlayerService, youtubePlayer: YouTubePlayerService?, continuity: AccountPlaybackEvents.Continuity
    ) {
        if identity == .verified {
            player.session.reloadCurrentTrackForIdentitySwitch(confirmingProfile: continuity == .continues)
        } else {
            guard player.session.usesCookieFreeDataStore else { return }
            player.session.reloadCurrentTrackForAuthDataStoreChange(confirmingProfile: continuity == .continues)
            guard youtubePlayer?.usesCookieFreeDataStore == true else { return }
        }
        guard SettingsManager.shared.appExperience.includesVideo, let youtubePlayer, youtubePlayer.currentVideo != nil else { return }
        youtubePlayer.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: false, preservingIntent: continuity == .continues)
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
