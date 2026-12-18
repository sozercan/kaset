import Foundation
import MusicStream

extension YTMusicClient {
    func audioStream(
        videoID: String,
        low: Bool,
        guest: @MainActor (String, Bool) async throws -> URL = YTMusicClient.guestAudioStream
    ) async throws -> URL {
        let account = self.transport.playbackAccount
        do {
            return try await guest(videoID, low)
        } catch MusicStream.Failure.signInRequired {
            guard let account else { throw MusicStream.Failure.signInRequired }
            let response = try await self.transport.player(videoID: videoID, account: account)
            return try MusicStream.parse(response.data(), videoID: videoID, low: low).url
        }
    }

    static func guestAudioStream(videoID: String, low: Bool) async throws -> URL {
        do {
            return try await MusicStream.resolve(videoID: videoID, low: low).url
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }
}
