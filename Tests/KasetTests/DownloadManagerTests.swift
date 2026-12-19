import Foundation
import Testing
@testable import Kaset

@MainActor
@Suite("DownloadManager and offline playback")
struct DownloadManagerTests {
    private struct MockStreamResolver: StreamURLResolving {
        let streamURL: URL
        let duration: TimeInterval?

        func resolveAudioStream(videoId: String, preferHighQuality: Bool) async throws -> ResolvedAudioStream {
            ResolvedAudioStream(
                url: self.streamURL,
                userAgent: "TestAgent/1.0",
                mimeType: "audio/mp4",
                bitrate: 128_000,
                contentLength: 1024,
                durationSeconds: self.duration
            )
        }
    }

    private final class MockLocalAudioPlayer: LocalAudioPlaying {
        var isActive = false
        var loadedURL: URL?
        var loadedVideoId: String?
        var isPlaying = false
        var seekedTo: TimeInterval?
        var volume: Double = 1
        var stopCount = 0

        func load(url: URL, videoId: String, startAt: TimeInterval, playing: Bool, volume: Double) -> Bool {
            self.isActive = true
            self.loadedURL = url
            self.loadedVideoId = videoId
            self.isPlaying = playing
            self.volume = volume
            return true
        }

        func crossfadeTo(url: URL, videoId: String, duration: TimeInterval, volume: Double) -> Bool {
            self.load(url: url, videoId: videoId, startAt: 0, playing: true, volume: volume)
        }

        func play() {
            self.isPlaying = true
        }

        func pause() {
            self.isPlaying = false
        }

        func seek(to time: TimeInterval) {
            self.seekedTo = time
        }

        func setVolume(_ volume: Double) {
            self.volume = volume
        }

        func stop() {
            self.isActive = false
            self.isPlaying = false
            self.stopCount += 1
        }
    }

    private final class MockWebPlayer: MusicWebPlaying {
        var loadedLoads: [MusicWebLoad] = []
        var pauseCount = 0

        func load(_ load: MusicWebLoad) {
            self.loadedLoads.append(load)
        }

        func play() {}
        func pause() {
            self.pauseCount += 1
        }

        func seek(to time: TimeInterval) {}
        func setVolume(_ volume: Double) {}
        func injectNext(videoId: String, after sourceVideoId: String) {}
        func tearDown() {}
        func rebuildForAuthDataStoreChange(usesCookieFreeDataStore: Bool) {}
        func showAirPlayPicker(at screenPoint: CGPoint?) {}
    }

    private static func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kaset-download-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func makeSong(videoId: String = "test-video-1", title: String = "Offline Song") -> Song {
        Song(
            id: videoId,
            title: title,
            artists: [Artist(id: "artist-1", name: "Test Artist")],
            album: Album(id: "album-1", title: "Test Album", artists: [], thumbnailURL: nil, year: nil, trackCount: nil),
            duration: 180,
            thumbnailURL: nil,
            videoId: videoId
        )
    }

    @Test("DownloadManager downloads, persists index, and removes track cleanly")
    func downloadPersistAndRemove() async throws {
        let tempDir = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceFile = tempDir.appendingPathComponent("source.m4a")
        try Data("fake-m4a-audio-bytes".utf8).write(to: sourceFile)

        let manager = DownloadManager(
            baseDirectory: tempDir.appendingPathComponent("downloads", isDirectory: true),
            streamResolver: MockStreamResolver(streamURL: sourceFile, duration: 185),
            useWebAudioDownloader: false
        )
        let song = Self.makeSong()
        #expect(manager.status(for: song.videoId) == .notDownloaded)

        manager.download(song: song)
        for _ in 0 ..< 50 where !manager.isDownloaded(song.videoId) {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(manager.isDownloaded(song.videoId))
        #expect(manager.status(for: song.videoId) == .downloaded)
        let localURL = try #require(manager.localAudioURL(for: song.videoId))
        #expect(FileManager.default.fileExists(atPath: localURL.path))
        #expect(manager.totalStorageBytes > 0)

        let reloaded = DownloadManager(
            baseDirectory: tempDir.appendingPathComponent("downloads", isDirectory: true),
            streamResolver: MockStreamResolver(streamURL: sourceFile, duration: 185),
            useWebAudioDownloader: false
        )
        #expect(reloaded.isDownloaded(song.videoId))
        #expect(reloaded.downloadedTracks.first?.song.title == "Offline Song")

        reloaded.removeDownload(videoId: song.videoId)
        #expect(!reloaded.isDownloaded(song.videoId))
        #expect(!FileManager.default.fileExists(atPath: localURL.path))
        #expect(reloaded.totalStorageBytes == 0)
    }

    @Test("PlayerService routes downloaded tracks to LocalAudioPlayer without loading web player")
    func offlinePlaybackRouting() async throws {
        let tempDir = try Self.makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let localFile = tempDir.appendingPathComponent("offline.m4a")
        try Data("audio".utf8).write(to: localFile)

        let player = PlayerService()
        let mockWeb = MockWebPlayer()
        let mockLocal = MockLocalAudioPlayer()
        player.webPlayer = mockWeb
        player.localPlayer = mockLocal
        player.localAudioURLProvider = { videoId in
            videoId == "offline-1" ? localFile : nil
        }

        let offlineSong = Self.makeSong(videoId: "offline-1")
        await player.play(song: offlineSong)

        #expect(mockLocal.isActive)
        #expect(mockLocal.loadedVideoId == "offline-1")
        #expect(mockLocal.isPlaying)
        #expect(mockWeb.loadedLoads.isEmpty)
        #expect(player.isPlayingOffline)

        await player.playPause()
        #expect(!mockLocal.isPlaying)
        #expect(player.state == .paused)

        await player.playPause()
        #expect(mockLocal.isPlaying)
        #expect(player.state == .playing)

        await player.seek(to: 42)
        #expect(mockLocal.seekedTo == 42)

        await player.setVolume(0.5)
        #expect(mockLocal.volume == 0.5)

        let onlineSong = Self.makeSong(videoId: "online-1")
        await player.play(song: onlineSong)
        #expect(!mockLocal.isActive)
        #expect(mockLocal.stopCount >= 1)
        #expect(mockWeb.loadedLoads.count == 1)
        #expect(mockWeb.loadedLoads.first?.videoId == "online-1")
    }
}
