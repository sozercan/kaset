import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class YouTubePlayerService {
    static var shared: YouTubePlayerService?

    private struct PendingSkip {
        let completion: CheckedContinuation<Void, Never>
        let task: Task<Void, Never>
    }

    private(set) var stage = YouTubeStage()
    private(set) var upNext: [YouTubeVideo] = []
    var watchRequest: WatchRequest?

    struct WatchRequest: Equatable {
        let videoId: String
        let startAt: Double?
    }

    var windowFullscreenPhase = YouTubeVideoWindowFullscreenPhase.windowed
    let playback: YouTubeVideoPlayback
    let options: YouTubeVideoOptions

    var volume: Double = 1 {
        didSet {
            if oldValue != self.volume {
                self.controller.setVolume(self.volume)
            }
        }
    }

    var playbackRate: Double = 1 {
        didSet {
            if oldValue != self.playbackRate {
                self.controller.setPlaybackRate(self.playbackRate)
            }
        }
    }

    @ObservationIgnored var youtubeClient: (any YouTubeClientProtocol)? {
        didSet { self.options.client = self.youtubeClient }
    }

    @ObservationIgnored var playbackWillStart: (() -> Void)?
    @ObservationIgnored weak var playbackSession: PlaybackSessionStore?
    @ObservationIgnored private var history: [YouTubePlayingVideo] = []
    @ObservationIgnored private(set) var usesCookieFreeDataStore = false
    @ObservationIgnored private var lookup: PendingSkip?
    @ObservationIgnored private let controller: any YouTubeWatchPlaybackControlling
    @ObservationIgnored private let shouldPopOutOnNavigateAway: @MainActor () -> Bool
    @ObservationIgnored private let logger = DiagnosticsLogger.player

    init(
        webKitManager: WebKitManager = .shared,
        playbackController: (any YouTubeWatchPlaybackControlling)? = nil,
        shouldPopOutOnNavigateAway: @escaping @MainActor () -> Bool = { SettingsManager.shared.popOutVideoOnNavigateAway },
        playbackLoadingTimeout: Duration = .seconds(15)
    ) {
        let controller = playbackController ?? YouTubeWatchWebView.shared
        self.controller = controller
        self.options = YouTubeVideoOptions(controller: controller)
        self.playback = YouTubeVideoPlayback(controller: controller, options: self.options, loadingTimeout: playbackLoadingTimeout)
        self.shouldPopOutOnNavigateAway = shouldPopOutOnNavigateAway
        self.playback.willStart = { [weak self] in self?.playbackWillStart?() }
        self.playback.onVideoChange = { [weak self] in
            guard let self else { return }
            self.cancelLookup()
            if let videoId = self.currentVideo?.videoId {
                self.stage.follow(videoId)
            }
        }
        self.playback.prepare = { [weak self, weak webKitManager] in
            guard let self, let webKitManager else { return }
            if self.playbackSession?.usesCookieFreeDataStore == true {
                self.usesCookieFreeDataStore = true
            }
            controller.prepare(webKitManager: webKitManager, playerService: self, usesCookieFreeDataStore: self.usesCookieFreeDataStore)
        }
    }

    var currentVideo: YouTubePlayingVideo? {
        self.playback.video
    }

    var isPlaying: Bool {
        self.playback.isPlaying
    }

    var isPlaybackLoading: Bool {
        self.playback.phase == .loading
    }

    var progress: Double {
        self.playback.progress
    }

    var duration: Double {
        self.playback.duration
    }

    var isShowingAd: Bool {
        self.playback.isShowingAd
    }

    var isLive: Bool {
        self.playback.isLive
    }

    var watchActivity: UUID? {
        self.playback.watchActivity
    }

    var watchConclusion: UUID? {
        self.playback.watchConclusion
    }

    var lastVideoEnd: YouTubeVideoEnd? {
        self.playback.lastVideoEnd
    }

    var isWindowFullscreen: Bool {
        self.windowFullscreenPhase.blocksWindowedControls
    }

    var surface: YouTubeSurface {
        self.stage.surface
    }

    var canFloatOnTop: Bool {
        self.surface == .floating && !self.isWindowFullscreen
    }

    func play(video: YouTubePlayingVideo, usesCookieFreeDataStore: Bool = false, startAt: Double? = nil) {
        self.beginIntent()
        let usesCookieFreeDataStore = usesCookieFreeDataStore || self.playbackSession?.usesCookieFreeDataStore == true
        let startAt = startAt.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let reusesDocument = startAt == nil && self.currentVideo?.videoId == video.videoId
            && usesCookieFreeDataStore == self.usesCookieFreeDataStore
            && (self.playback.phase == .loading || self.playback.phase == .live)
        self.logger.info("YouTubePlayer: play video")
        self.stage.dock(video.videoId)
        if self.currentVideo?.videoId != video.videoId {
            self.upNext = []
        }
        guard !reusesDocument else {
            self.playback.resume(issuedAt: YouTubeIntentClock.nowMilliseconds)
            return
        }
        self.usesCookieFreeDataStore = usesCookieFreeDataStore
        self.playbackWillStart?()
        if let current = self.currentVideo, current.videoId != video.videoId {
            self.remember(current)
        }
        self.playback.start(video, at: startAt)
    }

    func reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: Bool, preservingIntent: Bool = false) {
        self.usesCookieFreeDataStore = usesCookieFreeDataStore
        guard self.currentVideo != nil else { return }
        if !preservingIntent {
            self.beginIntent()
            self.options.forgetAccountState()
        }
        self.playback.switchIdentity()
    }

    func reloadCurrentVideoForIdentitySwitch() {
        self.reloadCurrentVideoForAuthDataStoreChange(usesCookieFreeDataStore: self.usesCookieFreeDataStore)
    }

    func playPause() {
        self.beginIntent()
        self.playback.toggle(issuedAt: YouTubeIntentClock.nowMilliseconds)
    }

    func resume() {
        self.beginIntent()
        self.playback.resume(issuedAt: YouTubeIntentClock.nowMilliseconds)
    }

    func pause() {
        self.beginIntent()
        self.playback.pause()
    }

    func stop() {
        self.beginIntent()
        self.logger.info("YouTubePlayer: stop")
        self.playback.clear()
        self.stage.clear()
        self.upNext = []
        self.history = []
        self.controller.tearDown()
    }

    func skipForward() async {
        self.beginIntent()
        await self.performSkipForward()
    }

    func skipBackward() {
        self.beginIntent()
        self.performSkipBackward()
    }

    func seek(to time: Double) {
        guard !self.playback.isShowingAd else { return }
        self.beginIntent()
        self.playback.seek(to: time)
    }

    func seekForward(by seconds: Double = 30) {
        guard !self.playback.isShowingAd, seconds.isFinite, seconds > 0 else { return }
        self.beginIntent()
        self.playback.seekRelative(by: seconds)
    }

    func seekBackward(by seconds: Double = 30) {
        guard !self.playback.isShowingAd, seconds.isFinite, seconds > 0 else { return }
        self.beginIntent()
        self.playback.seekRelative(by: -seconds)
    }

    func selectPlaybackRate(_ rate: Double) {
        self.playbackRate = YouTubeWatchScripts.clampedPlaybackRate(rate)
        HapticService.toggle()
    }

    func selectAudioTrack(id: String) {
        guard !self.playback.isShowingAd else { return }
        self.options.selectAudioTrack(id: id)
    }

    func showAirPlayPicker(at screenPoint: CGPoint? = nil) {
        self.controller.showAirPlayPicker(at: screenPoint)
    }

    func setUpNext(_ videos: [YouTubeVideo]) {
        self.upNext = videos.filter { $0.videoId != self.currentVideo?.videoId && !$0.isShort }
    }

    func popOutToWindow() {
        guard self.currentVideo != nil else { return }
        self.stage.float()
    }

    func popIn() {
        guard self.surface.isInWindow, let videoId = self.currentVideo?.videoId else { return }
        self.stage.dock(videoId)
    }

    func enterFullView() {
        guard case .docked = self.surface else { return }
        self.windowFullscreenPhase = .entering
        self.stage.enterFullView()
    }

    func parkForMusic() {
        guard case .docked = self.surface else { return }
        self.pauseForMusic()
        self.stage.park()
    }

    func pauseForMusic() {
        self.beginIntent()
        if self.isPlaying || self.playback.intent.wantsPlayback {
            self.playback.pause()
        }
    }

    func pageDidAppear(_ page: YouTubeSurfacePage) {
        self.stage.appear(page, playing: self.currentVideo?.videoId)
    }

    func pageDidDisappear(_ page: YouTubeSurfacePage) {
        self.stage.disappear(page)
        guard page.isHosting(self.surface) else { return }
        switch (page, self.surface) {
        case (.watch, .parked): break
        case (.watch, .docked) where self.isPlaying && self.shouldPopOutOnNavigateAway(): self.popOutToWindow()
        default: self.stop()
        }
    }
}

extension YouTubePlayerService {
    func handleRemoteTogglePlayPause(issuedAtMilliseconds: Double) {
        guard self.admitRemote(issuedAtMilliseconds) else { return }
        self.playback.toggle(issuedAt: issuedAtMilliseconds)
    }

    func handleRemoteResume(issuedAtMilliseconds: Double) {
        guard self.admitRemote(issuedAtMilliseconds) else { return }
        self.playback.resume(issuedAt: issuedAtMilliseconds)
    }

    func handleRemotePause(issuedAtMilliseconds: Double) {
        guard self.admitRemote(issuedAtMilliseconds) else { return }
        self.playback.pause()
    }

    func handleRemoteSeek(to time: Double, issuedAtMilliseconds: Double) {
        guard !self.playback.isShowingAd, self.admitRemote(issuedAtMilliseconds) else { return }
        self.playback.seek(to: time)
    }

    func handleRemoteSkipForward(issuedAtMilliseconds: Double) async {
        guard self.admitRemote(issuedAtMilliseconds) else { return }
        await self.performSkipForward()
    }

    func handleRemoteSkipBackward(issuedAtMilliseconds: Double) {
        guard self.admitRemote(issuedAtMilliseconds) else { return }
        self.performSkipBackward()
    }

    private func admitRemote(_ issuedAtMilliseconds: Double) -> Bool {
        guard self.playback.clock.admit(remoteAt: issuedAtMilliseconds) else { return false }
        self.cancelLookup()
        return true
    }

    func beginIntent() {
        self.playback.clock.beginLocal()
        self.cancelLookup()
    }

    private func cancelLookup() {
        self.lookup?.task.cancel()
        self.lookup?.completion.resume()
        self.lookup = nil
    }

    private func performSkipForward() async {
        guard let videoId = self.currentVideo?.videoId else { return }
        if let shorts = self.stage.page?.shorts(around: videoId) {
            if let next = shorts.next {
                self.advance(to: next)
            }
            return
        }
        if let next = self.upNext.first {
            self.advance(to: YouTubePlayingVideo(next))
            return
        }
        await withCheckedContinuation { completion in
            let task = Task {
                guard !Task.isCancelled else { return }
                let next = try? await self.youtubeClient?.getWatchNext(videoId: videoId).related.first { !$0.isShort }
                guard !Task.isCancelled else { return }
                self.lookup = nil
                defer { completion.resume() }
                guard let next, self.currentVideo?.videoId == videoId else { return }
                self.advance(to: YouTubePlayingVideo(next))
            }
            self.lookup = PendingSkip(completion: completion, task: task)
        }
    }

    private func performSkipBackward() {
        let shorts = self.currentVideo.flatMap { self.stage.page?.shorts(around: $0.videoId) }
        if let shorts {
            if let previous = shorts.previous {
                self.advance(to: previous, recordingHistory: false)
            } else {
                self.playback.seek(to: 0)
            }
        } else if let previous = self.history.popLast() {
            self.advance(to: previous, recordingHistory: false)
        } else {
            self.playback.seek(to: 0)
        }
    }

    private func advance(to video: YouTubePlayingVideo, recordingHistory: Bool = true) {
        self.logger.info("YouTubePlayer: advancing to another video")
        if recordingHistory, let current = self.currentVideo {
            self.remember(current)
        }
        self.upNext.removeAll { $0.videoId == video.videoId }
        self.playbackWillStart?()
        self.playback.conclude()
        self.playback.start(video, at: nil)
    }

    private func remember(_ video: YouTubePlayingVideo) {
        self.history.append(video)
        if self.history.count > 50 {
            self.history.removeFirst()
        }
    }
}
