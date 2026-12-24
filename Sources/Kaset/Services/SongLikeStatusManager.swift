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
        let tasks: [Task<LikeStatus, Never>]
    }

    static let shared = SongLikeStatusManager()

    private(set) var activeAccountID = Principal.nobody.scopeID
    private(set) var statuses: [String: LikeStatus] = [:]
    private var libraryStates: [String: SongLibraryState] = [:]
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

    func setActiveAccountID(_ accountID: String) {
        guard accountID != self.activeAccountID else { return }
        self.clearCache()
        self.activeAccountID = accountID
    }

    func status(for videoId: String) -> LikeStatus? {
        self.statuses[videoId]
    }

    func status(for song: Song) -> LikeStatus? {
        self.statuses[song.videoId]
    }

    func library(for videoId: String) -> SongLibraryState? {
        self.libraryStates[videoId]
    }

    func setLibrary(_ state: SongLibraryState, for videoId: String) {
        self.libraryStates[videoId] = state
    }

    func fill(_ likes: [String: LikeStatus]) {
        self.statuses.merge(likes) { known, _ in known }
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
        client overrideClient: (any YTMusicClientProtocol)? = nil
    ) -> Task<LikeStatus, Never> {
        let videoId = song.videoId
        guard accountID.map({ $0 == self.activeAccountID }) ?? true, let client = overrideClient ?? self.client else {
            let current = self.status(for: song) ?? .indifferent
            return Task { current }
        }
        let previous = self.pending[videoId]
        let id = UUID()
        let confirmed = previous.map(\.confirmed) ?? self.status(for: song)
        self.apply(status, to: song)
        let task = Task { await self.send(song, status, id: id, client: client, after: previous?.tasks.last) }
        self.pending[videoId] = PendingRating(id: id, song: song, confirmed: confirmed, tasks: (previous?.tasks ?? []) + [task])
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
        self.pending.values.flatMap(\.tasks).forEach { $0.cancel() }
        self.pending.removeAll()
        self.statuses.removeAll()
        self.libraryStates.removeAll()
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
        self.likedOverlay.apply(to: tracks)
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
            if status == .like, Self.needsMetadata(song), let fullSong = try? await client.getSong(videoId: videoId).song,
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
        song.title == nil || song.artists.isEmpty
    }
}
