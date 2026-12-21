import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class PlayerService {
    typealias PlaybackState = MusicPlaybackState
    typealias RepeatMode = MusicRepeatMode
    typealias ShuffleMode = MusicShuffleMode
    typealias MiniPlayerMode = PlayerPresentation.MiniPlayerMode
    typealias MiniPlayerPanel = PlayerPresentation.MiniPlayerPanel

    static var shared: PlayerService?

    var nativeAudio: NativeMusicPlayback?
    var state: PlaybackState = .idle
    var currentTrack: Song?
    var currentEpisode: ArtistEpisode?
    var progress: TimeInterval = 0
    var duration: TimeInterval = 0
    var currentLyricsLineIndex: Int?
    var currentLyricsDisplayTimeMs: Int?
    var isShowingAd = false
    var volume = 1.0
    var volumeBeforeMute = 1.0
    var currentTrackHasVideo = false
    var isAirPlayConnected = false
    var playbackStateVideoId: String?
    private(set) var playbackStateObservationSequence = 0
    var playbackQueue = PlaybackQueue()
    var playingEntryID: UUID?
    var shuffleMode: ShuffleMode = .off
    var repeatMode: RepeatMode = .off
    var binding: MusicWebBinding = .idle
    var currentTrackLikeStatus: LikeStatus = .indifferent
    var currentTrackInLibrary = false
    var currentTrackFeedbackTokens: FeedbackTokens?
    var isMiniPlayerVisible = false
    var isMiniPlayerMiniaturized = false
    var miniPlayerMode: MiniPlayerMode = .auxiliary
    var miniPlayerPanel: MiniPlayerPanel = .compact
    var shouldRestoreMainWindowWhenMiniPlayerCloses = false
    var showFullScreenPlayer = false
    var showVideo = false
    var queueDisplayMode: QueueDisplayMode = .popup
    var artistNavigationRequest: UUID?
    var showLyrics = false {
        didSet {
            if self.showLyrics {
                self.showQueue = false
            }
        }
    }

    var showQueue = false {
        didSet {
            if self.showQueue {
                self.showLyrics = false
            }
        }
    }

    @ObservationIgnored var ytMusicClient: (any YTMusicClientProtocol)?
    @ObservationIgnored var authService: AuthService?
    @ObservationIgnored var songLikeStatusManager = SongLikeStatusManager.shared
    @ObservationIgnored var nowPlayingTracklistProvider: NowPlayingTracklistProvider?
    @ObservationIgnored var queuePersistenceDefaults: UserDefaults = .standard
    @ObservationIgnored var webPlayer: any MusicWebPlaying = SingletonPlayerWebView.shared
    @ObservationIgnored var smartShuffleConfig: () -> SmartShuffle.Config = { SmartShuffle.Config.current }
    @ObservationIgnored private(set) var currentMusicPlaybackIntent = MusicPlaybackIntent()
    @ObservationIgnored private(set) var musicPlaybackIntentIssuedAt: Double = 0
    @ObservationIgnored var remoteCommandIssuedAt: Double?
    @ObservationIgnored private var reservationID: UUID?
    @ObservationIgnored private(set) var queueContext = UUID()
    @ObservationIgnored lazy var transport = MusicTransport(player: self)
    @ObservationIgnored lazy var webSync = MusicWebSync(player: self)
    @ObservationIgnored lazy var queueEditor = MusicQueueEditor(player: self)
    @ObservationIgnored lazy var queueLoader = MusicQueueLoader(player: self)
    @ObservationIgnored lazy var enricher = QueueMetadataEnricher(player: self)
    @ObservationIgnored lazy var session = PlaybackSessionStore(player: self)
    @ObservationIgnored lazy var library = CurrentTrackLibrary(player: self)
    @ObservationIgnored lazy var presentation = PlayerPresentation(player: self)
    @ObservationIgnored lazy var lyricsTimeline = SyncedLyricsTimeline(onOutput: { [unowned self] in (self.currentLyricsLineIndex, self.currentLyricsDisplayTimeMs) = ($0.lineIndex, $0.displayTimeMs) })

    init() {
        self.session.loadPreferences()
        self.library.observeLikeCache()
        self.loadMockStateIfNeeded()
    }

    var isPlaying: Bool {
        self.state.isPlaying
    }

    var isMuted: Bool {
        self.volume == 0
    }

    var shuffleEnabled: Bool {
        self.shuffleMode != .off
    }

    var queue: [Song] {
        self.playbackQueue.songs
    }

    var queueEntries: [QueueEntry] {
        self.playbackQueue.entries
    }

    var currentIndex: Int {
        self.playbackQueue.currentIndex
    }

    var queueHasDuplicateEntries: Bool {
        self.playbackQueue.hasDuplicates
    }

    var queueEntryIDOwningCurrentPlayback: UUID? {
        guard let id = self.playingEntryID, self.playbackQueue.entry(id: id)?.song.videoId == self.currentTrack?.videoId else { return nil }
        return id
    }

    var activePlaybackQueueIndex: Int? {
        self.queueEntryIDOwningCurrentPlayback.flatMap(self.playbackQueue.index(of:))
    }

    var isCurrentItemLive: Bool {
        self.currentEpisode?.isLive ?? false
    }

    var pendingPlayVideoId: String? {
        self.binding == .idle ? nil : self.currentTrack?.videoId
    }

    var isPendingRestoredLoadDeferred: Bool {
        guard case .deferred = self.binding else { return false }
        return true
    }

    var hasNoLoadedMusicPlayback: Bool {
        self.currentTrack == nil && self.currentEpisode == nil
    }

    var shouldHostPlaybackInMiniPlayer: Bool {
        self.nativeAudio == nil && self.isMiniPlayerVisible && !self.isMiniPlayerMiniaturized && !self.showVideo
    }

    var isApplyingSmartShuffle: Bool {
        self.queueLoader.isApplyingSmartShuffle
    }

    func play(song: Song) async {
        await self.transport.play(song: song)
    }

    func playEpisode(_ episode: ArtistEpisode, intent: MusicPlaybackIntent? = nil) async {
        await self.transport.playEpisode(episode, intent: intent ?? self.beginMusicPlaybackIntent())
    }

    func playWithRadio(song: Song, intent: MusicPlaybackIntent) async {
        await self.queueLoader.playWithRadio(song: song, intent: intent)
    }

    func playFromQueue(at index: Int) async {
        await self.transport.playEntry(self.playbackQueue.entries[safe: index]?.id, intent: self.beginMusicPlaybackIntent())
    }

    func playFromQueue(entryID: UUID, intent: MusicPlaybackIntent) async {
        await self.transport.playEntry(entryID, intent: intent)
    }

    func setVolumeImmediately(_ value: Double) {
        self.transport.setVolume(value)
    }

    func cycleShuffleMode() {
        self.queueEditor.cycleShuffleMode()
    }

    func startRadio(song: Song, queueEntryID: UUID? = nil, intent: MusicPlaybackIntent) async {
        await self.queueLoader.startRadio(song: song, queueEntryID: queueEntryID, intent: intent)
    }

    func stopAndClearQueue(intent: MusicPlaybackIntent) async {
        await self.queueEditor.stopAndClearQueue(intent: intent)
    }

    @discardableResult
    func beginMusicPlaybackIntent(preservingNativeEnd: Bool = false, issuedAt: Double? = nil) -> MusicPlaybackIntent {
        if !preservingNativeEnd || self.nativeAudio?.pendingEnd != self.currentMusicPlaybackIntent {
            self.currentMusicPlaybackIntent = MusicPlaybackIntent()
        }
        self.musicPlaybackIntentIssuedAt = issuedAt ?? self.remoteCommandIssuedAt ?? Date().timeIntervalSince1970 * 1000
        self.reservationID = nil
        return self.currentMusicPlaybackIntent
    }

    func claimMusicPlaybackIntent(_ reservation: MusicPlaybackReservation, queueEntryID: UUID) -> MusicPlaybackIntent? {
        guard self.playbackQueue.entry(id: queueEntryID) != nil else { return nil }
        return self.claimMusicPlaybackIntent(reservation)
    }

    func renewQueueContext() {
        self.queueContext = UUID()
    }

    func acceptsAccountMutationOwner(_ owner: MusicAccountMutationOwner) -> Bool {
        self.library.accountMutationOwner == owner
    }

    func setYTMusicClient(_ client: any YTMusicClientProtocol) {
        self.ytMusicClient = client
        self.enricher.schedule()
    }

    func setAuthService(_ authService: AuthService) {
        self.authService = authService
    }

    func setNowPlayingTracklistProvider(_ provider: NowPlayingTracklistProvider) {
        self.nowPlayingTracklistProvider = provider
        provider.update(track: self.currentTrack, duration: self.duration)
    }

    func setSongLikeStatusManager(_ manager: SongLikeStatusManager) {
        self.songLikeStatusManager = manager
    }

    func recordPlaybackStateObservation(videoId: String) {
        if self.playbackStateVideoId != videoId {
            self.playbackStateVideoId = videoId
        }
        self.playbackStateObservationSequence += 1
    }

    func updatePlaybackState(isPlaying: Bool, progress: Double, duration: Double, observedVideoId: String?, isBuffering: Bool = false) {
        guard let observedVideoId, !observedVideoId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        self.recordPlaybackStateObservation(videoId: observedVideoId)
        guard observedVideoId == self.currentTrack?.videoId else { return }
        if self.progress != progress {
            self.progress = progress
        }
        if duration > 0, duration != self.duration {
            self.duration = duration
            self.nowPlayingTracklistProvider?.update(track: self.currentTrack, duration: duration)
        }
        let nextState = self.state.updated(isPlaying: isPlaying, isBuffering: isBuffering)
        if self.state != nextState {
            self.state = nextState
        }
    }

    func updateVideoAvailability(hasVideo: Bool) {
        guard !UITestConfig.isUITestMode || UITestConfig.environmentValue(for: UITestConfig.mockHasVideoKey) != "true" else { return }
        self.currentTrackHasVideo = hasVideo
    }

    private func loadMockStateIfNeeded() {
        guard UITestConfig.isUITestMode else { return }
        let track = UITestConfig.environmentValue(for: UITestConfig.mockCurrentTrackKey).flatMap { try? JSON(data: Data($0.utf8)) }
        if let track, let id = track["id"].string, let title = track["title"].string, let videoId = track["videoId"].string {
            self.currentTrack = Song(
                id: id, title: title, artists: [Artist(id: "mock-artist", name: track["artist"].string ?? "Unknown Artist")],
                album: nil, duration: track["duration"].double, thumbnailURL: nil, videoId: videoId, videoAvailability: track["hasVideo"].bool.map(VideoAvailability.init) ?? .unresolved
            )
            self.currentTrackHasVideo = track["hasVideo"].bool ?? false
        }
        if let isPlaying = UITestConfig.environmentValue(for: UITestConfig.mockIsPlayingKey), let videoId = self.currentTrack?.videoId {
            self.state = isPlaying == "true" ? .playing : .paused
            self.binding = .loaded(MusicWebLoad(videoId: videoId, startAt: 0, wantsPlayback: self.isPlaying))
        }
        if let hasVideo = UITestConfig.environmentValue(for: UITestConfig.mockHasVideoKey) {
            self.currentTrackHasVideo = hasVideo == "true"
        }
    }
}

extension PlayerService: PlayerServiceProtocol {
    func play(videoId: String) async {
        await self.transport.play(videoId: videoId)
    }

    func expireQueuedMusicCommands() {
        self.musicPlaybackIntentIssuedAt = Date().timeIntervalSince1970 * 1000
    }

    func playPause() async {
        self.expireQueuedMusicCommands()
        await self.transport.playPause()
    }

    func pause() async {
        self.expireQueuedMusicCommands()
        self.transport.pause()
    }

    func resume() async {
        self.expireQueuedMusicCommands()
        self.transport.resume()
    }

    func next() async {
        self.webSync.pendingAirPlayPicker = nil
        await self.transport.next()
    }

    func previous() async {
        await self.transport.previous()
    }

    func seek(to time: TimeInterval) async {
        await self.transport.seek(to: time)
    }

    func setVolume(_ value: Double) async {
        self.transport.setVolume(value)
    }

    func toggleMute() async {
        self.transport.toggleMute()
    }

    func stop() async {
        self.transport.stop()
    }

    func toggleShuffle() {
        self.queueEditor.toggleShuffle()
    }

    func cycleRepeatMode() {
        self.queueEditor.cycleRepeatMode()
    }

    func reserveMusicPlaybackIntent() -> MusicPlaybackReservation {
        let reservation = MusicPlaybackReservation(intent: self.currentMusicPlaybackIntent, queueMutation: self.queueContext, queueEntryID: self.queueEntryIDOwningCurrentPlayback, videoID: self.currentTrack?.videoId)
        self.reservationID = reservation.id
        return reservation
    }

    func claimMusicPlaybackIntent(_ reservation: MusicPlaybackReservation) -> MusicPlaybackIntent? {
        guard reservation.intent == self.currentMusicPlaybackIntent, reservation.id == self.reservationID else { return nil }
        return self.beginMusicPlaybackIntent()
    }

    func acceptsMusicPlaybackReservation(_ reservation: MusicPlaybackReservation) -> Bool {
        reservation.intent == self.currentMusicPlaybackIntent && reservation.id == self.reservationID && reservation.queueEntryID == self.queueEntryIDOwningCurrentPlayback && reservation.videoID == self.currentTrack?.videoId
    }

    func reserveQueueMutation() -> UUID {
        self.queueContext
    }

    func acceptsQueueMutation(_ token: UUID) -> Bool {
        token == self.queueContext
    }

    func acceptsMusicPlaybackIntent(_ intent: MusicPlaybackIntent) -> Bool {
        intent == self.currentMusicPlaybackIntent
    }

    func playQueue(_ songs: [Song], startingAt index: Int) async {
        _ = await self.queueLoader.playQueue(songs, startingAt: index, deferringSmartShuffleFill: false, intent: self.beginMusicPlaybackIntent())
    }

    @discardableResult
    func playQueue(_ songs: [Song], startingAt index: Int, deferringSmartShuffleFill: Bool, intent: MusicPlaybackIntent) async -> UUID? {
        await self.queueLoader.playQueue(songs, startingAt: index, deferringSmartShuffleFill: deferringSmartShuffleFill, intent: intent)
    }

    func playWithRadio(song: Song) async {
        await self.queueLoader.playWithRadio(song: song, intent: self.beginMusicPlaybackIntent())
    }

    func playWithMix(playlistId: String, startVideoId: String?, intent: MusicPlaybackIntent? = nil) async {
        await self.queueLoader.playWithMix(playlistId: playlistId, startVideoId: startVideoId, intent: intent ?? self.beginMusicPlaybackIntent())
    }

    func clearQueue() {
        self.queueEditor.clearQueue()
    }

    func shuffleQueue() {
        self.queueEditor.shuffleQueue()
    }

    func appendToQueue(_ songs: [Song]) {
        self.queueEditor.appendToQueue(songs)
    }

    func likeCurrentTrack() {
        self.library.likeCurrentTrack()
    }

    func dislikeCurrentTrack() {
        self.library.dislikeCurrentTrack()
    }
}
