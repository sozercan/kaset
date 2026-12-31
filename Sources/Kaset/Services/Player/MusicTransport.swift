import Foundation

@MainActor
final class MusicTransport {
    struct Item: Equatable {
        let song: Song
        let entryID: UUID?
        let episode: ArtistEpisode?
    }

    enum Handoff {
        case web(token: String)
        case resume(at: TimeInterval)
        case paused(at: TimeInterval)
    }

    unowned let player: PlayerService
    var nativeQuality: () -> SettingsManager.PlaybackAudioQuality? = { nil }
    var nativeTransition: () -> NativeTrackTransition = { .gapless }
    var resolveAudio: NativeMusicPlayback.Resolver = YTMusicClient.guestAudioStream
    var reportPlay: NativePlayReporter.Begin = { _ in nil }
    private var backStack: [UUID] = []
    private var metadataTask: Task<Void, Never>?
    private(set) var playNextIntent: MusicPlaybackIntent?

    init(player: PlayerService) {
        self.player = player
    }

    func play(videoId: String) async {
        self.player.beginMusicPlaybackIntent()
        self.start(Item(song: .placeholder(videoId: videoId), entryID: nil, episode: nil))
    }

    func play(song: Song) async {
        self.player.beginMusicPlaybackIntent()
        let current = self.player.playbackQueue.current
        let ownsEntry = current?.song.id == song.id && current?.song.videoId == song.videoId
        self.start(Item(song: song, entryID: ownsEntry ? current?.id : nil, episode: nil))
    }

    func playEpisode(_ episode: ArtistEpisode, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent) else { return }
        self.player.queueLoader.cancelPendingWork()
        self.player.playbackQueue = PlaybackQueue()
        self.player.renewQueueContext()
        self.backStack.removeAll()
        let song = Song(
            id: episode.videoId, title: episode.title, artists: [], album: nil,
            duration: nil, thumbnailURL: episode.thumbnailURL, videoId: episode.videoId
        )
        self.start(Item(song: song, entryID: nil, episode: episode))
    }

    func playEntry(_ id: UUID?, intent: MusicPlaybackIntent) async {
        guard self.player.acceptsMusicPlaybackIntent(intent), let id, let entry = self.player.playbackQueue.entry(id: id) else { return }
        self.start(Item(song: entry.song, entryID: id, episode: nil))
        await self.player.queueLoader.queueDidAdvance(intent: intent)
    }

    func start(_ item: Item, at startAt: TimeInterval? = nil, playing: Bool = true) {
        let player = self.player
        if case .loaded = player.binding, player.currentTrack?.videoId == item.song.videoId,
           player.playingEntryID == item.entryID, player.currentEpisode == item.episode
        {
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
        guard let current = self.player.playingEntryID else { return }
        self.backStack.append(current)
        let item = Item(song: entry.song, entryID: entry.id, episode: nil)
        switch handoff {
        case let .web(token):
            self.begin(item)
            self.player.binding = .loaded(MusicWebLoad(videoId: entry.song.videoId, startAt: 0, wantsPlayback: true, token: token))
            self.player.state = .playing
            self.afterTrackChange()
        case let .resume(position):
            self.start(item, at: position)
        case let .paused(position):
            self.present(item, progress: position, duration: 0, ended: false)
        }
        Task { [player = self.player] in await player.queueLoader.queueDidAdvance(intent: player.currentMusicPlaybackIntent) }
    }

    func present(_ item: Item, progress: TimeInterval, duration: TimeInterval, ended: Bool) {
        let player = self.player
        self.stopNativeAudio()
        self.begin(item)
        player.duration = max(duration, item.song.duration ?? 0)
        player.progress = player.duration > 0 ? min(max(progress, 0), player.duration) : max(progress, 0)
        player.binding = .deferred(resumeAt: player.progress)
        player.state = ended ? .ended : .paused
        player.nowPlayingTracklistProvider?.update(track: item.song, duration: duration)
        player.output.pause()
        self.afterTrackChange()
    }

    func reload(at position: TimeInterval, playing: Bool, webReason: WebPlaybackReason? = nil) {
        let player = self.player
        guard let track = player.currentTrack else { return }
        var load = MusicWebLoad(videoId: self.webVideoId(for: track), startAt: position, wantsPlayback: playing)
        load.webReason = webReason ?? player.requiredWebPlayback
        player.binding = .loading(load)
        player.progress = position
        player.state = playing ? .loading : .paused
        player.webSync.resetLoad()
        player.route(load)
        self.afterTrackChange()
    }

    func syncVideoRecording() {
        let player = self.player
        if player.showVideo, player.nativeAudio != nil {
            self.fallbackToWeb(.video)
            return
        }
        guard let track = player.currentTrack, let load = player.binding.load, load.videoId != self.webVideoId(for: track),
              load.videoId == track.videoId || load.videoId == track.videoCounterpartId
        else { return }
        guard player.state != .ended else {
            player.binding = .deferred(resumeAt: 0)
            return
        }
        self.reload(at: player.progress, playing: player.intendsPlayback)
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
            self.reload(at: player.state == .ended ? 0 : resumeAt, playing: true)
        case .loading:
            player.requestPlaybackWhileLoading()
        case .loaded:
            if player.state == .ended {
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
        player.queueLoader.cancelPendingAdvance()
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
        player.queueLoader.cancelPendingAdvance()
        if player.currentTrack != nil, player.duration > 0, time >= player.duration - 0.5 {
            await self.trackEnded()
            return
        }
        switch player.binding {
        case .idle: return
        case .deferred:
            player.binding = .deferred(resumeAt: time)
            if player.state == .ended {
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
            guard player.currentEpisode == nil, let track = player.currentTrack,
                  await player.queueLoader.loadRadio(seed: track, intent: intent) else { return }
        }
        guard player.queueEntryIDOwningCurrentPlayback != nil || player.hasNoLoadedMusicPlayback else { return }
        await self.advanceInQueue(intent: intent, fromUser: true)
    }

    func previous() async {
        let player = self.player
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
        let index = player.activePlaybackQueueIndex ?? player.currentIndex
        guard player.queueEntryIDOwningCurrentPlayback != nil, let entry = player.queueEntries[safe: index - 1] else {
            await self.seek(to: 0)
            return
        }
        self.start(Item(song: entry.song, entryID: entry.id, episode: nil))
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
        player.currentTrack = nil
        player.currentEpisode = nil
        player.playingEntryID = nil
        player.progress = 0
        player.duration = 0
        player.isShowingAd = false
        player.webSync.pendingAirPlayPicker = nil
        player.webSync.resetLoad()
        player.lyricsTimeline.resetPlayback()
        player.library.trackDidChange(nil)
        player.nowPlayingTracklistProvider?.update(track: nil, duration: 0)
    }
}

private extension MusicTransport {
    func advanceInQueue(intent: MusicPlaybackIntent, fromUser: Bool) async {
        let player = self.player
        let source = player.playingEntryID
        var target = player.hasNoLoadedMusicPlayback ? player.playbackQueue.current : player.playbackQueue.entry(after: source, wrapping: player.repeatMode == .all)
        if target == nil {
            _ = await player.queueLoader.fetchMixContinuation(intent: intent)
            target = player.playbackQueue.entry(after: source, wrapping: player.repeatMode == .all)
        }
        guard !Task.isCancelled, player.acceptsMusicPlaybackIntent(intent), player.playingEntryID == source else { return }
        let playing = (fromUser && self.playNextIntent == intent) || player.binding.wantsPlayback
        guard let entry = target else {
            player.queueLoader.endQueue(continuingWhenSongsArrive: playing)
            return
        }
        if player.nativeAudio != nil, entry.id == player.playingEntryID {
            self.restartInPlace(playing: playing)
        } else {
            if let current = player.playingEntryID {
                self.backStack.append(current)
            }
            self.start(Item(song: entry.song, entryID: entry.id, episode: nil), playing: playing)
        }
        await player.queueLoader.queueDidAdvance(intent: intent)
    }

    func restartInPlace(playing: Bool) {
        let player = self.player
        player.progress = 0
        player.nativeAudio?.endReport()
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
            self.player.state = .paused
        }
    }

    func begin(_ item: Item) {
        let player = self.player
        player.webSync.pendingAirPlayPicker = nil
        player.currentTrack = item.song
        player.currentEpisode = item.episode
        player.playingEntryID = item.entryID
        if let id = item.entryID, let index = player.playbackQueue.index(of: id) {
            player.playbackQueue.select(index)
        }
        player.progress = 0
        player.duration = item.song.duration ?? 0
        player.isShowingAd = false
        player.currentLyricsLineIndex = nil
        player.currentLyricsDisplayTimeMs = nil
        player.lyricsTimeline.resetPlayback()
        player.updateVideoAvailability(hasVideo: item.song.hasVideoContent)
        player.library.trackDidChange(item.song)
        player.presentation.trackDidChange()
        player.nowPlayingTracklistProvider?.update(track: item.song, duration: 0)
    }

    func webVideoId(for song: Song) -> String {
        self.player.showVideo ? song.videoCounterpartId ?? song.videoId : song.videoId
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
