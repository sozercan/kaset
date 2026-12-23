import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct SyncedLyricsServiceTests {
    private struct Provider: LyricsProvider {
        let name: String
        let calls = LockedCounter()
        let handler: @Sendable (LyricsSearchInfo) async -> LyricResult

        init(_ name: String, _ result: LyricResult) {
            self.name = name
            self.handler = { _ in result }
        }

        init(_ name: String, search: @escaping @Sendable (LyricsSearchInfo) async -> LyricResult) {
            self.name = name
            self.handler = search
        }

        func search(info: LyricsSearchInfo) async -> LyricResult {
            self.calls.increment()
            return await self.handler(info)
        }
    }

    private static let plain = Lyrics(text: "Plain lyrics", source: "Plain Source")
    private static let ytPlain = Lyrics(text: "YTMusic lyrics", source: "YTMusic Source")
    private static let synced = SyncedLyrics(lines: [SyncedLyricLine(timeInMs: 0, duration: 5000, text: "Synced line")], source: "LRCLib")

    private static func info(_ videoId: String = "video") -> LyricsSearchInfo {
        LyricsSearchInfo(title: "Song", artist: "Artist", album: nil, duration: 180, videoId: videoId)
    }

    @Test("Synced lyrics are only searched once the title is known")
    func waitsForTitle() async {
        let previous = SettingsManager.shared.syncedLyricsEnabled
        SettingsManager.shared.syncedLyricsEnabled = true
        defer { SettingsManager.shared.syncedLyricsEnabled = previous }
        let provider = Provider("LRCLib", .synced(Self.synced))
        let service = SyncedLyricsService(providers: [provider])
        let client = MockYTMusicClient()

        await service.load(.unresolved(videoId: "video"), client: client)
        #expect(provider.calls.count == 0)

        await service.load(TestFixtures.makeSong(id: "video"), client: client)
        #expect(provider.calls.count == 1)
        #expect(service.currentLyrics == .synced(Self.synced))
    }

    @Test("Prefers synced lyrics, then YTMusic plain lyrics, then provider order")
    func ranking() async {
        let plainArrived = AsyncGate()
        let (ytPlain, synced) = (Self.ytPlain, Self.synced)
        let ytMusic = Provider("YTMusic") { _ in
            await plainArrived.open()
            return .plain(ytPlain)
        }
        let delayedSynced = Provider("LRCLib") { _ in
            await plainArrived.wait()
            try? await Task.sleep(for: .milliseconds(50))
            return .synced(synced)
        }
        let cases: [([Provider], LyricResult)] = [
            ([Provider("Plain", .plain(Self.plain)), Provider("LRCLib", .synced(Self.synced))], .synced(Self.synced)),
            ([Provider("Genius", .plain(Self.plain)), Provider("YTMusic", .plain(Self.ytPlain))], .plain(Self.ytPlain)),
            ([ytMusic, delayedSynced], .synced(Self.synced)),
            ([Provider("A", .plain(Self.plain)), Provider("B", .plain(Self.ytPlain))], .plain(Self.plain)),
        ]
        for (providers, expected) in cases {
            let service = SyncedLyricsService(providers: providers)
            await service.fetchLyrics(for: Self.info())
            #expect(service.currentLyrics == expected)
            #expect(!service.isLoading)
        }
    }

    @Test("Serves cached synced lyrics and retries unavailable results")
    func caching() async {
        let synced = Provider("LRCLib", .synced(Self.synced))
        let unavailable = Provider("None", .unavailable)
        let service = SyncedLyricsService(providers: [synced])
        let missing = SyncedLyricsService(providers: [unavailable])
        for _ in 0 ..< 2 {
            await service.fetchLyrics(for: Self.info())
            await missing.fetchLyrics(for: Self.info())
        }
        #expect(service.currentLyrics == .synced(Self.synced))
        #expect(synced.calls.count == 1)
        #expect(missing.currentLyrics == .unavailable)
        #expect(unavailable.calls.count == 2)
    }

    @Test("Cached plain lyrics upgrade to synced results but survive failed searches")
    func cachedPlainLyrics() async {
        for (result, expected) in [(LyricResult.synced(Self.synced), LyricResult.synced(Self.synced)), (.unavailable, .plain(Self.plain))] {
            let service = SyncedLyricsService(providers: [Provider("P", result)])
            service.fallbackToPlainLyrics(Self.plain, videoId: "video")
            #expect(service.currentLyrics == .plain(Self.plain))
            await service.fetchLyrics(for: Self.info())
            #expect(service.currentLyrics == expected)
        }
    }

    @Test("Plain fallback never replaces synced lyrics")
    func fallbackKeepsSynced() async {
        let service = SyncedLyricsService(providers: [Provider("LRCLib", .synced(Self.synced))])
        await service.fetchLyrics(for: Self.info())
        service.fallbackToPlainLyrics(Self.plain, videoId: "video")
        #expect(service.currentLyrics == .synced(Self.synced))
    }

    @Test("A stale search does not overwrite a newer one and loading clears")
    func staleSearch() async {
        let gate = AsyncGate()
        let stale = SyncedLyrics(lines: [SyncedLyricLine(timeInMs: 0, duration: 1, text: "Stale")], source: "LRCLib")
        let fresh = Self.synced
        let provider = Provider("LRCLib") { info in
            if info.videoId == "stale" {
                await gate.wait()
                return .synced(stale)
            }
            return .synced(fresh)
        }
        let service = SyncedLyricsService(providers: [provider])
        let staleTask = Task { await service.fetchLyrics(for: Self.info("stale")) }
        while provider.calls.isEmpty {
            await Task.yield()
        }
        #expect(service.isLoading)
        await service.fetchLyrics(for: Self.info("fresh"))
        await gate.open()
        await staleTask.value
        #expect(service.currentLyrics == .synced(Self.synced))
        #expect(!service.isLoading)
    }

    @Test("Loading a track falls back to plain YouTube Music lyrics")
    func loadFallsBackToPlainLyrics() async {
        let client = MockYTMusicClient()
        client.lyricsResponses["video"] = Self.ytPlain
        let service = SyncedLyricsService(providers: [Provider("LRCLib", .unavailable)])
        await service.load(TestFixtures.makeSong(id: "video"), client: client)
        #expect(service.currentLyrics == .plain(Self.ytPlain))
        #expect(!service.isLoading)
    }
}
