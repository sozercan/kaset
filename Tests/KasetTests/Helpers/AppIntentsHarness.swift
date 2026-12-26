import Foundation
@testable import Kaset

@MainActor
enum AppIntentsHarness {
    final class Environment {
        var isAuthInitializing = false
        var isSignedIn = false
        var isMusicEnabled = true
        var acceptsTransport = true
        var transportPayloads: [RemoteMusicCommandPayload] = []
        var showMainWindowCount = 0
        var publishedLibraries: [AppIntentsLibrary] = []
    }

    static func makeBridge(
        playerService: PlayerService = PlayerService(),
        client: MockYTMusicClient = MockYTMusicClient(),
        environment: Environment = Environment(),
        startupComplete: Bool = true
    ) -> AppIntentsBridge {
        if playerService.songLikeStatusManager === SongLikeStatusManager.shared {
            playerService.setSongLikeStatusManager(SongLikeStatusManager())
        }
        let bridge = AppIntentsBridge()
        bridge.startupTimeout = .milliseconds(30)
        bridge.configure(playerService: playerService, client: client, environment: AppIntentsBridge.Environment(
            isAuthInitializing: { environment.isAuthInitializing },
            hasPersonalAccount: { environment.isSignedIn },
            isMusicEnabled: { environment.isMusicEnabled },
            transport: { payload in
                environment.transportPayloads.append(payload)
                return environment.acceptsTransport
            },
            libraryDidChange: { environment.publishedLibraries.append($0) }
        ))
        bridge.setShowMainWindowHandler { environment.showMainWindowCount += 1 }
        if startupComplete {
            bridge.markStartupComplete()
        }
        return bridge
    }

    static func signedInPlayer(client: MockYTMusicClient = MockYTMusicClient()) -> PlayerService {
        let authService = AuthService(webKitManager: MockWebKitManager())
        authService.signIn(sapisid: "test-sapisid")
        let player = PlayerService()
        player.setAuthService(authService)
        player.setYTMusicClient(client)
        player.setSongLikeStatusManager(SongLikeStatusManager())
        return player
    }

    static func resetSingletonPlayer() {
        SingletonPlayerWebView.shared.tearDown()
    }
}
