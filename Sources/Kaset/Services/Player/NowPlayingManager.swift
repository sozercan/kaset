import AppKit
import MediaPlayer
import Observation

@MainActor
final class NowPlayingManager {
    enum NativeClaimPlaybackState: Equatable {
        case playing
        case paused

        var mediaPlayerPlaybackState: MPNowPlayingPlaybackState {
            self == .playing ? .playing : .paused
        }
    }

    enum NowPlayingClaim: Equatable {
        case handsOff
        case stateOnly(NativeClaimPlaybackState)
        case release
        case claim(title: String, artist: String, playbackState: NativeClaimPlaybackState, timeline: NowPlayingTimeline? = nil, artwork: NSImage? = nil)
    }

    enum NativeNowPlayingOwnership: Equatable {
        case none
        case stateOnly
        case claim
        case musicTimeline
    }

    struct ActiveVideoClaim: Equatable {
        let title: String
        let artist: String
        let playbackState: NativeClaimPlaybackState
    }

    static let shared = NowPlayingManager()
    static let defaultSkipInterval: TimeInterval = 15

    private var playerService: PlayerService?
    private weak var youtubePlayerService: YouTubePlayerService?
    private weak var playbackArbiter: PlaybackArbiter?
    private var ownership: NativeNowPlayingOwnership = .none
    private var lastPublication: (claim: NowPlayingClaim, time: ContinuousClock.Instant)?
    private var playbackObservation = UUID()
    private let settings = SettingsManager.shared
    private let artwork = NowPlayingArtwork()
    private let commands: AsyncStream<(RemoteMusicCommandPayload, Double)>
    private let ingress: AsyncStream<(RemoteMusicCommandPayload, Double)>.Continuation

    private init() {
        (self.commands, self.ingress) = AsyncStream.makeStream()
    }

    static func desiredClaim(state: MusicPlaybackState, hasTrack: Bool, activeVideo: ActiveVideoClaim?) -> NowPlayingClaim {
        if let activeVideo {
            return .claim(title: activeVideo.title, artist: activeVideo.artist, playbackState: activeVideo.playbackState)
        }
        switch state {
        case .playing: return .stateOnly(.playing)
        case .buffering, .loading: return .handsOff
        case .idle, .paused, .ended, .error: return hasTrack ? .stateOnly(.paused) : .release
        }
    }

    static func apply(
        _ claim: NowPlayingClaim,
        to center: any NowPlayingInfoPublishing,
        ownership: NativeNowPlayingOwnership
    ) -> NativeNowPlayingOwnership {
        switch (claim, ownership) {
        case (.handsOff, .none), (.release, .none):
            return .none
        case (.handsOff, .stateOnly):
            center.playbackState = .playing
            return .stateOnly
        case (.handsOff, .claim):
            guard center.hasNativeClaim else { return .none }
            center.playbackState = .playing
            return .claim
        case (.handsOff, .musicTimeline):
            guard center.hasNativeClaim else { return .none }
            center.clearNowPlayingInfo()
            center.playbackState = .playing
            return .stateOnly
        case let (.stateOnly(state), _):
            if center.hasNativeClaim {
                center.clearNowPlayingInfo()
            }
            center.playbackState = state.mediaPlayerPlaybackState
            return .stateOnly
        case (.release, .stateOnly):
            center.playbackState = .stopped
            return .none
        case (.release, .claim), (.release, .musicTimeline):
            guard center.hasNativeClaim else { return .none }
            center.playbackState = .stopped
            center.clearNowPlayingInfo()
            return .none
        case let (.claim(title, artist, state, timeline, artwork), _):
            center.publishNativeClaim(title: title, artist: artist, timeline: timeline, artwork: artwork)
            center.playbackState = state.mediaPlayerPlaybackState
            return timeline == nil ? .claim : .musicTimeline
        }
    }

    static func hasTransportTarget(player: PlayerService, routesToYouTubeVideo: Bool) -> Bool {
        routesToYouTubeVideo || !player.hasNoLoadedMusicPlayback || !player.queueEntries.isEmpty
    }

    func configure(playerService: PlayerService) {
        guard self.playerService == nil else { return }
        self.playerService = playerService
        self.setupRemoteCommands()
        self.observeSettings()
        self.observePlayback()
        Task { [commands] in
            for await (payload, issuedAt) in commands {
                Task { await self.handle(payload, issuedAt: issuedAt) }
            }
        }
    }

    func configureYouTubeRouting(youtubePlayerService: YouTubePlayerService, arbiter: PlaybackArbiter) {
        self.youtubePlayerService = youtubePlayerService
        self.playbackArbiter = arbiter
        self.observePlayback()
    }

    func receive(_ payload: RemoteMusicCommandPayload) {
        self.ingress.yield((payload, Date().timeIntervalSince1970 * 1000))
    }

    @discardableResult
    func handleAppIntentCommand(_ payload: RemoteMusicCommandPayload) -> Bool {
        guard let player = self.playerService, Self.hasTransportTarget(player: player, routesToYouTubeVideo: self.routesToVideo) else { return false }
        self.receive(payload)
        return true
    }

    private var routesToVideo: Bool {
        self.playbackArbiter?.routesMediaKeysToVideo == true
    }

    private var usesSkipStyle: Bool {
        self.settings.mediaControlStyle == .skipForwardBackward
    }

    private var activeVideoClaim: ActiveVideoClaim? {
        guard self.routesToVideo, let youtube = self.youtubePlayerService, let video = youtube.currentVideo else { return nil }
        let state: NativeClaimPlaybackState = youtube.isPlaying || youtube.isPlaybackLoading ? .playing : .paused
        return ActiveVideoClaim(title: video.title, artist: video.channelName ?? "", playbackState: state)
    }

    static func desiredClaim(for player: PlayerService, activeVideo: ActiveVideoClaim?, artwork: NSImage? = nil) -> NowPlayingClaim {
        if activeVideo == nil, player.nativeAudio != nil, let track = player.currentTrack {
            let timeline = NowPlayingTimeline(duration: player.duration, elapsed: player.progress, rate: player.isPlaying ? 1 : 0)
            return .claim(title: track.title, artist: track.artistsDisplay, playbackState: player.binding.wantsPlayback ? .playing : .paused, timeline: timeline, artwork: artwork)
        }
        return Self.desiredClaim(state: player.state, hasTrack: player.currentTrack != nil, activeVideo: activeVideo)
    }

    private func observePlayback() {
        guard let player = self.playerService else { return }
        let observation = UUID()
        self.playbackObservation = observation
        let claim = withObservationTracking {
            Self.desiredClaim(for: player, activeVideo: self.activeVideoClaim, artwork: self.artwork.image(for: player.currentTrack))
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playbackObservation == observation else { return }
                self.observePlayback()
            }
        }
        if player.nativeAudio != nil, let track = player.currentTrack {
            self.artwork.load(for: track)
        }
        let now = ContinuousClock.now
        if let lastPublication, claim.continuesPlayback(from: lastPublication.claim, after: now - lastPublication.time) {
            return
        }
        self.lastPublication = (claim, now)
        self.ownership = Self.apply(claim, to: MPNowPlayingInfoCenter.default(), ownership: self.ownership)
    }

    private func observeSettings() {
        withObservationTracking {
            let useNextPrev = self.settings.mediaControlStyle == .nextPreviousTrack
            SingletonPlayerWebView.shared.setMediaControlStyle(useNextPrev: useNextPrev)
            SingletonPlayerWebView.shared.setPlaybackAudioQuality(self.settings.playbackAudioQuality)
            MPRemoteCommandCenter.shared().skipForwardCommand.isEnabled = !useNextPrev
            MPRemoteCommandCenter.shared().skipBackwardCommand.isEnabled = !useNextPrev
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeSettings() }
        }
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let ingress = self.ingress
        let send: @Sendable (RemoteMusicCommandPayload) -> MPRemoteCommandHandlerStatus = { payload in
            ingress.yield((payload, Date().timeIntervalSince1970 * 1000))
            return .success
        }
        let fallbackInterval = Self.defaultSkipInterval
        let skipInterval: @Sendable (MPRemoteCommandEvent) -> TimeInterval = { ($0 as? MPSkipIntervalCommandEvent)?.interval ?? fallbackInterval }
        let targets: [(MPRemoteCommand, @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus)] = [
            (center.playCommand, { _ in send(.play) }),
            (center.pauseCommand, { _ in send(.pause) }),
            (center.togglePlayPauseCommand, { _ in send(.togglePlayPause) }),
            (center.nextTrackCommand, { _ in send(.nextPrevious(direction: .forward)) }),
            (center.previousTrackCommand, { _ in send(.nextPrevious(direction: .backward)) }),
            (center.skipForwardCommand, { send(.skip(interval: skipInterval($0), direction: .forward)) }),
            (center.skipBackwardCommand, { send(.skip(interval: skipInterval($0), direction: .backward)) }),
            (center.changePlaybackPositionCommand, { event in
                (event as? MPChangePlaybackPositionCommandEvent).map { send(.absoluteSeek(position: $0.positionTime)) } ?? .commandFailed
            }),
        ]
        for (command, handler) in targets {
            command.removeTarget(nil)
            command.isEnabled = true
            command.addTarget(handler: handler)
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.defaultSkipInterval)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.defaultSkipInterval)]
        center.skipForwardCommand.isEnabled = self.usesSkipStyle
        center.skipBackwardCommand.isEnabled = self.usesSkipStyle
    }

    private func handle(_ payload: RemoteMusicCommandPayload, issuedAt: Double) async {
        if self.routesToVideo, let youtube = self.youtubePlayerService {
            await self.handleVideo(payload, issuedAt: issuedAt, youtube: youtube)
        } else if let player = self.playerService {
            await Self.handleMusic(payload, issuedAt: issuedAt, player: player, usesSkipStyle: self.usesSkipStyle)
        }
    }

    static func handleMusic(_ payload: RemoteMusicCommandPayload, issuedAt: Double, player: PlayerService, usesSkipStyle: Bool) async {
        guard issuedAt >= player.musicPlaybackIntentIssuedAt else { return }
        player.remoteCommandIssuedAt = issuedAt
        defer { player.remoteCommandIssuedAt = nil }
        player.beginMusicPlaybackIntent(preservingNativeEnd: payload == .play || payload == .pause || payload == .togglePlayPause)
        switch payload {
        case .play: player.transport.resume()
        case .pause: player.transport.pause()
        case .togglePlayPause: await player.transport.playPause()
        case let .nextPrevious(direction) where usesSkipStyle: await Self.skip(Self.defaultSkipInterval, direction, player: player)
        case let .skip(interval, direction) where usesSkipStyle: await Self.skip(interval, direction, player: player)
        case let .nextPrevious(direction), let .trackNavigation(direction), let .skip(_, direction):
            if direction == .forward {
                await player.next()
            } else {
                await player.previous()
            }
        case let .absoluteSeek(position) where position.isFinite && !player.isShowingAd: await player.seek(to: position)
        case .absoluteSeek: return
        }
    }

    private static func skip(_ interval: TimeInterval, _ direction: RemoteMusicCommandDirection, player: PlayerService) async {
        guard interval.isFinite, !player.isShowingAd, !player.hasNoLoadedMusicPlayback || !player.queueEntries.isEmpty else { return }
        await player.seek(to: max(0, player.progress + (direction == .forward ? interval : -interval)))
    }

    private func handleVideo(_ payload: RemoteMusicCommandPayload, issuedAt: Double, youtube: YouTubePlayerService) async {
        let seek = { (delta: TimeInterval) in youtube.handleRemoteSeek(to: max(0, youtube.progress + delta), issuedAtMilliseconds: issuedAt) }
        switch payload {
        case .play: youtube.handleRemoteResume(issuedAtMilliseconds: issuedAt)
        case .pause: youtube.handleRemotePause(issuedAtMilliseconds: issuedAt)
        case .togglePlayPause: youtube.handleRemoteTogglePlayPause(issuedAtMilliseconds: issuedAt)
        case let .nextPrevious(direction) where self.usesSkipStyle:
            seek(direction == .forward ? Self.defaultSkipInterval : -Self.defaultSkipInterval)
        case let .skip(interval, direction) where interval.isFinite: seek(direction == .forward ? interval : -interval)
        case .skip: return
        case .nextPrevious(.forward), .trackNavigation(.forward): await youtube.handleRemoteSkipForward(issuedAtMilliseconds: issuedAt)
        case .nextPrevious(.backward), .trackNavigation(.backward): youtube.handleRemoteSkipBackward(issuedAtMilliseconds: issuedAt)
        case let .absoluteSeek(position) where position.isFinite: youtube.handleRemoteSeek(to: position, issuedAtMilliseconds: issuedAt)
        case .absoluteSeek: return
        }
    }
}

extension NowPlayingManager.NowPlayingClaim {
    func continuesPlayback(from previous: Self, after interval: Duration) -> Bool {
        guard case let .claim(title, artist, .playing, timeline?, artwork) = self,
              case let .claim(oldTitle, oldArtist, .playing, oldTimeline?, oldArtwork) = previous,
              title == oldTitle, artist == oldArtist, artwork == oldArtwork, timeline.duration == oldTimeline.duration,
              timeline.rate == 1, oldTimeline.rate == 1 else { return false }
        let progress = timeline.elapsed - oldTimeline.elapsed
        return progress.isFinite && abs(progress - interval / .seconds(1)) < 0.5
    }
}
