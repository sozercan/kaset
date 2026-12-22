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
            authService.completeLogin(sapisid: "REDACTED")
            playerService.setAuthService(authService)
            playerService.setSongLikeStatusManager(SongLikeStatusManager())
            playerService.setYTMusicClient(self.mockClient)
            return playerService
        }

        @Test("Two failed library toggles revert to the state before the first")
        func chainedFailedTogglesRevertToOriginal() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(
                id: "chained-toggle", title: "Chained Toggle", artists: [], videoId: "chained-toggle",
                libraryMembership: .notSaved,
                feedbackTokens: FeedbackTokens(add: "mock-add", remove: "mock-remove")
            )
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
            #expect(playerService.queue.first?.libraryMembership == .notSaved)
        }
    }
}
