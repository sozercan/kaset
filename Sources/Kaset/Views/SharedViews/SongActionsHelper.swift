import AppKit
import Foundation

@MainActor
enum SongActionsHelper {
    struct PlaylistCreationRequest {
        let client: any YTMusicClientProtocol
        let videoIds: [String]
        let thumbnailURL: URL?
        let isValid: () -> Bool

        init(
            client: any YTMusicClientProtocol,
            videoIds: [String],
            thumbnailURL: URL? = nil,
            whileValid isValid: @escaping () -> Bool = { true }
        ) {
            self.client = client
            self.videoIds = videoIds
            self.thumbnailURL = thumbnailURL
            self.isValid = isValid
        }
    }

    struct PlaylistCreationFailure: Error {
        let message: String
        let recoverySuggestion: String

        static let cancelled = PlaylistCreationFailure(
            message: "Unable to Create Playlist",
            recoverySuggestion: "Try again after switching accounts."
        )
    }

    static func canQuickPlayPlaylist(_ playlist: Playlist) -> Bool {
        playlist.resolvedMoodCategoryEndpoint == nil
    }

    static func playPlaylist(_ playlist: Playlist, client: any YTMusicClientProtocol, playerService: PlayerService) {
        PlaylistPlaybackActions.playPlaylist(playlist, client: client, playerService: playerService)
    }

    static func likeSong(_ song: Song, likeStatusManager: SongLikeStatusManager) {
        likeStatusManager.enqueueRating(song, status: .like)
    }

    static func unlikeSong(_ song: Song, likeStatusManager: SongLikeStatusManager) {
        likeStatusManager.enqueueRating(song, status: .indifferent)
    }

    static func invalidateLibraryResponseCaches() {
        LibraryMutationActions.invalidateResponseCaches()
    }

    static func subscribeToPodcast(
        _ show: PodcastShow,
        client: any YTMusicClientProtocol,
        libraryViewModel _: LibraryViewModel?
    ) async throws {
        try await LibraryMutationActions.setPodcast(show, subscribed: true, client: client)
    }

    static func unsubscribeFromPodcast(
        _ show: PodcastShow,
        client: any YTMusicClientProtocol,
        libraryViewModel _: LibraryViewModel?
    ) async throws {
        try await LibraryMutationActions.setPodcast(show, subscribed: false, client: client)
    }

    static func subscribeToArtist(
        _ artist: Artist,
        channelId: String,
        client: any YTMusicClientProtocol,
        libraryViewModel _: LibraryViewModel?
    ) async throws {
        try await LibraryMutationActions.setArtist(artist, subscribed: true, channelId: channelId, client: client)
    }

    static func unsubscribeFromArtist(
        _ artist: Artist,
        channelId: String,
        client: any YTMusicClientProtocol,
        libraryViewModel _: LibraryViewModel?
    ) async throws {
        try await LibraryMutationActions.setArtist(artist, subscribed: false, channelId: channelId, client: client)
    }

    static func presentLibraryUpdateError(_ error: any Error) {
        HapticService.error()
        self.present(NSAlert(error: error))
    }

    static func presentPlaylistCreationError(_ failure: PlaylistCreationFailure) {
        self.present(self.warning(failure.message, failure.recoverySuggestion))
    }

    static func confirmDeletePlaylist(
        _ playlist: Playlist,
        client: any YTMusicClientProtocol,
        playerService: PlayerService,
        onFinish: ((Bool) -> Void)? = nil,
        onConfirm: (() -> Void)? = nil
    ) {
        let owner = playerService.library.accountMutationOwner
        let alert = Self.warning(
            "Delete “\(playlist.title)”?",
            "This permanently deletes the playlist from YouTube Music. You can only delete playlists you created."
        )
        alert.buttons.first?.title = "Delete Playlist"
        alert.addButton(withTitle: "Cancel")
        Self.present(alert) { response in
            guard response == .alertFirstButtonReturn, playerService.acceptsAccountMutationOwner(owner) else { return }
            onConfirm?()
            Task {
                var succeeded = false
                defer { onFinish?(succeeded) }
                do {
                    try await LibraryMutationActions.deletePlaylist(playlist, client: client)
                    succeeded = playerService.acceptsAccountMutationOwner(owner)
                } catch is CancellationError {
                    return
                } catch {
                    Self.present(Self.warning(
                        "Unable to Delete Playlist",
                        "Make sure this is a playlist you created, then try again.\n\n\(error.localizedDescription)"
                    ))
                }
            }
        }
    }

    static func presentCreatePlaylistDialog(
        informativeText: String,
        request: PlaylistCreationRequest,
        onWillCreate: @escaping () -> Bool = { true },
        completion: @escaping (Result<Playlist, PlaylistCreationFailure>) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = "Create Playlist"
        alert.informativeText = informativeText
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        let titleField = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        titleField.placeholderString = "Playlist name"
        alert.accessoryView = titleField
        Self.present(alert) { response in
            guard response == .alertFirstButtonReturn else { return }
            let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                completion(.failure(PlaylistCreationFailure(
                    message: "Playlist Name Required",
                    recoverySuggestion: "Enter a name for the playlist and try again."
                )))
                return
            }
            guard onWillCreate() else { return }
            Task {
                let result = await Self.createPlaylist(title: title, request: request)
                completion(result)
            }
        }
    }

    private static func createPlaylist(
        title: String,
        request: PlaylistCreationRequest
    ) async -> Result<Playlist, PlaylistCreationFailure> {
        let isValid = { !Task.isCancelled && request.isValid() }
        guard isValid() else { return .failure(.cancelled) }
        do {
            let playlist = try await LibraryMutationActions.withAccountBoundaryTracking {
                let playlistId = try await request.client.createPlaylist(
                    title: title,
                    description: nil,
                    privacyStatus: .private,
                    videoIds: request.videoIds
                )
                guard isValid() else { throw CancellationError() }
                let playlist = Playlist(
                    id: playlistId,
                    title: title,
                    description: nil,
                    thumbnailURL: request.thumbnailURL,
                    trackCount: request.videoIds.count,
                    canDelete: true
                )
                Self.invalidateLibraryResponseCaches()
                LibraryMutationBroadcaster.shared.playlistCreated(playlist)
                try? await Task.sleep(for: LibraryMutationActions.reconciliationDelay)
                Self.invalidateLibraryResponseCaches()
                guard await LibraryMutationBroadcaster.shared.reconcileCreatedPlaylist(playlist, whileValid: isValid) else {
                    throw CancellationError()
                }
                return playlist
            }
            return .success(playlist)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch {
            DiagnosticsLogger.ui.error("Failed to create playlist: \(error.localizedDescription)")
            return .failure(PlaylistCreationFailure(
                message: "Unable to Create Playlist",
                recoverySuggestion: "Check your connection and try again."
            ))
        }
    }

    private static func warning(_ message: String, _ informativeText: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = informativeText
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        return alert
    }

    private static func present(
        _ alert: NSAlert,
        completion: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion?(alert.runModal())
        }
    }
}
