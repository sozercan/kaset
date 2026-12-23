import Foundation
import Testing
@testable import Kaset

@Suite("Extension lifecycle & playlist refinement")
@MainActor
struct ExtensionAndLoginReadinessTests {
    @Test("Restart helper arguments avoid shell interpolation for special paths")
    func restartHelperArgumentsAreSafe() {
        let specialURL = URL(fileURLWithPath: "/Applications/Kaset's \"Beta\" $(id)/Kaset.app")
        let args = ExtensionsSettingsView.restartHelperArguments(pid: 4242, bundleURL: specialURL)

        #expect(args.count == 5)
        #expect(args[0] == "-c")
        #expect(!args[1].contains(specialURL.path))
        #expect(args[1].contains("kill -0"))
        #expect(args[3] == "4242")
        #expect(args[4] == specialURL.path)
    }

    @Test("Playlist refinement batch removals handle duplicates, partial retries, library reload, and account cancellation")
    @available(macOS 26.0, *)
    func playlistRefinementBatchRemovals() async throws {
        let mockClient = MockYTMusicClient()
        let libraryViewModel = LibraryViewModel(client: mockClient)
        await libraryViewModel.load()
        let initialLibraryLoads = mockClient.getLibraryContentCallCount
        let viewModel = await Self.makeRefinementViewModel(client: mockClient)
        let initialDetail = try #require(viewModel.playlistDetail)

        var shouldFailSet3 = true
        mockClient.removeSongFromPlaylistHandler = { _, setVideoId, _ in
            if setVideoId == "set-3", shouldFailSet3 {
                throw YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))
            }
        }

        let partial = await PlaylistDetailView.applyPlaylistRefinementRemovals(
            ["vid-dup", "vid-other"],
            detail: initialDetail,
            viewModel: viewModel,
            libraryViewModel: libraryViewModel
        )
        Self.expectPartialRemoval(partial, client: mockClient, viewModel: viewModel)

        await libraryViewModel.reloadIfNeededOnActivation()
        #expect(mockClient.getLibraryContentCallCount == initialLibraryLoads + 1)

        shouldFailSet3 = false
        let retryDetail = try #require(viewModel.playlistDetail)
        let retried = await PlaylistDetailView.applyPlaylistRefinementRemovals(
            partial.remainingRemovals,
            detail: retryDetail,
            viewModel: viewModel,
            libraryViewModel: libraryViewModel
        )
        #expect(retried.removedAny == true)
        #expect(retried.remainingRemovals.isEmpty)
        #expect(retried.errorMessage == nil)
        #expect(viewModel.playlistDetail?.tracks.map(\.playlistSetVideoId) == ["set-2"])

        try await Self.expectAccountBoundaryCancelsRemoval(
            client: mockClient,
            viewModel: viewModel,
            libraryViewModel: libraryViewModel
        )
    }

    private static func makeRefinementViewModel(client: MockYTMusicClient) async -> PlaylistDetailViewModel {
        let playlist = Playlist(
            id: "VL-refine",
            title: "Refine Me",
            description: nil,
            thumbnailURL: nil,
            trackCount: 3,
            canDelete: true
        )
        let dup1 = Song(id: "s1", title: "Dup", artists: [], videoId: "vid-dup", playlistSetVideoId: "set-1")
        let dup2 = Song(id: "s2", title: "Dup", artists: [], videoId: "vid-dup", playlistSetVideoId: "set-2")
        let other = Song(id: "s3", title: "Other", artists: [], videoId: "vid-other", playlistSetVideoId: "set-3")
        client.playlistDetails[playlist.id] = TrackCollectionDetail(
            playlist: playlist,
            tracks: [dup1, dup2, other],
            duration: nil
        )

        let viewModel = PlaylistDetailViewModel(collection: .playlist(playlist), client: client)
        await viewModel.load()
        return viewModel
    }

    @available(macOS 26.0, *)
    private static func expectPartialRemoval(
        _ partial: PlaylistDetailView.RefinementRemovalOutcome,
        client: MockYTMusicClient,
        viewModel: PlaylistDetailViewModel
    ) {
        #expect(partial.removedAny == true)
        #expect(partial.cancelled == false)
        #expect(partial.remainingRemovals == ["vid-other"])
        #expect(partial.errorMessage != nil)
        #expect(client.removeSongFromPlaylistCalls == [
            MockYTMusicClient.RemoveSongFromPlaylistCall(videoId: "vid-dup", setVideoId: "set-1", playlistId: "VL-refine"),
            MockYTMusicClient.RemoveSongFromPlaylistCall(videoId: "vid-other", setVideoId: "set-3", playlistId: "VL-refine"),
        ])
        #expect(viewModel.playlistDetail?.tracks.map(\.playlistSetVideoId) == ["set-2", "set-3"])
    }

    @available(macOS 26.0, *)
    private static func expectAccountBoundaryCancelsRemoval(
        client: MockYTMusicClient,
        viewModel: PlaylistDetailViewModel,
        libraryViewModel: LibraryViewModel
    ) async throws {
        let gateEntered = AsyncGate()
        let gateRelease = AsyncGate()
        client.removeSongFromPlaylistHandler = { _, _, _ in
            await gateEntered.open()
            await gateRelease.wait()
        }
        let remainingDetail = try #require(viewModel.playlistDetail)
        let cancelTask = Task {
            await PlaylistDetailView.applyPlaylistRefinementRemovals(
                ["vid-dup"],
                detail: remainingDetail,
                viewModel: viewModel,
                libraryViewModel: libraryViewModel
            )
        }
        await gateEntered.wait()
        LibraryMutationActions.beginAccountBoundary()
        defer { LibraryMutationActions.endAccountBoundary() }
        await gateRelease.open()
        let cancelled = await cancelTask.value
        #expect(cancelled.cancelled == true)
        #expect(cancelled.errorMessage == nil)
    }
}
