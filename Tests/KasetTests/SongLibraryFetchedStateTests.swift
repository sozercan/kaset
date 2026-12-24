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
            authService.signIn(sapisid: "REDACTED")
            playerService.setAuthService(authService)
            playerService.setSongLikeStatusManager(SongLikeStatusManager())
            playerService.setYTMusicClient(self.mockClient)
            return playerService
        }

        @Test("A fetched removal outranks the confirmed save for later rollbacks")
        func fetchedRemovalOutranksConfirmedSave() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "fetched-remove", title: "Fetched Remove", artists: [], videoId: "fetched-remove")
            let other = TestFixtures.makeSong(id: "fetched-remove-other")
            await playerService.playQueue([song, other], startingAt: 0)
            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState(tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            await playerService.library.addToLibrary(song: song).value
            #expect(playerService.currentTrackInLibrary)

            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState()
            await playerService.library.fetchSongMetadata(videoId: song.videoId)
            playerService.nowPlay(other)
            self.mockClient.shouldThrowError = URLError(.notConnectedToInternet)
            await playerService.library.addToLibrary(song: song).value

            #expect(playerService.songLikeStatusManager.library(for: song.videoId)?.isSaved == false)
        }

        @Test("A metadata fetch without library tokens keeps the confirmed tokens for the next save")
        func fetchWithoutLibraryMenuKeepsConfirmedTokens() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "no-menu", title: "No Menu", artists: [], videoId: "no-menu")
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState(tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            await playerService.library.addToLibrary(song: song).value

            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState()
            await playerService.library.fetchSongMetadata(videoId: song.videoId)
            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-add"], ["mock-add"]])
            #expect(playerService.currentTrackInLibrary)
        }

        @Test("A response that says nothing about the library keeps a saved song saved and removable")
        func fetchWithoutLibraryFactsKeepsState() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "silent", title: "Silent", artists: [], videoId: "silent")
            let saved = SongLibraryState(isSaved: true, tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songLibraryStates[song.videoId] = saved
            await playerService.library.fetchSongMetadata(videoId: song.videoId)

            self.mockClient.songLibraryStates[song.videoId] = nil
            await playerService.library.fetchSongMetadata(videoId: song.videoId)

            #expect(playerService.songLikeStatusManager.library(for: song.videoId) == saved)
        }

        @Test("A save that finishes after the channel changed leaves the new channel's library state alone")
        func saveFinishingOnAnotherChannel() async throws {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "crossing", title: "Crossing", artists: [], videoId: "crossing")
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState(tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            let addition = playerService.library.addToLibrary(song: song)
            try #require(await eventually { !self.mockClient.appliedEditSongLibraryStatusTokens.isEmpty })
            self.mockClient.songLibraryStates[song.videoId] = SongLibraryState(isSaved: true)

            try #require(playerService.authService).publish(.selected(.brand("222"), .verified))
            playerService.songLikeStatusManager.setActiveAccountID("222")
            await addition.value

            #expect(playerService.songLikeStatusManager.library(for: song.videoId) == nil)
            #expect(!playerService.library.hasPendingMutations)
        }

        @Test("Adding a song known to be saved sends no edit when the response says nothing about the library")
        func addingSavedSongWithoutLibraryFactsSendsNoEdit() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "silent-add", title: "Silent Add", artists: [], videoId: "silent-add")
            let saved = SongLibraryState(isSaved: true, tokens: FeedbackTokens(add: "mock-add", remove: "mock-remove"))
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songLibraryStates[song.videoId] = saved
            await playerService.library.fetchSongMetadata(videoId: song.videoId)

            self.mockClient.songLibraryStates[song.videoId] = nil
            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens.isEmpty)
            #expect(playerService.songLikeStatusManager.library(for: song.videoId) == saved)
        }
    }
}
