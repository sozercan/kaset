import Foundation

@MainActor
extension PlayerService {
    static func nativeVideoAvailability(for song: Song) -> Bool {
        song.musicVideoType?.hasVideoContent ?? song.hasVideo ?? false
    }

    func syncVideoAvailabilityWithCurrentTrack() {
        let hasVideo = self.currentTrack.map(Self.nativeVideoAvailability(for:)) ?? false
        self.updateVideoAvailability(hasVideo: hasVideo)
    }

    func needsNativePlaybackMetadata(_ song: Song) -> Bool {
        song.feedbackTokens == nil
    }

    func scheduleObservedTrackMetadataFetchIfNeeded(queueOwner: MusicQueueMetadataOwner) {
        self.observedTrackMetadataFetchTask?.cancel()
        self.observedTrackMetadataFetchTask = nil
        guard let track = self.currentTrack, self.needsNativePlaybackMetadata(track) else { return }
        let videoId = track.videoId
        self.observedTrackMetadataFetchTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.currentTrack?.videoId == videoId else { return }
            await self.fetchSongMetadata(videoId: videoId, queueOwner: queueOwner)
        }
    }

    func applySyncedLyricsOutput(_ output: SyncedLyricsTimeline.Output) {
        if self.currentLyricsLineIndex != output.lineIndex {
            self.currentLyricsLineIndex = output.lineIndex
        }
        if self.currentLyricsDisplayTimeMs != output.displayTimeMs {
            self.currentLyricsDisplayTimeMs = output.displayTimeMs
        }
    }

    func startSyncedLyricsTimeline(lineRanges: [SyncedLyricLineRange]) {
        let trackVideoIds: Set<String> = self.currentTrack.map { [$0.videoId, $0.preferredAudioVideoId] } ?? []
        self.syncedLyricsTimeline.start(lineRanges: lineRanges, trackVideoIds: trackVideoIds)
    }
}
