import Foundation
import MusicStream

typealias NativeAudioStream = MusicStream.Audio

extension YTMusicClient {
    private static let nonceAlphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

    static func guestAudioStream(videoID: String, low: Bool) async throws -> NativeAudioStream {
        try await self.guestStream { try await MusicStream.resolve(videoID: videoID, low: low) }
    }

    static func guestVideoStream(videoID: String) async throws -> NativeAudioStream {
        try await self.guestStream { try await MusicStream.resolveVideo(videoID: videoID) }
    }

    private static func guestStream(_ resolve: () async throws -> NativeAudioStream) async throws -> NativeAudioStream {
        do {
            return try await resolve()
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }

    func audioStream(
        videoID: String, low: Bool, script: MusicStream.PlayerScript = .shared,
        guest: @MainActor (String, Bool) async throws -> NativeAudioStream = YTMusicClient.guestAudioStream
    ) async throws -> NativeAudioStream {
        try Task.checkCancellation()
        if !low, let stream = await self.accountAudioStream(videoID: videoID, script: script) {
            return stream
        }
        try Task.checkCancellation()
        return try await guest(videoID, low)
    }

    func accountAudioStream(
        videoID: String, script: MusicStream.PlayerScript = .shared, solver: MusicStream.Solver = .shared
    ) async -> NativeAudioStream? {
        guard let account = self.transport.playbackAccount, !self.transport.adSupportedAccounts.contains(account) else { return nil }
        let (results, continuation) = AsyncStream.makeStream(of: NativeAudioStream.self)
        let lookup = Task {
            defer { continuation.finish() }
            do {
                try Task.checkCancellation()
                let player = try await script.player()
                let response = try await self.transport.player(videoID: videoID, account: account, signatureTimestamp: player.timestamp)
                let stream = try await solver.audio(response.data(), videoID: videoID, player: player)
                continuation.yield(stream)
            } catch MusicStream.Failure.ads {
                if !Task.isCancelled {
                    self.transport.adSupportedAccounts.insert(account)
                }
            } catch {
                DiagnosticsLogger.player.info("Account audio is unavailable: \(String(describing: type(of: error)), privacy: .public)")
            }
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(5))
            continuation.finish()
        }
        defer {
            lookup.cancel()
            timer.cancel()
        }
        var iterator = results.makeAsyncIterator()
        let stream = await iterator.next()
        return !Task.isCancelled && self.transport.playbackAccount == account ? stream : nil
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
