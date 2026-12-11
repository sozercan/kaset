import Foundation
@testable import Kaset

@MainActor
final class MockScrobbleService: ScrobbleServiceProtocol {
    let serviceName = "Mock"
    var authState: ScrobbleAuthState = .connected(username: "mockuser")
    var scrobbleError: Error?
    var rejectedTitles: Set<String> = []
    private(set) var restoreSessionCalled = false
    private(set) var nowPlayingTracks: [ScrobbleTrack] = []
    private(set) var scrobbledBatches: [[ScrobbleTrack]] = []

    func authenticate() async throws {
        self.authState = .connected(username: "mockuser")
    }

    func disconnect() async {
        self.authState = .disconnected
    }

    func restoreSession() {
        self.restoreSessionCalled = true
    }

    func updateNowPlaying(_ track: ScrobbleTrack) async throws {
        self.nowPlayingTracks.append(track)
    }

    func scrobble(_ tracks: [ScrobbleTrack]) async throws -> [ScrobbleResult] {
        self.scrobbledBatches.append(tracks)
        if let scrobbleError {
            throw scrobbleError
        }
        return tracks.map { ScrobbleResult(track: $0, accepted: !self.rejectedTitles.contains($0.title)) }
    }
}
