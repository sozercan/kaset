import Foundation
import Testing
@testable import Kaset

extension LibraryMutationSerialTests {
    @Suite(.tags(.service), .timeLimit(.minutes(1)))
    @MainActor
    struct SongLibraryActionsTests {
        private let mockClient = MockYTMusicClient()

        private func waitUntil(condition: () -> Bool) async -> Bool {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(3)
            while clock.now < deadline {
                if condition() {
                    return true
                }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }

        private func makeLibraryPlayer() -> PlayerService {
            let playerService = PlayerService()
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

        @Test("Saving current and upcoming songs preserves paused playback and queue ownership", arguments: [0, 1])
        func addToLibraryPreservesPlayback(targetIndex: Int) async {
            let playerService = self.makeLibraryPlayer()
            let songs = ["playing", "upcoming"].map { id in
                Song(id: id, title: id, artists: [], videoId: id)
            }
            for song in songs {
                self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            }
            await playerService.playQueue(songs, startingAt: 0)
            playerService.state = .paused
            playerService.progress = 42
            let entryIDs = playerService.queueEntries.map(\.id)
            let playbackOwnership = playerService.reserveMusicPlaybackIntent()
            let target = songs[targetIndex]
            self.mockClient.songResponses[target.videoId] = target

            await playerService.library.addToLibrary(song: target).value

            #expect(self.mockClient.editSongLibraryStatusTokens == [["mock-add"]])
            #expect(playerService.currentTrack?.videoId == songs[0].videoId)
            #expect(playerService.state == .paused)
            #expect(playerService.progress == 42)
            #expect(playerService.queueEntries.map(\.id) == entryIDs)
            #expect(playerService.currentIndex == 0)
            #expect(playerService.acceptsMusicPlaybackReservation(playbackOwnership))
            #expect(playerService.songLikeStatusManager.library(for: target.videoId)?.isSaved == true)
        }

        @Test("Saving a song is cancelled if the account changes while metadata loads")
        func addToLibraryCannotCrossAccountBoundary() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "account-save", title: "Account Save", artists: [], videoId: "account-save")
            self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            self.mockClient.songResponses[song.videoId] = song
            let metadataStarted = AsyncGate()
            let releaseMetadata = AsyncGate()
            self.mockClient.beforeGetSongReturn = { _ in
                await metadataStarted.open()
                await releaseMetadata.wait()
            }

            let task = playerService.library.addToLibrary(song: song)
            await metadataStarted.wait()
            playerService.authService?.sessionExpired()
            playerService.session.clearPlaybackForSignOut()
            await releaseMetadata.open()
            await task.value

            #expect(!self.mockClient.editSongLibraryStatusCalled)
            #expect(playerService.currentTrack == nil)
            #expect(!playerService.library.hasPendingMutations)
        }

        @Test("A later library removal stays ordered after a context-menu save")
        func addToLibrarySerializesWithPlayerBarToggle() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "ordered-save", title: "Ordered Save", artists: [], videoId: "ordered-save")
            self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songResponses[song.videoId] = song
            let metadataStarted = AsyncGate()
            let releaseMetadata = AsyncGate()
            self.mockClient.beforeGetSongReturn = { _ in
                await metadataStarted.open()
                await releaseMetadata.wait()
            }

            let task = playerService.library.addToLibrary(song: song)
            await metadataStarted.wait()
            playerService.library.toggleLibraryStatus()
            await releaseMetadata.open()
            await task.value
            let completed = await self.waitUntil {
                self.mockClient.appliedEditSongLibraryStatusTokens.count == 2
                    && !playerService.library.hasPendingMutations
            }

            #expect(completed)
            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-add"], ["mock-remove"]])
            #expect(!playerService.currentTrackInLibrary)
            #expect(playerService.songLikeStatusManager.library(for: song.videoId)?.isSaved == false)
        }

        @Test("A failed save restores library state without starting playback")
        func addToLibraryFailurePreservesPlayback() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "failed-save", title: "Failed Save", artists: [], videoId: "failed-save")
            self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            await playerService.playQueue([song], startingAt: 0)
            playerService.state = .paused
            self.mockClient.songResponses[song.videoId] = song
            self.mockClient.editSongLibraryStatusErrors = [YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))]

            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.editSongLibraryStatusCalled)
            #expect(!playerService.currentTrackInLibrary)
            #expect(playerService.songLikeStatusManager.library(for: song.videoId)?.isSaved == false)
            #expect(playerService.state == .paused)
        }

        @Test("A save after removal uses confirmed state when metadata still reports saved")
        func addToLibraryAfterRemovalIgnoresStaleMetadata() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "remove-then-save", title: "Remove then Save", artists: [], videoId: "remove-then-save")
            self.know(song, in: playerService, saved: true, add: "mock-add", remove: "mock-remove")
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songResponses[song.videoId] = song
            let removalStarted = AsyncGate()
            let releaseRemoval = AsyncGate()
            self.mockClient.beforeEditSongLibraryStatusReturn = { tokens in
                guard tokens == ["mock-remove"] else { return }
                await removalStarted.open()
                await releaseRemoval.wait()
            }

            playerService.library.toggleLibraryStatus()
            await removalStarted.wait()
            let save = playerService.library.addToLibrary(song: song)
            await releaseRemoval.open()
            await save.value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-remove"], ["mock-add"]])
            #expect(playerService.currentTrackInLibrary)
        }

        @Test("Saving another song preserves the current song's pending library metadata")
        func addToLibraryDoesNotInvalidateOtherSongMetadata() async {
            let playerService = self.makeLibraryPlayer()
            let current = TestFixtures.makeSong(id: "metadata-current")
            let saved = TestFixtures.makeSong(id: "saved-other")
            let currentTokens = FeedbackTokens(add: "current-add", remove: "current-remove")
            playerService.currentTrack = current
            self.mockClient.songLibraryStates = [
                current.videoId: SongLibraryState(isSaved: true, tokens: currentTokens),
                saved.videoId: SongLibraryState(tokens: FeedbackTokens(add: "other-add", remove: "other-remove")),
            ]
            let metadataStarted = AsyncGate()
            let releaseMetadata = AsyncGate()
            self.mockClient.beforeGetSongReturn = { videoID in
                guard videoID == current.videoId else { return }
                await metadataStarted.open()
                await releaseMetadata.wait()
            }

            let metadata = Task { _ = await playerService.library.fetchSongMetadata(videoId: current.videoId) }
            await metadataStarted.wait()
            await playerService.library.addToLibrary(song: saved).value
            await releaseMetadata.open()
            await metadata.value

            #expect(playerService.currentTrack?.videoId == current.videoId)
            #expect(playerService.currentTrackInLibrary)
            #expect(playerService.songLikeStatusManager.library(for: current.videoId)?.tokens == currentTokens)
            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["other-add"]])
        }

        @Test("A save after completed removal does not trust the stale metadata cache")
        func addToLibraryAfterCompletedRemoval() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "completed-remove", title: "Completed Remove", artists: [], videoId: "completed-remove")
            self.know(song, in: playerService, saved: true, add: "mock-add", remove: "mock-remove")
            await playerService.playQueue([song], startingAt: 0)
            self.mockClient.songResponses[song.videoId] = song
            playerService.library.toggleLibraryStatus()
            let removed = await self.waitUntil {
                self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-remove"]]
                    && !playerService.library.hasPendingMutations
            }
            #expect(removed)
            #expect(!playerService.currentTrackInLibrary)

            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-remove"], ["mock-add"]])
            #expect(playerService.currentTrackInLibrary)
        }

        @Test("Failed saves preserve known upcoming queue metadata when the clicked row lacks it")
        func addToLibraryFailurePreservesKnownQueueState() async {
            let playerService = self.makeLibraryPlayer()
            let current = Song(id: "queue-current", title: "Current", artists: [], videoId: "queue-current")
            self.know(current, in: playerService, saved: false, add: "current-add", remove: "current-remove")
            let saved = Song(id: "queue-saved", title: "Saved", artists: [], videoId: "queue-saved")
            self.know(saved, in: playerService, saved: true, add: "saved-add", remove: "saved-remove")
            await playerService.playQueue([current, saved], startingAt: 0)
            let row = Song(id: saved.id, title: saved.title, artists: [], videoId: saved.videoId)
            self.mockClient.shouldThrowError = URLError(.notConnectedToInternet)

            await playerService.library.addToLibrary(song: row).value

            #expect(!self.mockClient.editSongLibraryStatusCalled)
            #expect(playerService.songLikeStatusManager.library(for: saved.videoId) == self.mockClient.songLibraryStates[saved.videoId])
            #expect(playerService.currentTrack?.videoId == current.videoId)
        }

        @Test("A previous successful save does not suppress saving after an external removal")
        func addToLibraryRespectsExternallyRemovedState() async {
            let playerService = self.makeLibraryPlayer()
            let song = Song(id: "external-remove", title: "External Remove", artists: [], videoId: "external-remove")
            self.know(song, in: playerService, saved: false, add: "mock-add", remove: "mock-remove")
            self.mockClient.songResponses[song.videoId] = song

            await playerService.library.addToLibrary(song: song).value
            await playerService.library.addToLibrary(song: song).value

            #expect(self.mockClient.appliedEditSongLibraryStatusTokens == [["mock-add"], ["mock-add"]])
        }
    }
}
