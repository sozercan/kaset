import Foundation
@testable import Kaset

@MainActor
final class MockPlayerService: PlayerServiceProtocol {
    var state: PlayerService.PlaybackState = .idle
    var currentTrack: Song?
    var shuffleEnabled = false
    var queue: [Song] = []
    var currentIndex = 0

    var activePlaybackQueueIndex: Int? {
        guard let currentTrack, self.queue[safe: self.currentIndex]?.videoId == currentTrack.videoId else { return nil }
        return self.currentIndex
    }

    var isPlaying: Bool {
        self.state.isPlaying
    }

    private(set) var nextCallCount = 0
    private(set) var clearQueueCallCount = 0
    private(set) var appendToQueueCallCount = 0
    private(set) var playQueueCallCount = 0
    private(set) var ratings: [LikeStatus] = []
    private var intent = MusicPlaybackIntent()
    private var reservationID: UUID?
    private var queueMutation = UUID()

    func pause() async {
        self.takeOwnership()
        self.state = .paused
    }

    func resume() async {
        self.takeOwnership()
        self.state = .playing
    }

    func next() async {
        self.takeOwnership()
        self.nextCallCount += 1
    }

    func previous() async {
        self.takeOwnership()
    }

    func toggleShuffle() {
        self.takeOwnership()
        self.shuffleEnabled.toggle()
    }

    func stop() async {
        self.takeOwnership()
        self.queueMutation = UUID()
        self.state = .idle
        self.currentTrack = nil
    }

    func reserveMusicPlaybackIntent() -> MusicPlaybackReservation {
        let reservation = MusicPlaybackReservation(
            intent: self.intent,
            queueMutation: self.queueMutation,
            queueEntryID: nil,
            videoID: self.currentTrack?.videoId
        )
        self.reservationID = reservation.id
        return reservation
    }

    func acceptsMusicPlaybackReservation(_ reservation: MusicPlaybackReservation) -> Bool {
        reservation.intent == self.intent && reservation.id == self.reservationID
            && reservation.videoID == self.currentTrack?.videoId
    }

    func claimMusicPlaybackIntent(_ reservation: MusicPlaybackReservation) -> MusicPlaybackIntent? {
        guard reservation.intent == self.intent, reservation.id == self.reservationID else { return nil }
        self.takeOwnership()
        return self.intent
    }

    func acceptsMusicPlaybackIntent(_ intent: MusicPlaybackIntent) -> Bool {
        intent == self.intent
    }

    func reserveQueueMutation() -> UUID {
        self.queueMutation
    }

    func acceptsQueueMutation(_ token: UUID) -> Bool {
        token == self.queueMutation
    }

    func playQueue(_ songs: [Song], startingAt index: Int) async {
        self.takeOwnership()
        _ = await self.playQueue(songs, startingAt: index, deferringSmartShuffleFill: false, intent: self.intent)
    }

    func playQueue(
        _ songs: [Song],
        startingAt index: Int,
        deferringSmartShuffleFill: Bool,
        intent: MusicPlaybackIntent
    ) async -> UUID? {
        guard self.acceptsMusicPlaybackIntent(intent), !songs.isEmpty else { return nil }
        self.queueMutation = UUID()
        self.playQueueCallCount += 1
        self.queue = songs
        self.currentIndex = min(max(index, 0), songs.count - 1)
        self.currentTrack = songs[safe: self.currentIndex]
        self.state = .playing
        return deferringSmartShuffleFill ? self.queueMutation : nil
    }

    func clearQueue() {
        self.takeOwnership()
        self.queueMutation = UUID()
        self.clearQueueCallCount += 1
        self.queue = self.currentTrack.map { [$0] } ?? []
        self.currentIndex = 0
    }

    func shuffleQueue() {
        self.takeOwnership()
        self.queue.reverse()
    }

    func appendToQueue(_ songs: [Song]) {
        self.appendToQueueCallCount += 1
        self.queue.append(contentsOf: songs)
    }

    func likeCurrentTrack() {
        self.ratings.append(.like)
    }

    func dislikeCurrentTrack() {
        self.ratings.append(.dislike)
    }

    private func takeOwnership() {
        self.intent = MusicPlaybackIntent()
        self.reservationID = nil
    }
}
