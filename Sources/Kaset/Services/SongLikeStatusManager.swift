import Foundation
import Observation

struct LikeStatusEvent: Equatable {
    let videoId: String
    let status: LikeStatus
    let song: Song?
    let id = UUID()

    static func == (lhs: LikeStatusEvent, rhs: LikeStatusEvent) -> Bool {
        lhs.id == rhs.id
    }
}

struct LikeStatusEventBatch: Equatable {
    let accountID: String
    let events: [LikeStatusEvent]
    let id = UUID()

    static func == (lhs: LikeStatusEventBatch, rhs: LikeStatusEventBatch) -> Bool {
        lhs.id == rhs.id
    }
}

@MainActor
@Observable
final class SongLikeStatusManager {
    private struct PendingRating {
        let id: UUID
        let song: Song
        var confirmed: LikeStatus?
        let task: Task<LikeStatus, Never>
    }

    static let shared = SongLikeStatusManager()
    static let guestAccountID = "guest"

    private(set) var activeAccountID = "primary"
    private(set) var statuses: [String: LikeStatus] = [:]
    private(set) var lastLikeEvent: LikeStatusEvent?
    private(set) var lastLikeEventBatch: LikeStatusEventBatch?
    private var likedOverlay = OptimisticOverlay<Song> { [$0.videoId] }
    @ObservationIgnored private var pending: [String: PendingRating] = [:]
    @ObservationIgnored private var latestRatingIDs: [String: UUID] = [:]
    @ObservationIgnored private var client: (any YTMusicClientProtocol)?

    var currentClient: (any YTMusicClientProtocol)? {
        self.client
    }

    func setClient(_ client: (any YTMusicClientProtocol)?) {
        self.client = client
    }

    func setActiveAccountID(_ accountID: String?) {
        let resolved = accountID ?? "primary"
        guard resolved != self.activeAccountID else { return }
        self.clearCache()
        self.activeAccountID = resolved
    }

    func status(for videoId: String) -> LikeStatus? {
        self.statuses[videoId]
    }

    func status(for song: Song) -> LikeStatus? {
        self.statuses[song.videoId] ?? song.likeStatus
    }

    func isLiked(_ song: Song) -> Bool {
        self.status(for: song) == .like
    }

    func isDisliked(_ song: Song) -> Bool {
        self.status(for: song) == .dislike
    }

    func hasPendingRating(for videoId: String) -> Bool {
        self.pending[videoId] != nil
    }

    func ratingRevision(for videoId: String, accountID: String? = nil) -> UUID? {
        guard accountID.map({ $0 == self.activeAccountID }) ?? true else { return nil }
        return self.latestRatingIDs[videoId]
    }

    @discardableResult
    func enqueueRating(
        _ song: Song,
        status: LikeStatus,
        accountID: String? = nil,
        client overrideClient: (any YTMusicClientProtocol)? = nil,
        visibleBaseline: LikeStatus? = nil
    ) -> Task<LikeStatus, Never> {
        let videoId = song.videoId
        guard accountID.map({ $0 == self.activeAccountID }) ?? true, let client = overrideClient ?? self.client else {
            let current = self.status(for: song) ?? .indifferent
            return Task { current }
        }
        if let visibleBaseline, self.pending[videoId] == nil {
            self.statuses[videoId] = visibleBaseline
        }
        let previous = self.pending[videoId]
        let id = UUID()
        let confirmed = previous.map(\.confirmed) ?? self.status(for: song)
        self.apply(status, to: song)
        let task = Task { await self.send(song, status, id: id, client: client, after: previous?.task) }
        self.pending[videoId] = PendingRating(id: id, song: song, confirmed: confirmed, task: task)
        self.latestRatingIDs[videoId] = id
        return task
    }

    @discardableResult
    func setStatus(_ status: LikeStatus, for videoId: String) -> Bool {
        guard self.pending[videoId] == nil else { return false }
        self.statuses[videoId] = status
        self.likedOverlay.discard([videoId])
        return true
    }

    func clearCache() {
        self.invalidateSession(clearsActiveCache: true)
    }

    func invalidateSession(clearsActiveCache: Bool = true) {
        let ratings = self.pending.values
        self.pending.removeAll()
        ratings.forEach { $0.task.cancel() }
        guard clearsActiveCache else {
            self.publish(ratings.map { self.restore($0.confirmed, song: $0.song) })
            return
        }
        self.statuses.removeAll()
        self.latestRatingIDs.removeAll()
        self.likedOverlay.discardAll()
        self.lastLikeEvent = nil
        self.lastLikeEventBatch = nil
    }

    func beginLikedMusicLoad() {
        self.likedOverlay.discardAll(except: Set(self.pending.keys))
    }

    func recordLikedTracks(_ tracks: [Song]) {
        for track in tracks where self.pending[track.videoId] == nil
            && self.likedOverlay.membership(of: [track.videoId]) == nil
        {
            self.statuses[track.videoId] = .like
        }
    }

    func likedMusicTracks(from tracks: [Song]) -> [Song] {
        self.likedOverlay.apply(to: tracks).map { song in
            var liked = song
            liked.likeStatus = .like
            return liked
        }
    }

    private func send(
        _ song: Song,
        _ status: LikeStatus,
        id: UUID,
        client: any YTMusicClientProtocol,
        after previous: Task<LikeStatus, Never>?
    ) async -> LikeStatus {
        _ = await previous?.value
        let videoId = song.videoId
        do {
            try Task.checkCancellation()
            try await client.rateSong(videoId: videoId, rating: status)
            try Task.checkCancellation()
            self.pending[videoId]?.confirmed = status
            if status == .like, Self.needsMetadata(song), let fullSong = try? await client.getSong(videoId: videoId),
               self.pending[videoId]?.id == id, !Self.needsMetadata(fullSong)
            {
                self.likedOverlay.add(fullSong)
            }
            if self.pending[videoId]?.id == id {
                self.pending[videoId] = nil
            }
            return self.statuses[videoId] ?? status
        } catch {
            guard let rating = self.pending[videoId], rating.id == id else {
                return self.statuses[videoId] ?? .indifferent
            }
            DiagnosticsLogger.api.error("Failed to rate song: \(error.localizedDescription)")
            self.pending[videoId] = nil
            self.publish([self.restore(rating.confirmed, song: song)])
            return rating.confirmed ?? .indifferent
        }
    }

    private func apply(_ status: LikeStatus, to song: Song) {
        self.statuses[song.videoId] = status
        switch status {
        case .like where Self.needsMetadata(song):
            self.likedOverlay.discard([song.videoId])
        case .like:
            self.likedOverlay.add(song)
        case .indifferent, .dislike:
            self.likedOverlay.remove([song.videoId])
        }
        self.publish([LikeStatusEvent(videoId: song.videoId, status: status, song: song)])
    }

    private func restore(_ status: LikeStatus?, song: Song) -> LikeStatusEvent {
        self.statuses[song.videoId] = status
        switch status {
        case .like: self.likedOverlay.add(song)
        case nil: self.likedOverlay.discard([song.videoId])
        case .indifferent, .dislike: self.likedOverlay.remove([song.videoId])
        }
        return LikeStatusEvent(videoId: song.videoId, status: status ?? .indifferent, song: song)
    }

    private func publish(_ events: [LikeStatusEvent]) {
        guard let last = events.last else { return }
        self.lastLikeEvent = last
        self.lastLikeEventBatch = LikeStatusEventBatch(accountID: self.activeAccountID, events: events)
    }

    private static func needsMetadata(_ song: Song) -> Bool {
        song.title.isEmpty || song.title == "Loading..."
            || song.artists.allSatisfy { $0.name.isEmpty || $0.name == "Unknown Artist" }
    }
}
