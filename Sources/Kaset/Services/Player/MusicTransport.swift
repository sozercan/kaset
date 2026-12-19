import Foundation

@MainActor
final class MusicTransport {
    struct Item: Equatable {
        let song: Song
        let entryID: UUID?
        let episode: ArtistEpisode?
    }

    private unowned let player: PlayerService
    private var backStack: [UUID] = []
    private var metadataTask: Task<Void, Never>?
    private var autoMixedEntryID: UUID?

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
        self.issueLoad(at: startAt ?? 0, playing: playing)
    }

    func adopt(_ entry: QueueEntry, token: String) {
        guard let current = self.player.playingEntryID else { return }
        self.backStack.append(current)
        self.begin(Item(song: entry.song, entryID: entry.id, episode: nil))
        self.player.binding = .loaded(MusicWebLoad(videoId: entry.song.videoId, startAt: 0, wantsPlayback: true, token: token))
        self.player.state = .playing
        self.afterTrackChange()
        Task { [player = self.player] in await player.queueLoader.queueDidAdvance(intent: player.currentMusicPlaybackIntent) }
    }

    func present(_ item: Item, progress: TimeInterval, duration: TimeInterval, ended: Bool) {
        let player = self.player
        self.begin(item)
        player.duration = max(duration, item.song.duration ?? 0)
        player.progress = player.duration > 0 ? min(max(progress, 0), player.duration) : max(progress, 0)
        player.binding = .deferred(resumeAt: player.progress)
        player.state = ended ? .ended : .paused
        player.nowPlayingTracklistProvider?.update(track: item.song, duration: duration)
        player.localPlayer.stop()
        player.webPlayer.pause()
        self.afterTrackChange()
    }

    func reload(at position: TimeInterval, playing: Bool) {
        guard self.player.currentTrack != nil else { return }
        self.issueLoad(at: position, playing: playing)
    }

    func syncVideoRecording() {
        let player = self.player
        guard let track = player.currentTrack, let load = player.binding.load, load.videoId != self.webVideoId(for: track),
              load.videoId == track.videoId || load.videoId == track.videoCounterpartId
        else { return }
        guard player.state != .ended else {
            player.binding = .deferred(resumeAt: 0)
            return
        }
        self.issueLoad(at: player.progress, playing: load.wantsPlayback)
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
            self.issueLoad(at: player.state == .ended ? 0 : resumeAt, playing: true)
        case .loading:
            player.binding = player.binding.settingPlayback(true)
            player.state = .loading
        case .loaded:
            if player.localPlayer.isActive {
                if player.state == .ended {
                    player.localPlayer.seek(to: 0)
                    player.progress = 0
                }
                player.binding = player.binding.settingPlayback(true)
                player.localPlayer.play()
                player.state = .playing
            } else {
                if player.state == .ended {
                    player.webPlayer.seek(to: 0)
                    player.progress = 0
                }
                player.binding = player.binding.settingPlayback(true)
                player.webPlayer.play()
            }
        }
    }

    func pause() {
        let player = self.player
        player.binding = player.binding.settingPlayback(false)
        if player.state != .ended, player.state != .idle {
            player.state = .paused
        }
        if player.localPlayer.isActive {
            player.localPlayer.pause()
        } else {
            player.webPlayer.pause()
        }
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
        player.session.save()
    }

    func setVolume(_ value: Double) {
        self.player.volume = min(1, max(0, value))
        self.player.webPlayer.setVolume(self.player.volume)
        self.player.localPlayer.setVolume(self.player.volume)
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

    func next() async {
        let intent = self.player.beginMusicPlaybackIntent()
        await self.advance(intent: intent, fromUser: true)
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

    func checkAutoMix() {
        let player = self.player
        let settings = SettingsManager.shared
        guard settings.autoMixEnabled,
              player.isPlaying,
              player.repeatMode != .one,
              !player.isShowingAd,
              let currentEntryID = player.queueEntryIDOwningCurrentPlayback,
              self.autoMixedEntryID != currentEntryID,
              player.duration > settings.autoMixDuration + 2,
              player.progress >= player.duration - settings.autoMixDuration
        else { return }

        let wraps = player.repeatMode == .all
        guard let source = player.activePlaybackQueueIndex,
              let nextIndex = player.playbackQueue.index(after: source, wrapping: wraps),
              let nextEntry = player.queueEntries[safe: nextIndex],
              nextEntry.song.videoId != player.currentTrack?.videoId
        else { return }

        self.autoMixedEntryID = currentEntryID
        if player.localPlayer.isActive,
           !player.showVideo,
           let nextURL = player.localAudioURLProvider(nextEntry.song.videoId)
        {
            self.backStack.append(currentEntryID)
            self.begin(Item(song: nextEntry.song, entryID: nextEntry.id, episode: nil))
            if player.localPlayer.crossfadeTo(
                url: nextURL,
                videoId: nextEntry.song.videoId,
                duration: settings.autoMixDuration,
                volume: player.volume
            ) {
                let load = MusicWebLoad(videoId: nextEntry.song.videoId, startAt: 0, wantsPlayback: true)
                player.binding = .loaded(load)
                player.state = .playing
                player.webSync.reset()
                self.afterTrackChange()
                let intent = player.currentMusicPlaybackIntent
                Task { await player.queueLoader.queueDidAdvance(intent: intent) }
                return
            }
        }
        let intent = player.currentMusicPlaybackIntent
        Task { await self.advanceInQueue(intent: intent, playing: true) }
    }

    func trackEnded() async {
        let player = self.player
        if player.repeatMode == .one, player.currentTrack != nil {
            self.restartInPlace(playing: player.binding.wantsPlayback)
            return
        }
        guard player.queueEntryIDOwningCurrentPlayback != nil else {
            self.markEnded()
            return
        }
        await self.advance(intent: player.currentMusicPlaybackIntent, fromUser: false)
    }

    func markEnded() {
        let player = self.player
        player.binding = player.binding.settingPlayback(false)
        player.state = .ended
        player.progress = player.duration
        player.webPlayer.pause()
        player.session.save()
    }

    func stop() {
        let player = self.player
        player.beginMusicPlaybackIntent()
        self.metadataTask?.cancel()
        player.localPlayer.stop()
        player.webPlayer.pause()
        player.binding = .idle
        player.state = .idle
        player.currentTrack = nil
        player.currentEpisode = nil
        player.playingEntryID = nil
        player.progress = 0
        player.duration = 0
        player.isShowingAd = false
        player.webSync.reset()
        player.lyricsTimeline.resetPlayback()
        player.library.trackDidChange(nil)
        player.nowPlayingTracklistProvider?.update(track: nil, duration: 0)
    }
}

private extension MusicTransport {
    func advance(intent: MusicPlaybackIntent, fromUser: Bool) async {
        let player = self.player
        let ownsQueue = player.queueEntryIDOwningCurrentPlayback != nil || player.hasNoLoadedMusicPlayback
        if ownsQueue, !player.playbackQueue.isEmpty {
            await self.advanceInQueue(intent: intent, playing: fromUser || player.binding.wantsPlayback)
            return
        }
        guard fromUser, player.currentEpisode == nil, player.playbackQueue.isEmpty, let track = player.currentTrack else {
            if !fromUser {
                self.markEnded()
            }
            return
        }
        guard await player.queueLoader.loadRadio(seed: track, intent: intent), player.acceptsMusicPlaybackIntent(intent) else { return }
        await self.advanceInQueue(intent: intent, playing: true)
    }

    func advanceInQueue(intent: MusicPlaybackIntent, playing: Bool) async {
        let player = self.player
        let wraps = player.repeatMode == .all
        let source = player.activePlaybackQueueIndex ?? player.currentIndex
        var target = player.hasNoLoadedMusicPlayback ? source : player.playbackQueue.index(after: source, wrapping: wraps)
        if target == nil, await player.queueLoader.fetchMixContinuation(intent: intent) {
            target = player.playbackQueue.index(after: source, wrapping: wraps)
        }
        guard player.acceptsMusicPlaybackIntent(intent) else { return }
        guard let target, let entry = player.queueEntries[safe: target] else {
            self.markEnded()
            return
        }
        if let current = player.playingEntryID {
            self.backStack.append(current)
        }
        self.start(Item(song: entry.song, entryID: entry.id, episode: nil), playing: playing)
        await player.queueLoader.queueDidAdvance(intent: intent)
    }

    func restartInPlace(playing: Bool) {
        let player = self.player
        player.state = playing ? .playing : .paused
        player.progress = 0
        if case .deferred = player.binding {
            player.binding = .deferred(resumeAt: 0)
            return
        }
        player.binding = player.binding.settingPlayback(playing)
        if player.localPlayer.isActive {
            player.localPlayer.seek(to: 0)
            if playing {
                player.localPlayer.play()
            } else {
                player.localPlayer.pause()
            }
        } else {
            player.webPlayer.seek(to: 0)
            if playing {
                player.webPlayer.play()
            } else {
                player.webPlayer.pause()
            }
        }
    }

    func seekLoaded(to time: TimeInterval) {
        if self.player.localPlayer.isActive {
            self.player.localPlayer.seek(to: time)
        } else {
            self.player.webPlayer.seek(to: time)
        }
        self.player.progress = time
        self.player.lyricsTimeline.seek(to: time)
        if self.player.state == .ended {
            self.player.state = .paused
        }
    }

    func begin(_ item: Item) {
        let player = self.player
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

    func issueLoad(at startAt: TimeInterval, playing: Bool) {
        let player = self.player
        guard let track = player.currentTrack else { return }
        if !player.showVideo,
           let localURL = player.localAudioURLProvider(track.videoId),
           player.localPlayer.load(url: localURL, videoId: track.videoId, startAt: startAt, playing: playing, volume: player.volume)
        {
            player.webPlayer.pause()
            let load = MusicWebLoad(videoId: track.videoId, startAt: startAt, wantsPlayback: playing)
            player.binding = .loaded(load)
            player.progress = startAt
            player.state = playing ? .playing : .paused
            player.webSync.reset()
            self.afterTrackChange()
            return
        }
        player.localPlayer.stop()
        let load = MusicWebLoad(videoId: self.webVideoId(for: track), startAt: startAt, wantsPlayback: playing)
        player.binding = .loading(load)
        player.progress = startAt
        player.state = playing ? .loading : .paused
        player.webSync.reset()
        player.webPlayer.load(load)
        self.afterTrackChange()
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
        player.session.save()
    }
}
