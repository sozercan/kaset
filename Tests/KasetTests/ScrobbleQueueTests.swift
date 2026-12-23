import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct ScrobbleQueueTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ScrobbleQueueTests-\(UUID().uuidString)")

    @Test("Persists queued tracks with their timestamps across instances")
    func persistence() {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let track = ScrobbleTrack(title: "Song", artist: "Artist", album: "Album", duration: 200, timestamp: Date(timeIntervalSince1970: 1_700_000_000), videoId: "v")
        ScrobbleQueue(directory: self.directory).enqueue(track)
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks == [track])
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks.first?.timestamp == track.timestamp)
    }

    @Test("Starts empty when the file is missing or corrupt")
    func corruptFile() throws {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        #expect(ScrobbleQueue(directory: self.directory).isEmpty)
        try Data("not json".utf8).write(to: self.directory.appending(path: "scrobble-queue.json"))
        #expect(ScrobbleQueue(directory: self.directory).isEmpty)
    }

    @Test("Queued plays without an artist or title are dropped so they cannot block the rest")
    func dropsIncompleteTracks() {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let queue = ScrobbleQueue(directory: self.directory)
        queue.enqueue(ScrobbleTrack(title: "No artist", artist: ""))
        queue.enqueue(ScrobbleTrack(title: "", artist: "Artist"))
        queue.enqueue(ScrobbleTrack(title: "Loading...", artist: ""))
        queue.enqueue(ScrobbleTrack(title: "Loading...", artist: "Artist"))
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks.map(\.artist) == ["Artist"])
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks.map(\.title) == ["Loading..."])
    }

    @Test("Flush removes accepted and expired tracks and keeps rejected ones")
    func flush() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let queue = ScrobbleQueue(directory: self.directory)
        for title in ["Accepted", "Rejected"] {
            queue.enqueue(ScrobbleTrack(title: title, artist: "Artist"))
        }
        queue.enqueue(ScrobbleTrack(title: "Expired", artist: "Artist", timestamp: Date().addingTimeInterval(-ScrobbleQueue.maxAge - 60)))
        let service = MockScrobbleService()
        service.rejectedTitles = ["Rejected"]
        await queue.flush(to: [service])
        #expect(service.scrobbledBatches.map { $0.map(\.title) } == [["Accepted", "Rejected"]])
        #expect(queue.pendingTracks.map(\.title) == ["Rejected"])
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks.map(\.title) == ["Rejected"])
    }

    @Test("Flush sends at most one batch and keeps tracks on failure or cancellation")
    func flushBatchAndFailures() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let queue = ScrobbleQueue(directory: self.directory)
        for index in 0 ..< ScrobbleQueue.batchSize + 1 {
            queue.enqueue(ScrobbleTrack(title: "\(index)", artist: "Artist"))
        }
        let service = MockScrobbleService()
        for error in [ScrobbleError.serviceUnavailable, CancellationError()] as [Error] {
            service.scrobbleError = error
            await queue.flush(to: [service])
            #expect(queue.count == ScrobbleQueue.batchSize + 1)
        }
        service.scrobbleError = nil
        await queue.flush(to: [service])
        #expect(service.scrobbledBatches.map(\.count) == [50, 50, 50])
        #expect(queue.pendingTracks.map(\.title) == ["50"])
    }

    @Test("Builds scrobble tracks from songs")
    func trackFromSong() throws {
        let song = TestFixtures.makeSong(id: "v", title: "Song", artistName: "Artist", duration: 200)
        let track = try #require(ScrobbleTrack(song: song, duration: song.duration, timestamp: Date(timeIntervalSince1970: 1)))
        #expect([track.title, track.artist, track.videoId] == ["Song", "Artist", "v"])
        #expect(track.duration == 200)
        #expect(track.album == nil)
        #expect(ScrobbleTrack(song: .unresolved(videoId: "v"), duration: 200, timestamp: Date()) == nil)
        #expect(ScrobbleTrack(song: Song(id: "v", title: "Song", artists: [], videoId: "v"), duration: 200, timestamp: Date()) == nil)
    }
}
