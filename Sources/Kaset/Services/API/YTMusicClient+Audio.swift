import Foundation
import MusicStream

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
            let audio = try MusicStream.parse(response.data(), videoID: videoID, low: low)
            return NativeAudioStream(url: audio.url, info: .init(bitrate: audio.bitrate, source: .account))
        }
    }

    static func guestAudioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        do {
            let audio = try await MusicStream.resolve(videoID: videoID, low: low)
            return NativeAudioStream(url: audio.url, info: .init(bitrate: audio.bitrate, source: .guest))
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }
}
