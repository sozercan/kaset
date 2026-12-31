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

    @Test("Keeps a track until every service has it, without sending it twice")
    func flushToSeveralServices() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let working = MockScrobbleService(serviceName: "Working")
        let failing = MockScrobbleService(serviceName: "Failing")
        failing.scrobbleError = ScrobbleError.serviceUnavailable
        let queue = ScrobbleQueue(directory: self.directory)
        queue.enqueue(ScrobbleTrack(title: "Song", artist: "Artist"))
        await queue.flush(to: [working, failing])
        #expect(queue.count == 1)

        failing.scrobbleError = nil
        let reloaded = ScrobbleQueue(directory: self.directory)
        await reloaded.flush(to: [working, failing])
        #expect(working.scrobbledBatches.count == 1)
        #expect(failing.scrobbledBatches.count == 2)
        #expect(reloaded.isEmpty)
    }

    @Test("Stops waiting for a service that was turned off")
    func flushAfterServiceRemoved() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let working = MockScrobbleService(serviceName: "Working")
        let failing = MockScrobbleService(serviceName: "Failing")
        failing.scrobbleError = ScrobbleError.serviceUnavailable
        let queue = ScrobbleQueue(directory: self.directory)
        queue.enqueue(ScrobbleTrack(title: "Song", artist: "Artist"))
        await queue.flush(to: [working, failing])
        await queue.flush(to: [])
        #expect(queue.count == 1)
        await queue.flush(to: [working])
        #expect(working.scrobbledBatches.count == 1)
        #expect(queue.isEmpty)
    }

    @Test("Keeps tracks for a service that needs reconnecting")
    func waitingService() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let working = MockScrobbleService(serviceName: "Working")
        let expired = MockScrobbleService(serviceName: "Expired")
        let queue = ScrobbleQueue(directory: self.directory)
        queue.enqueue(ScrobbleTrack(title: "Song", artist: "Artist"))
        await queue.flush(to: [working]) { ["Working", "Expired"] }
        #expect(queue.count == 1)
        await queue.flush(to: [working, expired])
        #expect(working.scrobbledBatches.count == 1)
        #expect(expired.scrobbledBatches.count == 1)
        #expect(queue.isEmpty)
    }

    @Test("Drops tracks a service permanently rejects")
    func permanentRejection() async {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        let service = MockScrobbleService()
        service.rejectedTitles = ["Rejected"]
        service.rejectsPermanently = true
        let queue = ScrobbleQueue(directory: self.directory)
        queue.enqueue(ScrobbleTrack(title: "Rejected", artist: "Artist"))
        await queue.flush(to: [service])
        #expect(queue.isEmpty)
    }

    @Test("Loads queues saved before delivery was tracked per service")
    func legacyFile() throws {
        defer { try? FileManager.default.removeItem(at: self.directory) }
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        let track = ScrobbleTrack(title: "Song", artist: "Artist", timestamp: Date(timeIntervalSince1970: 1_700_000_000))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        try encoder.encode([track]).write(to: self.directory.appending(path: "scrobble-queue.json"))
        #expect(ScrobbleQueue(directory: self.directory).pendingTracks == [track])
    }

    @Test("Builds scrobble tracks from songs")
    func trackFromSong() {
        let song = TestFixtures.makeSong(id: "v", title: "Song", artistName: "Artist", duration: 200)
        let track = ScrobbleTrack(from: song, timestamp: Date(timeIntervalSince1970: 1))
        #expect([track.title, track.artist, track.videoId] == ["Song", "Artist", "v"])
        #expect(track.duration == 200)
        #expect(track.album == nil)
    }
}
