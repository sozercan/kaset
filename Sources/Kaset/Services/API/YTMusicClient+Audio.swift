import Foundation
import MusicStream

typealias NativeAudioStream = MusicStream.Audio

extension YTMusicClient {
    private static let nonceAlphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    static func guestAudioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        do {
            return try await MusicStream.resolve(videoID: videoID, low: low)
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }

    func audioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        if !low, let stream = await self.accountAudioStream(videoID: videoID) {
            return stream
        }
        try Task.checkCancellation()
        return try await Self.guestAudioStream(videoID: videoID, low: low)
    }

    func accountAudioStream(
        videoID: String, script: MusicStream.PlayerScript = .shared, solver: MusicStream.Solver = .shared
    ) async -> NativeAudioStream? {
        guard let account = self.transport.playbackAccount, !self.transport.adSupportedAccounts.contains(account) else { return nil }
        do {
            let player = try await script.player()
            let response = try await self.transport.player(videoID: videoID, account: account, signatureTimestamp: player.timestamp)
            let stream = try await solver.audio(response.data(), videoID: videoID, player: player)
            return self.transport.playbackAccount == account ? stream : nil
        } catch MusicStream.Failure.ads {
            self.transport.adSupportedAccounts.insert(account)
        } catch {
            DiagnosticsLogger.player.info("Account audio is unavailable: \(String(describing: type(of: error)), privacy: .public)")
        }
        return nil
    }

    func playReport(
        videoID: String,
        timestamp: @MainActor () async throws -> Int = { try await MusicStream.PlayerScript.shared.signatureTimestamp() }
    ) async throws -> PlayReport? {
        guard let account = self.transport.playbackAccount else { return nil }
        let response = try await self.transport.player(videoID: videoID, account: account, signatureTimestamp: timestamp())
        let tracking = response["playbackTracking"]
        guard let playback = Self.statsURL(tracking["videostatsPlaybackUrl", "baseUrl"]) else {
            throw YTMusicError.parseError(message: "Player response has no playback tracking")
        }
        let nonce = String((0 ..< 16).map { _ in Self.nonceAlphabet[Int.random(in: 0 ..< Self.nonceAlphabet.count)] })
        let play = ["ver": "2", "c": "WEB_REMIX", "cpn": nonce].map(URLQueryItem.init)
        try await self.transport.ping(playback.appending(queryItems: play), account: account)
        let watchtime = Self.statsURL(tracking["videostatsWatchtimeUrl", "baseUrl"])
        let schedule = tracking["videostatsScheduledFlushWalltimeSeconds"].array.compactMap(\.int)
        let interval = max(1, tracking["videostatsDefaultFlushIntervalSeconds"].int ?? 40)
        return PlayReport(schedule: schedule, interval: interval) { [transport] flush in
            guard let watchtime else { return }
            let end = flush.to.formatted(.number.precision(.fractionLength(3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            let start = flush.from.formatted(.number.precision(.fractionLength(3)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            var heard = ["cmt": end, "st": start, "et": end, "rt": String(flush.elapsed), "state": flush.final ? "paused" : "playing"]
            heard["final"] = flush.final ? "1" : nil
            try? await transport.ping(watchtime.appending(queryItems: play + heard.map(URLQueryItem.init)), account: account)
        }
    }

    private static func statsURL(_ value: JSON) -> URL? {
        guard let url = value.string.flatMap(URL.init(string:)), url.scheme == "https",
              url.host == "youtube.com" || url.host?.hasSuffix(".youtube.com") == true else { return nil }
        return url
    }
}
