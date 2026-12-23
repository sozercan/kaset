import Foundation
import Observation

@MainActor
@Observable
final class SyncedLyricsService {
    var currentLyrics: LyricResult = .unavailable
    private(set) var isLoading = false
    private let providers: [any LyricsProvider]
    private var cache: [String: LyricResult] = [:]
    private var request: UUID?

    init(providers: [any LyricsProvider] = [LRCLibProvider()]) {
        self.providers = providers
    }

    func load(_ track: Song, client: any YTMusicClientProtocol) async {
        let request = UUID()
        self.request = request
        if SettingsManager.shared.syncedLyricsEnabled, let title = track.title {
            let info = LyricsSearchInfo(
                title: title,
                artist: track.artistsDisplay,
                album: track.album?.title,
                duration: track.duration,
                videoId: track.videoId
            )
            await self.fetch(info, request: request)
        } else {
            self.currentLyrics = .unavailable
        }
        guard self.request == request, !Task.isCancelled, case .unavailable = self.currentLyrics else { return }
        self.isLoading = true
        do {
            let lyrics = try await client.getLyrics(videoId: track.videoId)
            if self.request == request {
                self.fallbackToPlainLyrics(lyrics, videoId: track.videoId)
            }
        } catch {
            DiagnosticsLogger.api.error("Failed to load plain lyrics fallback: \(error.localizedDescription)")
        }
        if self.request == request {
            self.isLoading = false
        }
    }

    func fetchLyrics(for info: LyricsSearchInfo) async {
        let request = UUID()
        self.request = request
        await self.fetch(info, request: request)
    }

    private func fetch(_ info: LyricsSearchInfo, request: UUID) async {
        let cached = self.cache[info.videoId]
        if let cached {
            self.currentLyrics = cached
        }
        if case .synced = cached {
            self.isLoading = false
            return
        }
        self.isLoading = true
        let best = await self.bestResult(for: info)
        guard self.request == request else { return }
        defer { self.isLoading = false }
        guard !Task.isCancelled else { return }
        let result: LyricResult = if case .synced = best {
            best
        } else if case .plain = cached {
            cached ?? best
        } else {
            best
        }
        self.cache[info.videoId] = result
        self.currentLyrics = result
    }

    func fallbackToPlainLyrics(_ lyrics: Lyrics, videoId: String) {
        if case .synced = self.currentLyrics {
            return
        }
        let result: LyricResult = lyrics.isAvailable ? .plain(lyrics) : .unavailable
        self.currentLyrics = result
        self.cache[videoId] = result
    }

    private func bestResult(for info: LyricsSearchInfo) async -> LyricResult {
        let providers = self.providers
        let results = await withTaskGroup(of: (Int, LyricResult).self) { group in
            for (index, provider) in providers.enumerated() {
                group.addTask { await (index, provider.search(info: info)) }
            }
            var results: [(Int, LyricResult)] = []
            for await result in group {
                results.append(result)
            }
            return results
        }
        let best = results.max { lhs, rhs in
            self.score(lhs.1, index: lhs.0).lexicographicallyPrecedes(self.score(rhs.1, index: rhs.0))
        }
        return best?.1 ?? .unavailable
    }

    private func score(_ result: LyricResult, index: Int) -> [Int] {
        switch result {
        case .synced:
            [2, 0, -index]
        case .plain:
            [1, self.providers[index].name == "YTMusic" ? 1 : 0, -index]
        case .unavailable:
            [0, 0, -index]
        }
    }
}
