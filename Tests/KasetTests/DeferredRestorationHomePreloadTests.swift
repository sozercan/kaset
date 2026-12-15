import Foundation
import Testing
@testable import Kaset

@Suite("Deferred restoration home preload", .serialized, .tags(.service))
@MainActor
struct DeferredRestorationHomePreloadTests {
    private static func restoredPlayer(_ song: Song, defaults: UserDefaults) -> PlayerService {
        let source = PlayerService()
        source.queuePersistenceDefaults = defaults
        source.playbackQueue = PlaybackQueue(songs: [song])
        source.currentTrack = song
        source.progress = 42
        source.duration = 180
        source.session.save()
        let player = PlayerService()
        player.queuePersistenceDefaults = defaults
        player.session.restore()
        return player
    }

    @Test("Authenticated deferred restoration mounts Home without loading the saved video")
    func authenticatedDeferredRestorationMountsHomeWithoutLoadingSavedVideo() throws {
        let suite = "DeferredRestoration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let restoredSong = TestFixtures.makeSong(id: "restored-mount-video")
        let playerService = Self.restoredPlayer(restoredSong, defaults: defaults)

        #expect(playerService.binding == .deferred(resumeAt: 42))
        #expect(playerService.isPendingRestoredLoadDeferred)
        #expect(playerService.pendingPlayVideoId == restoredSong.videoId)
        #expect(playerService.state == .paused)
        #expect(!MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: false,
            pendingVideoId: playerService.pendingPlayVideoId,
            isPendingRestoredLoadDeferred: playerService.isPendingRestoredLoadDeferred,
            showVideo: playerService.showVideo
        ))
        #expect(MainWindow.shouldMountPersistentPlayer(
            isLoggedIn: true,
            pendingVideoId: playerService.pendingPlayVideoId,
            isPendingRestoredLoadDeferred: playerService.isPendingRestoredLoadDeferred,
            showVideo: playerService.showVideo
        ))
    }

    @Test("Auth data-store rebuild leaves a deferred restored video unloaded")
    func authDataStoreRebuildLeavesDeferredRestoredVideoUnloaded() throws {
        let suite = "DeferredRestoration.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let singleton = SingletonPlayerWebView.shared
        singleton.tearDown()
        defer { singleton.tearDown() }
        let restoredSong = Song(id: "restored-song", title: "Restored Song", artists: [], duration: 180, videoId: "restored-video")
        let playerService = Self.restoredPlayer(restoredSong, defaults: defaults)
        playerService.setYTMusicClient(MockYTMusicClient())
        let webKitManager = WebKitManager.makeTestInstance()
        _ = singleton.getWebView(webKitManager: webKitManager, playerService: playerService, usesCookieFreeDataStore: true)

        playerService.session.reloadCurrentTrackForAuthDataStoreChange(usesCookieFreeDataStore: false)
        let webView = singleton.getWebView(webKitManager: webKitManager, playerService: playerService, usesCookieFreeDataStore: false)

        #expect(playerService.isPendingRestoredLoadDeferred)
        #expect(playerService.pendingPlayVideoId == "restored-video")
        #expect(webView.url == nil)
    }
}
