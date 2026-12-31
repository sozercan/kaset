import Foundation
import Testing
@testable import Kaset

extension LibraryMutationSerialTests {
    @Suite(.tags(.service), .timeLimit(.minutes(1)))
    @MainActor
    struct SongLibraryFetchedStateTests {
        private let mockClient = MockYTMusicClient()

        private func makeLibraryPlayer() -> PlayerService {
            let playerService = PlayerService()
            let authService = AuthService(webKitManager: MockWebKitManager())
            authService.completeLogin(sapisid: "REDACTED")
            playerService.setAuthService(authService)
            playerService.setSongLikeStatusManager(SongLikeStatusManager())
            playerService.setYTMusicClient(self.mockClient)
            return playerService
        }

        @Test("A fetched removal outranks the confirmed save for later rollbacks")
        func fetchedRemovalOutranksConfirmedSave() async {
            let playerService = self.makeLibraryPlayer()
            let tokens = FeedbackTokens(add: "mock-add", remove: "mock-remove")
            let song = Song(id: "fetched-remove", title: "Fetched Remove", artists: [], videoId: "fetched-remove", feedbackTokens: tokens)
            let other = TestFixtures.makeSong(id: "fetched-remove-other")
            await playerService.playQueue([song, other], startingAt: 0)
            self.mockClient.songResponses[song.videoId] = song
            await playerService.library.addToLibrary(song: song).value
            #expect(playerService.currentTrackInLibrary)

            self.mockClient.songResponses[song.videoId] = Song(id: song.id, title: song.title, artists: [], videoId: song.videoId, libraryMembership: .notSaved)
            await playerService.library.fetchSongMetadata(videoId: song.videoId)
            playerService.currentTrack = other
            self.mockClient.shouldThrowError = URLError(.notConnectedToInternet)
            await playerService.library.addToLibrary(song: song).value

            #expect(playerService.queue.first { $0.videoId == song.videoId }?.libraryMembership == .notSaved)
        }

        @Test("A metadata fetch without library tokens keeps the confirmed tokens for the next save")
        func fetchWithoutLibraryMenuKeepsConfirmedTokens() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "no-menu", title: "No Menu", artists: [], videoId: "no-menu", feedbackTokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songResponses[song.videoId] = song
            await playerService.library.addToLibrary(song: song).value

            self.mockClient.songResponses[song.videoId] = Song(id: song.id, title: song.title, artists: [], videoId: song.videoId, libraryMembership: .notSaved)
            await playerService.library.fetchSongMetadata(videoId: song.videoId)
            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-add"], ["mock-add"]])
            #expect(playerService.currentTrackInLibrary)
        }
    }
}
