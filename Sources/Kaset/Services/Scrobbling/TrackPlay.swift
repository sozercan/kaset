import Foundation

struct TrackPlay {
    enum Detection {
        case idle
        case parsing(Task<MixTracklist?, Never>)
        case parsed(MixTracklist?)
    }

    enum Kind {
        case pending
        case provisional
        case regular
        case mix(MixTracklist)
    }

    struct Announcement {
        let key: String
        let track: ScrobbleTrack
    }

    static let mixMinimumDuration: TimeInterval = 600

    let id = UUID()
    var song: Song
    var history: PlaybackHistory
    var requiredObservation: Int?
    var playerDuration: TimeInterval?
    var detection = Detection.idle
    var enqueued: Set<String> = []
    var announced: String?
    let graceDeadline: ContinuousClock.Instant

    var songDuration: TimeInterval? {
        self.song.duration.flatMap { $0 > 0 ? $0 : nil }
    }

    var videoDuration: TimeInterval? {
        self.songDuration ?? self.playerDuration
    }

    var graceElapsed: Bool {
        ContinuousClock.now >= self.graceDeadline
    }

    var needsParse: Bool {
        guard case .idle = self.detection else { return false }
        if let songDuration {
            return songDuration > Self.mixMinimumDuration
        }
        return (self.playerDuration ?? 0) > Self.mixMinimumDuration || self.graceElapsed
    }

    func matches(_ track: Song) -> Bool {
        track.videoId == self.song.videoId
            && track.title == self.song.title
            && track.artistsDisplay == self.song.artistsDisplay
    }

    func kind(hasParser: Bool, finalizing: Bool) -> Kind {
        guard hasParser else { return .regular }
        if let songDuration, songDuration <= Self.mixMinimumDuration {
            return .regular
        }
        guard case let .parsed(result) = self.detection else { return .pending }
        guard let tracklist = result else { return .regular }
        let provesMix = (tracklist.knownDurationLowerBound ?? 0) > Self.mixMinimumDuration
        if self.songDuration != nil || (self.playerDuration ?? 0) > Self.mixMinimumDuration || provesMix {
            return .mix(tracklist)
        }
        if finalizing {
            return self.playerDuration == nil ? .mix(tracklist) : .regular
        }
        return self.graceElapsed ? .provisional : .pending
    }

    func scrobbles(for kind: Kind, thresholds: ScrobbleThresholds) -> [String: ScrobbleTrack] {
        switch kind {
        case .pending, .provisional:
            return [:]
        case .regular:
            let plays = self.history.plays(duration: self.videoDuration, thresholds: thresholds)
            var result: [String: ScrobbleTrack] = [:]
            for (index, play) in plays.enumerated()
                where thresholds.isMet(playTime: play.playTime, duration: self.videoDuration)
            {
                result["track-\(index)@\(play.start.timeIntervalSince1970)"] = self.scrobble(at: play.start)
            }
            return result
        case let .mix(tracklist):
            var result: [String: ScrobbleTrack] = [:]
            for entry in self.mixCredits(tracklist, thresholds: thresholds) {
                for credit in entry.scrobbled {
                    result["\(entry.entry.id)@\(credit.start.timeIntervalSince1970)"] = self.scrobble(entry, at: credit.start)
                }
            }
            return result
        }
    }

    func announcement(for kind: Kind, progress: TimeInterval, thresholds: ScrobbleThresholds) -> Announcement? {
        switch kind {
        case .pending:
            return nil
        case .provisional, .regular:
            let plays = self.history.plays(duration: self.videoDuration, thresholds: thresholds)
            let start = plays.last?.start ?? self.history.startedAt
            return Announcement(key: "track-\(plays.count)", track: ScrobbleTrack(from: self.song, timestamp: start))
        case let .mix(tracklist):
            guard let entry = tracklist.entry(at: progress),
                  let credits = self.mixCredits(tracklist, thresholds: thresholds).first(where: { $0.entry.id == entry.id })
            else { return nil }
            let start = credits.current?.start ?? Date()
            return Announcement(key: "\(entry.id)-\(credits.replayCount)", track: self.scrobble(credits, at: start))
        }
    }

    private func mixCredits(_ tracklist: MixTracklist, thresholds: ScrobbleThresholds) -> [MixCredits] {
        var mixThresholds = thresholds
        mixThresholds.allowsUnknownDuration = true
        return MixCredits.all(
            in: tracklist,
            history: self.history,
            videoDuration: self.videoDuration,
            thresholds: mixThresholds
        )
    }

    private func scrobble(at start: Date) -> ScrobbleTrack {
        ScrobbleTrack(
            title: self.song.title,
            artist: self.song.artistsDisplay,
            album: self.song.album?.title,
            duration: self.videoDuration,
            timestamp: start,
            videoId: self.song.videoId
        )
    }

    private func scrobble(_ credits: MixCredits, at start: Date) -> ScrobbleTrack {
        ScrobbleTrack(
            title: credits.entry.title,
            artist: credits.entry.artist ?? self.song.artistsDisplay,
            duration: credits.duration,
            timestamp: start,
            videoId: self.song.videoId
        )
    }
}
