import AppIntents
import CoreSpotlight
import Foundation

protocol LibrarySpotlightIndex: Sendable {
    func replaceAll(playlists: [PlaylistEntity], albums: [AlbumEntity]) async throws
}

struct CoreSpotlightLibraryIndex: LibrarySpotlightIndex {
    func replaceAll(playlists: [PlaylistEntity], albums: [AlbumEntity]) async throws {
        let index = CSSearchableIndex.default()
        try await index.deleteAppEntities(ofType: PlaylistEntity.self)
        try await index.deleteAppEntities(ofType: AlbumEntity.self)
        if !playlists.isEmpty {
            try await index.indexAppEntities(playlists)
        }
        if !albums.isEmpty {
            try await index.indexAppEntities(albums)
        }
    }
}

@MainActor
final class SpotlightLibraryIndexer {
    private let index: any LibrarySpotlightIndex
    private let debounce: Duration
    private let retryDelay: Duration
    private var indexedLibrary: AppIntentsLibrary?
    private var pendingTask: Task<Void, Never>?

    init(index: any LibrarySpotlightIndex = CoreSpotlightLibraryIndex(), debounce: Duration = .seconds(1), retryDelay: Duration = .seconds(5)) {
        self.index = index
        self.debounce = debounce
        self.retryDelay = retryDelay
    }

    func update(_ library: AppIntentsLibrary) {
        guard library != self.indexedLibrary else { return }
        self.indexedLibrary = library
        let playlists = library.playablePlaylists.map(PlaylistEntity.init(playlist:))
        let albums = library.playableAlbums.map(AlbumEntity.init(album:))
        let previous = self.pendingTask
        previous?.cancel()
        self.pendingTask = Task { [index, debounce, retryDelay] in
            try? await Task.sleep(for: debounce)
            await previous?.value
            for attempt in 0 ..< 3 {
                guard !Task.isCancelled else { return }
                do {
                    return try await index.replaceAll(playlists: playlists, albums: albums)
                } catch {
                    DiagnosticsLogger.appIntents.error("Spotlight indexing attempt \(attempt + 1) failed: \(error.localizedDescription)")
                }
                if attempt < 2 {
                    try? await Task.sleep(for: retryDelay * (1 << attempt))
                }
            }
        }
    }

    func waitForPendingUpdate() async {
        await self.pendingTask?.value
    }
}
