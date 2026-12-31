import Foundation

@MainActor
enum LibraryMutationActions {
    static var reconciliationDelay: Duration = .milliseconds(500)

    private static var inFlight: [UUID: Task<Void, Never>] = [:]
    private static var openBoundaries = 0
    private static var drainTask: Task<Void, Never>?
    private static var refreshTask: Task<Void, Never>?
    private static var keyTails: [String: Task<Void, Never>] = [:]

    static func beginAccountBoundary() {
        self.openBoundaries += 1
        let tasks = self.cancelAll()
        let previousDrain = self.drainTask
        self.drainTask = Task {
            await previousDrain?.value
            for task in tasks {
                await task.value
            }
        }
    }

    static func endAccountBoundary() {
        self.openBoundaries -= 1
    }

    static func awaitAccountBoundaryDrain() async {
        await self.drainTask?.value
    }

    static func cancelAllPendingLibraryMutations() {
        self.cancelAll()
    }

    static func isPlaylistMutationPending(playlistId: String) -> Bool {
        self.keyTails[LibraryContentIdentity.playlistKey(for: playlistId)] != nil
    }

    static func withAccountBoundaryTracking<Value: Sendable>(
        _ operation: @MainActor @escaping () async throws -> Value
    ) async throws -> Value {
        guard self.openBoundaries == 0 else { throw CancellationError() }
        let task = Task { @MainActor in try await operation() }
        let id = UUID()
        self.inFlight[id] = Task {
            await withTaskCancellationHandler {
                _ = await task.result
            } onCancel: {
                task.cancel()
            }
        }
        defer { self.inFlight[id] = nil }
        do {
            return try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
        } catch {
            throw task.isCancelled ? CancellationError() : error
        }
    }

    static func addSongToPlaylist(_ song: Song, playlist: AddToPlaylistOption, client: any YTMusicClientProtocol) async {
        do {
            try await self.withAccountBoundaryTracking {
                try await client.addSongToPlaylist(videoId: song.videoId, playlistId: playlist.playlistId)
                self.invalidateResponseCaches()
            }
        } catch is CancellationError {
            return
        } catch {
            DiagnosticsLogger.api.error("Failed to add song to playlist: \(error.localizedDescription)")
        }
    }

    static func setPlaylist(_ playlist: Playlist, inLibrary: Bool, client: any YTMusicClientProtocol) async throws {
        try await self.mutate(key: LibraryContentIdentity.playlistKey(for: playlist.id)) {
            if inLibrary {
                try await client.subscribeToPlaylist(playlistId: playlist.id)
            } else {
                try await client.unsubscribeFromPlaylist(playlistId: playlist.id)
            }
            try Task.checkCancellation()
            LibraryMutationBroadcaster.shared.update { model in
                inLibrary ? model.addToLibrary(playlist: playlist) : model.removeFromLibrary(playlistId: playlist.id)
            }
        }
    }

    static func setAlbum(
        _ album: Album,
        inLibrary: Bool,
        targetPlaylistId: String,
        client: any YTMusicClientProtocol
    ) async throws {
        let libraryAlbum = Album(
            id: album.id,
            title: album.title,
            artists: album.artists,
            thumbnailURL: album.thumbnailURL,
            year: album.year,
            trackCount: album.trackCount,
            libraryTargetId: targetPlaylistId
        )
        try await self.mutate(key: targetPlaylistId) {
            if inLibrary {
                try await client.subscribeToPlaylist(playlistId: targetPlaylistId)
            } else {
                try await client.unsubscribeFromPlaylist(playlistId: targetPlaylistId)
            }
            try Task.checkCancellation()
            LibraryMutationBroadcaster.shared.update { model in
                inLibrary
                    ? model.addToLibrary(album: libraryAlbum)
                    : model.removeFromLibrary(albumId: album.id, targetPlaylistId: targetPlaylistId)
            }
        }
    }

    static func setPodcast(_ show: PodcastShow, subscribed: Bool, client: any YTMusicClientProtocol) async throws {
        try await self.mutate(key: show.id) {
            if subscribed {
                try await client.subscribeToPodcast(showId: show.id)
            } else {
                try await client.unsubscribeFromPodcast(showId: show.id)
            }
            try Task.checkCancellation()
            LibraryMutationBroadcaster.shared.update { model in
                subscribed ? model.addToLibrary(podcast: show) : model.removeFromLibrary(podcastId: show.id)
            }
        }
    }

    static func setArtist(
        _ artist: Artist,
        subscribed: Bool,
        channelId: String,
        client: any YTMusicClientProtocol
    ) async throws {
        let aliases = [channelId, artist.id]
        try await self.mutate(key: LibraryContentIdentity.artistKey(for: channelId)) {
            LibraryMutationBroadcaster.shared.update { model in
                if subscribed {
                    model.addToLibrary(artist: artist, libraryArtistId: artist.hasNavigableId ? artist.id : channelId)
                } else {
                    aliases.forEach { model.removeFromLibrary(artistId: $0) }
                }
            }
            do {
                if subscribed {
                    try await client.subscribeToArtist(channelId: channelId)
                } else {
                    try await client.unsubscribeFromArtist(channelId: channelId)
                }
            } catch {
                LibraryMutationBroadcaster.shared.update { model in
                    aliases.forEach { model.discardOptimisticArtist(artistId: $0) }
                }
                throw error
            }
        }
    }

    static func deletePlaylist(_ playlist: Playlist, client: any YTMusicClientProtocol) async throws {
        try await self.mutate(key: LibraryContentIdentity.playlistKey(for: playlist.id)) {
            let removedPins = SidebarPinnedItemsManager.shared.removePlaylistPins(matching: playlist.id)
            LibraryMutationBroadcaster.shared.update { $0.removeFromLibrary(playlistId: playlist.id) }
            do {
                try await client.deletePlaylist(playlistId: playlist.id)
            } catch {
                SidebarPinnedItemsManager.shared.restore(removedPins)
                LibraryMutationBroadcaster.shared.update { $0.discardOptimisticPlaylist(playlistId: playlist.id) }
                throw error
            }
        }
    }

    static func invalidateResponseCaches() {
        APICache.shared.invalidate(matching: "browse:")
        APICache.shared.invalidate(matching: "playlist/get_add_to_playlist:")
        URLCache.shared.removeAllCachedResponses()
    }

    private static func mutate(key: String, _ operation: @MainActor @escaping () async throws -> Void) async throws {
        let previous = self.keyTails[key]
        let task = Task { @MainActor in
            await previous?.value
            try Task.checkCancellation()
            try await self.withAccountBoundaryTracking(operation)
        }
        let id = UUID()
        let tail = Task {
            await withTaskCancellationHandler {
                _ = await task.result
            } onCancel: {
                task.cancel()
            }
        }
        (self.inFlight[id], self.keyTails[key]) = (tail, tail)
        defer {
            self.inFlight[id] = nil
            if self.keyTails[key] == tail {
                self.keyTails[key] = nil
            }
        }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        self.invalidateResponseCaches()
        self.refreshTask?.cancel()
        self.refreshTask = Task {
            try? await Task.sleep(for: self.reconciliationDelay)
            guard !Task.isCancelled else { return }
            self.invalidateResponseCaches()
            await LibraryMutationBroadcaster.shared.refreshAll()
        }
    }

    @discardableResult
    private static func cancelAll() -> [Task<Void, Never>] {
        let tasks = Array(self.inFlight.values) + [self.refreshTask].compactMap(\.self)
        self.inFlight.removeAll()
        self.refreshTask = nil
        tasks.forEach { $0.cancel() }
        return tasks
    }
}
