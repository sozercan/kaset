import Foundation
import Testing
@testable import Kaset

extension LibraryMutationSerialTests {
    @Suite(.tags(.service), .timeLimit(.minutes(1)))
    @MainActor
    struct CurrentTrackLibraryTests {
        private let mockClient = MockYTMusicClient()

        private func makeLibraryPlayer() -> PlayerService {
            let playerService = PlayerService()
            playerService.webPlayer = FakeMusicWebPlayer()
            let authService = AuthService(webKitManager: MockWebKitManager())
            authService.signIn(sapisid: "REDACTED")
            playerService.setAuthService(authService)
            playerService.setSongLikeStatusManager(SongLikeStatusManager())
            playerService.setYTMusicClient(self.mockClient)
            return playerService
        }

        private func know(_ song: Song, in player: PlayerService, saved: Bool, add: String?, remove: String?) {
            let state = SongLibraryState(isSaved: saved, tokens: FeedbackTokens(add: add, remove: remove))
            player.songLikeStatusManager.setLibrary(state, for: song.videoId)
            self.mockClient.songLibraryStates[song.videoId] = state
        }

        @Test("Two failed library toggles revert to the state before the first")
        func chainedFailedTogglesRevertToOriginal() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "chained-toggle", title: "Chained Toggle", artists: [], videoId: "chained-toggle")
            self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            await playerService.playQueue([song], startingAt: 0)
            let failure = YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))
            self.mockClient.editSongLibraryStatusErrors = [failure, failure]

            playerService.library.toggleLibraryStatus()
            #expect(playerService.currentTrackInLibrary)
            playerService.library.toggleLibraryStatus()
            #expect(!playerService.currentTrackInLibrary)

            #expect(await eventually { !playerService.library.hasPendingMutations })
            #expect(self.mockClient.editSongLibraryStatusTokens == [["mock-add"], ["mock-remove"]])
            #expect(!playerService.currentTrackInLibrary)
            #expect(playerService.songLikeStatusManager.library(for: song.videoId)?.isSaved == false)
        }
    }
}
