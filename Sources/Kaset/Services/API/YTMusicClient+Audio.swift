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
            var stream = try await self.accountAudioStream(videoID: videoID, low: low, account: account)
            stream.refresh = {
                try await self.accountAudioStream(videoID: videoID, low: low, account: account, refreshing: true)
            }
            return stream
        }
    }

    private func accountAudioStream(videoID: String, low: Bool, account: YTMusicTransport.PlaybackAccount, refreshing: Bool = false) async throws -> NativeAudioStream {
        let response = try await self.transport.player(videoID: videoID, account: account)
        let audio = try await MusicStream.resolveAccount(response.data(), videoID: videoID, low: low, refreshing: refreshing)
        try Task.checkCancellation()
        guard self.transport.playbackAccount == account else { throw CancellationError() }
        return NativeAudioStream(url: audio.url, info: .init(bitrate: audio.bitrate, source: .account))
    }

    static func guestAudioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        do {
            let audio = try await MusicStream.resolve(videoID: videoID, low: low)
            return NativeAudioStream(url: audio.url, info: .init(bitrate: audio.bitrate, source: .guest)) {
                try await Self.guestAudioStream(videoID: videoID, low: low)
            }
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }
}
