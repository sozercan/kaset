import Foundation

@MainActor
final class LibraryMutationBroadcaster {
    static let shared = LibraryMutationBroadcaster()

    private final class WeakModel {
        weak var value: LibraryViewModel?

        init(_ value: LibraryViewModel) {
            self.value = value
        }
    }

    private var models: [WeakModel] = []

    var libraryViewModels: [LibraryViewModel] {
        self.models.compactMap(\.value)
    }

    func register(_ libraryViewModel: LibraryViewModel) {
        self.models = self.models.filter { $0.value != nil } + [WeakModel(libraryViewModel)]
    }

    func update(_ change: (LibraryViewModel) -> Void) {
        for model in self.libraryViewModels {
            change(model)
            model.markNeedsReloadOnActivation()
        }
    }

    func playlistCreated(_ playlist: Playlist) {
        self.update { $0.addToLibrary(playlist: playlist) }
    }

    func discardCreatedPlaylist(_ playlist: Playlist) {
        self.update { $0.discardOptimisticPlaylist(playlistId: playlist.id) }
    }

    @discardableResult
    func reconcileCreatedPlaylist(_ playlist: Playlist, whileValid isValid: () -> Bool = { true }) async -> Bool {
        await self.refreshAll()
        guard isValid() else {
            self.discardCreatedPlaylist(playlist)
            return false
        }
        return true
    }

    func refreshAll() async {
        await withTaskGroup(of: Void.self) { group in
            for model in self.libraryViewModels {
                group.addTask { await model.refresh() }
            }
        }
    }
}
