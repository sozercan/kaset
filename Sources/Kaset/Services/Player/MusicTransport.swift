import Foundation

@MainActor
final class MusicTransport {
    enum Handoff {
        case web(token: String)
        case resume(at: TimeInterval)
        case paused(at: TimeInterval)
    }

    unowned let player: PlayerService
    var nativeQuality: () -> SettingsManager.PlaybackAudioQuality? = { nil }
    var nativeTransition: () -> NativeTrackTransition = { .gapless }
    var resolveAudio: NativeMusicPlayback.Resolver = YTMusicClient.guestAudioStream
    let playReports = NativePlayReports()
    private var backStack: [UUID] = []
    private var metadataTask: Task<Void, Never>?
    private(set) var playNextIntent: MusicPlaybackIntent?

    init(player: PlayerService) {
        self.player = player
    }

    func play(videoId: String) async {
        self.player.beginMusicPlaybackIntent()
        self.start(.standalone(.unresolved(videoId: videoId)))
    }

    func play(song: Song) async {
        self.player.beginMusicPlaybackIntent()
        if let current = self.player.playbackQueue.current, current.song.videoId == song.videoId {
            self.start(.queued(current.id))
        } else {
            self.start(.standalone(song))
        }
    }

    func playEpisode(_ episode: ArtistEpisode, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent) else { return }
        self.player.queueLoader.cancelPendingWork()
        self.player.playbackQueue = PlaybackQueue()
        self.player.renewQueueContext()
        self.backStack.removeAll()
        self.start(.standalone(episode.playbackSong))
    }

    func playEntry(_ id: UUID?, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent), let id, self.player.playbackQueue.entry(id: id) != nil else { return }
        self.start(.queued(id))
        await self.player.queueLoader.queueDidAdvance(intent: intent)
    }

    func start(_ item: NowPlaying, at startAt: TimeInterval? = nil, playing: Bool = true) {
        let player = self.player
        if case .loaded = player.binding, player.nowPlaying?.isSameItem(as: item) == true {
            if let startAt {
                self.seekLoaded(to: startAt)
            }
            if playing {
                self.resume()
            } else {
                self.pause()
            }
            return
        }
        self.begin(item)
        self.reload(at: startAt ?? 0, playing: playing)
    }

    func adopt(_ entry: QueueEntry, _ handoff: Handoff) {
        guard let current = self.player.nowPlaying?.queuedID else { return }
        self.backStack.append(current)
        let item = NowPlaying.queued(entry.id)
        switch handoff {
        case let .web(token):
            self.begin(item)
            self.player.binding = .loaded(MusicWebLoad(videoId: entry.song.videoId, startAt: 0, wantsPlayback: true, route: self.player.route(for: entry.song), token: token))
            self.player.state = .playing
            self.afterTrackChange()
        case let .resume(position):
            self.start(item, at: position)
        case let .paused(position):
            self.present(item, progress: position, duration: 0, ended: false)
        }
        Task { [player = self.player] in await player.queueLoader.queueDidAdvance(intent: player.currentMusicPlaybackIntent) }
    }

    func present(_ item: NowPlaying, progress: TimeInterval, duration: TimeInterval, ended: Bool) {
        let player = self.player
        self.stopNativeAudio()
        self.begin(item)
        player.duration = max(duration, player.duration)
        player.progress = player.duration > 0 ? min(max(progress, 0), player.duration) : max(progress, 0)
        player.state = ended ? .ended : .paused
        player.binding = .deferred(resumeAt: player.resumePosition)
        player.nowPlayingTracklistProvider?.update(track: player.currentTrack, duration: duration)
        player.output.pause()
        self.afterTrackChange()
    }

    func reload(at position: TimeInterval, playing: Bool, route: MusicPlaybackRoute? = nil) {
        let player = self.player
        guard let track = player.currentTrack else { return }
        if player.state == .ended {
            player.renewPlay()
        }
        let load = MusicWebLoad(
            videoId: self.webVideoId(for: track), startAt: position, wantsPlayback: playing, route: route ?? player.route(for: track)
        )
        player.binding = .loading(load)
        player.progress = position
        player.state = playing ? .loading : .paused
        player.webSync.resetLoad()
        player.output(load)
        self.afterTrackChange()
    }

    func webVideoId(for song: Song) -> String {
        self.player.showVideo ? song.videoCounterpartId ?? song.videoId : song.videoId
    }

    func hasLoadedRecording(of song: Song) -> Bool {
        guard let loaded = self.player.binding.load?.videoId else { return false }
        return song.videoId == loaded || self.webVideoId(for: song) == loaded
    }

    func syncVideoRecording() {
        let player = self.player
        if player.nativeAudio != nil, let reason = player.showVideo ? .video : player.currentTrack?.webPlaybackReason {
            self.fallbackToWeb(reason)
            return
        }
        guard let track = player.currentTrack, let load = player.binding.load, load.videoId != self.webVideoId(for: track),
              load.videoId == track.videoId || load.videoId == track.videoCounterpartId
        else { return }
        guard player.state != .ended else {
            self.unloadEnded()
            return
        }
        self.reload(at: player.resumePosition, playing: player.intendsPlayback)
    }

    func clearBackStack() {
        self.backStack.removeAll()
    }

    func resume() {
        let player = self.player
        switch player.binding {
        case .idle:
            return
        case let .deferred(resumeAt):
            self.reload(at: resumeAt, playing: true)
        case .loading:
            player.requestPlaybackWhileLoading()
        case .loaded:
            if player.state == .ended {
                player.renewPlay()
                player.output.seek(to: 0)
                player.progress = 0
            }
            player.binding = player.binding.settingPlayback(true)
            player.output.play()
        }
    }

    func pause() {
        let player = self.player
        self.playNextIntent = nil
        player.nativeAirPlay.resumesOnWebRoute = false
        player.binding = player.binding.settingPlayback(false)
        if player.state != .ended, player.state != .idle {
            player.state = .paused
        }
        player.output.pause()
    }

    func playPause() async {
        if self.player.binding.wantsPlayback {
            self.pause()
        } else {
            self.resume()
        }
    }

    func seek(to time: TimeInterval) async {
        let player = self.player
        if player.currentTrack != nil, player.duration > 0, time >= player.duration - 0.5 {
            await self.trackEnded()
            return
        }
        switch player.binding {
        case .idle:
            return
        case .deferred:
            player.binding = .deferred(resumeAt: time)
            if player.state == .ended {
                player.renewPlay()
                player.state = .paused
            }
        case var .loading(load):
            load.startAt = time
            player.binding = .loading(load)
        case .loaded:
            player.webSync.startRecovery.retire()
            self.seekLoaded(to: time)
            return
        }
        player.progress = time
        player.session.saveSoon()
    }

    func setVolume(_ value: Double) {
        self.player.volume = min(1, max(0, value))
        self.player.output.setVolume(self.player.volume)
        self.player.session.savePreferences()
    }

    func toggleMute() {
        if self.player.isMuted {
            self.setVolume(self.player.volumeBeforeMute > 0 ? self.player.volumeBeforeMute : 1)
        } else {
            self.player.volumeBeforeMute = self.player.volume > 0 ? self.player.volume : 1
            self.setVolume(0)
        }
    }
}

extension MusicTransport {
    func next() async {
        let player = self.player
        let intent = player.beginMusicPlaybackIntent()
        self.playNextIntent = intent
        defer { self.playNextIntent = self.playNextIntent == intent ? nil : self.playNextIntent }
        if player.playbackQueue.isEmpty {
            guard case let .standalone(seed) = player.nowPlaying, !seed.song.isEpisode,
                  await player.queueLoader.loadRadio(seed: seed, intent: intent) else { return }
        }
        await self.advanceInQueue(intent: intent, fromUser: true)
    }

    func previous() async {
        let player = self.player
        guard player.canSkipBackward else { return }
        let intent = player.beginMusicPlaybackIntent()
        guard player.progress <= 3 else {
            await self.seek(to: 0)
            return
        }
        while let id = self.backStack.popLast() {
            if player.playbackQueue.entry(id: id) != nil {
                await self.playEntry(id, intent: intent)
                return
            }
        }
        guard let index = player.activePlaybackQueueIndex, let entry = player.queueEntries[safe: index - 1] else {
            await self.seek(to: 0)
            return
        }
        self.start(.queued(entry.id))
    }

    func trackEnded() async {
        let player = self.player
        if player.repeatMode == .one, player.currentTrack != nil {
            self.restartInPlace(playing: player.binding.wantsPlayback)
        } else if player.queueEntryIDOwningCurrentPlayback != nil {
            await self.advanceInQueue(intent: player.currentMusicPlaybackIntent, fromUser: false)
        } else {
            self.markEnded()
        }
    }

    func markEnded() {
        let player = self.player
        player.binding = player.binding.settingPlayback(false)
        if case .deferred = player.binding {
            player.binding = .deferred(resumeAt: 0)
        }
        player.state = .ended
        player.progress = player.duration
        player.output.pause()
        player.session.saveSoon()
    }

    func stop() {
        let player = self.player
        player.beginMusicPlaybackIntent()
        self.metadataTask?.cancel()
        self.stopNativeAudio()
        player.output.pause()
        player.binding = .idle
        player.state = .idle
        player.beginPlay(of: nil)
        player.progress = 0
        player.duration = 0
        player.isShowingAd = false
        player.webSync.pendingAirPlayPicker = nil
        player.webSync.resetLoad()
        player.lyricsTimeline.resetPlayback()
        player.nowPlayingTracklistProvider?.update(track: nil, duration: 0)
    }
}

private extension MusicTransport {
    func advanceInQueue(intent: MusicPlaybackIntent, fromUser: Bool) async {
        let player = self.player
        let source = player.nowPlaying?.id
        var target = self.nextEntry()
        if target == nil {
            _ = await player.queueLoader.fetchMixContinuation(intent: intent)
            target = self.nextEntry()
        }
        guard !Task.isCancelled, player.acceptsMusicPlaybackIntent(intent), player.nowPlaying?.id == source else { return }
        guard let entry = target else {
            self.markEnded()
            return
        }
        let playing = (fromUser && self.playNextIntent == intent) || player.binding.wantsPlayback
        if entry.id == source, player.nativeAudio != nil || player.binding.isLoaded {
            self.restartInPlace(playing: playing)
        } else {
            if let current = player.nowPlaying?.queuedID {
                self.backStack.append(current)
            }
            self.start(.queued(entry.id), playing: playing)
        }
        await player.queueLoader.queueDidAdvance(intent: intent)
    }

    func nextEntry() -> QueueEntry? {
        self.player.playbackQueue.entry(following: self.player.nowPlaying, wrapping: self.player.repeatMode == .all)
    }

    func restartInPlace(playing: Bool) {
        let player = self.player
        player.renewPlay()
        player.progress = 0
        if player.nativeAudio != nil, case var .loading(load) = player.binding {
            load.startAt = 0
            player.binding = .loading(load).settingPlayback(playing)
            player.state = playing ? .loading : .paused
            return
        }
        player.state = playing ? .playing : .paused
        if case .deferred = player.binding {
            player.binding = .deferred(resumeAt: 0)
            return
        }
        player.binding = player.binding.settingPlayback(playing)
        player.output.seek(to: 0)
        if playing {
            player.output.play()
        } else {
            player.output.pause()
        }
    }

    func seekLoaded(to time: TimeInterval) {
        if self.player.nativeAudio?.pendingEnd == self.player.currentMusicPlaybackIntent {
            self.player.beginMusicPlaybackIntent()
        }
        self.player.output.seek(to: time)
        self.player.progress = time
        self.player.lyricsTimeline.seek(to: time)
        if self.player.state == .ended {
            self.player.renewPlay()
            self.player.state = .paused
        }
    }

    func begin(_ item: NowPlaying) {
        let player = self.player
        player.webSync.pendingAirPlayPicker = nil
        if let id = item.queuedID ?? player.nowPlaying?.queuedID {
            player.playbackQueue.start(id)
        }
        player.beginPlay(of: item)
        player.progress = 0
        player.duration = player.currentTrack?.duration ?? 0
        player.isShowingAd = false
        player.currentLyricsLineIndex = nil
        player.currentLyricsDisplayTimeMs = nil
        player.lyricsTimeline.resetPlayback()
        player.presentation.trackDidChange()
        player.nowPlayingTracklistProvider?.update(track: player.currentTrack, duration: 0)
    }

    func afterTrackChange() {
        let player = self.player
        self.metadataTask?.cancel()
        if let track = player.currentTrack, player.library.needsPlaybackMetadata(track) {
            let videoId = track.videoId
            self.metadataTask = Task { [player] in
                await player.library.fetchSongMetadata(videoId: videoId)
            }
        }
        player.session.saveSoon()
    }
}
