import Foundation

enum NowPlaying: Equatable {
    case queued(UUID)
    case standalone(QueueEntry)

    static func standalone(_ song: Song) -> NowPlaying {
        .standalone(QueueEntry(song: song))
    }

    var id: UUID {
        switch self {
        case let .queued(id): id
        case let .standalone(entry): entry.id
        }
    }

    var queuedID: UUID? {
        guard case let .queued(id) = self else { return nil }
        return id
    }

    func isSameItem(as other: NowPlaying) -> Bool {
        if case let .standalone(lhs) = self, case let .standalone(rhs) = other {
            return lhs.song.videoId == rhs.song.videoId
                && (lhs.song.isEpisode || !rhs.song.isEpisode) && (lhs.song.isLive || !rhs.song.isLive)
        }
        return self == other
    }

    func following(_ queue: PlaybackQueue, from previous: PlaybackQueue) -> NowPlaying {
        switch self {
        case let .queued(id):
            guard queue.entry(id: id) == nil, let removed = previous.entry(id: id) else { return self }
            return .standalone(removed)
        case let .standalone(entry):
            return queue.entry(id: entry.id) == nil ? self : .queued(entry.id)
        }
    }
}

extension PlayerService {
    var resumePosition: TimeInterval {
        self.state == .ended || self.isCurrentItemLive ? 0 : self.progress
    }

    var playingEntry: QueueEntry? {
        switch self.nowPlaying {
        case let .queued(id): self.playbackQueue.entry(id: id)
        case let .standalone(entry): entry
        case nil: nil
        }
    }

    var currentTrack: Song? {
        self.playingEntry?.song
    }

    var currentTrackHasVideo: Bool {
        (UITestConfig.isUITestMode && UITestConfig.environmentValue(for: UITestConfig.mockHasVideoKey) == "true") || self.currentTrack?.hasVideoContent ?? false
    }

    var queueEntryIDOwningCurrentPlayback: UUID? {
        self.nowPlaying?.queuedID
    }

    var activePlaybackQueueIndex: Int? {
        self.queueEntryIDOwningCurrentPlayback.flatMap(self.playbackQueue.index(of:))
    }

    var isCurrentItemLive: Bool {
        self.currentTrack?.isLive ?? false
    }

    var canSkipForward: Bool {
        !self.playbackQueue.isEmpty || self.currentTrack?.isEpisode != true
    }

    var canSkipBackward: Bool {
        !self.isCurrentItemLive
    }
}
