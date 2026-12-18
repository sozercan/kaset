import AVFoundation
import Testing
@testable import Kaset

@MainActor
@Suite("Native stream recovery", .serialized, .tags(.service))
struct NativeStreamRefreshTests {
    private let harness = PlayerHarness()
    private var player: PlayerService {
        self.harness.player
    }

    init() {
        self.player.volume = 0
        self.player.transport.nativeQuality = { .auto }
    }

    private func finish(_ url: URL) {
        self.player.transport.stop()
        self.harness.tearDown()
        try? FileManager.default.removeItem(at: url)
    }

    private var missing: URL {
        URL.temporaryDirectory.appending(path: "missing-\(UUID().uuidString).wav")
    }

    @Test("Failed media refreshes once, keeping edits to playback intent and position", arguments: [true, false])
    func refresh(succeeds: Bool) async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 12)
        defer { self.finish(url) }
        var attempts = 0
        var waiting = true
        self.player.transport.resolveAudio = { _, _ in
            NativeAudioStream(url: self.missing, info: .init(bitrate: 50000, source: .account)) {
                attempts += 1
                while waiting {
                    try await Task.sleep(for: .milliseconds(10))
                }
                return NativeAudioStream(url: succeeds ? url : self.missing, info: .init(bitrate: 128_000, source: .account)) {
                    attempts += 1
                    return TestFixtures.audioStream(url)
                }
            }
        }
        await self.player.play(videoId: "a")
        await self.player.seek(to: 3)
        try #require(await eventually { attempts == 1 })
        #expect(self.player.binding.load?.startAt == 3)
        self.player.transport.pause()
        await self.player.seek(to: 5)
        waiting = false
        if succeeds {
            try #require(await eventually { (self.player.nativeAudio?.engine.currentTime().seconds ?? 0) >= 4.9 })
            #expect(self.player.nativeAudio?.statistics.stream?.bitrate == 128_000)
            #expect(self.harness.web.loads.isEmpty)
            #expect(self.player.state == .paused)
            await self.player.resume()
            #expect(await eventually { self.player.isPlaying && self.player.progress > 5.1 })
        } else {
            try #require(await eventually { self.harness.web.loads.count == 1 })
            #expect(self.player.binding.load?.webReason == .playback)
            #expect(self.harness.web.loads.first?.startAt == 5)
            #expect(self.harness.web.loads.first?.wantsPlayback == false)
        }
        #expect(attempts == 1)
    }

    @Test("A promoted stream uses its own refresh after a stall")
    func promoted() async throws {
        let url = try TestFixtures.makeSilentAudio(seconds: 12)
        defer { self.finish(url) }
        var refreshed: [String] = []
        self.player.transport.resolveAudio = { id, _ in
            NativeAudioStream(url: url, info: .init(bitrate: 50000, source: .account)) {
                refreshed.append(id)
                return TestFixtures.audioStream(url)
            }
        }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        let audio = try #require(self.player.nativeAudio)
        try #require(await eventually { audio.prepared != nil })
        await self.player.next()
        try #require(await eventually { self.player.isPlaying && self.player.currentTrack?.videoId == "b" })
        audio.engine.pause()
        audio.stallTimeout = .milliseconds(80)
        try #require(await eventually { !refreshed.isEmpty })
        audio.stallTimeout = .seconds(10)
        #expect(await eventually { self.player.isPlaying && audio.statistics.stream?.bitrate == 128_000 })
        #expect(refreshed == ["b"])
        #expect(self.harness.web.loads.isEmpty)
    }
}
