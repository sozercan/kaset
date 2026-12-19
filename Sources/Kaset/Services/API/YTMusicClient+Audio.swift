import Foundation
import MusicStream

typealias NativeAudioStream = MusicStream.Audio

extension YTMusicClient {
    func audioStream(
        videoID: String,
        low: Bool,
        guest: @MainActor (String, Bool) async throws -> NativeAudioStream = YTMusicClient.guestAudioStream
    ) async throws -> NativeAudioStream {
        let account = self.transport.playbackAccount
        do {
            return try await guest(videoID, low)
        } catch MusicStream.Failure.signInRequired {
            guard let account else { throw MusicStream.Failure.signInRequired }
            let response = try await self.transport.player(videoID: videoID, account: account)
            var audio = try MusicStream.parse(response.data(), videoID: videoID, low: low)
            audio.source = .account
            return audio
        }
    }

    static func guestAudioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        do {
            return try await MusicStream.resolve(videoID: videoID, low: low)
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }
}
