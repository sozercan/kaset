import SwiftUI

struct AddToPlaylistContextMenu: View {
    private enum LoadState {
        case idle
        case loading
        case loaded(AddToPlaylistMenu)
        case failed(String)
    }

    private struct TimedOut: Error {}

    private static let loadTimeout: Duration = .seconds(12)

    let song: Song
    let client: any YTMusicClientProtocol

    @Environment(AuthService.self) private var authService
    @Environment(PlayerService.self) private var playerService
    @State private var loadState = LoadState.idle
    @State private var isCreatingPlaylist = false

    var body: some View {
        if self.authService.hasPersonalAccount {
            Menu {
                Group {
                    self.options
                    if case let .loaded(menu) = self.loadState, menu.canCreatePlaylist {
                        Divider()
                        Button {
                            self.createPlaylist()
                        } label: {
                            Label(
                                self.isCreatingPlaylist ? "Creating Playlist…" : "Create Playlist…",
                                systemImage: "plus.rectangle.on.rectangle"
                            )
                        }
                        .disabled(self.isCreatingPlaylist)
                    }
                }
                .onAppear(perform: self.loadIfNeeded)
            } label: {
                Label(String(localized: "Add to Playlist"), systemImage: "text.badge.plus")
            }
            .onAppear(perform: self.loadIfNeeded)
        }
    }

    @ViewBuilder
    private var options: some View {
        switch self.loadState {
        case .idle, .loading:
            Label(String(localized: "Loading Playlists…"), systemImage: "hourglass")
        case let .loaded(menu) where menu.options.isEmpty:
            Label(String(localized: "No Playlists"), systemImage: "music.note.list")
        case let .loaded(menu):
            ForEach(menu.options) { option in
                Button {
                    Task { await LibraryMutationActions.addSongToPlaylist(self.song, playlist: option, client: self.client) }
                } label: {
                    Label(option.title, systemImage: option.isSelected ? "checkmark.circle.fill" : "music.note.list")
                }
                .disabled(option.isSelected)
            }
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
            Button {
                Task { await self.load(forceRefresh: true) }
            } label: {
                Label(String(localized: "Retry Loading Playlists"), systemImage: "arrow.clockwise")
            }
        }
    }

    private func loadIfNeeded() {
        guard case .idle = self.loadState else { return }
        Task { await self.load(forceRefresh: false) }
    }

    private func load(forceRefresh: Bool) async {
        self.loadState = .loading
        if forceRefresh {
            APICache.shared.invalidate(matching: "playlist/get_add_to_playlist:")
        }
        let client = self.client
        let videoId = self.song.videoId
        do {
            let menu = try await withThrowingTaskGroup(of: AddToPlaylistMenu.self) { group in
                group.addTask { try await client.getAddToPlaylistOptions(videoId: videoId) }
                group.addTask {
                    try await Task.sleep(for: Self.loadTimeout)
                    throw TimedOut()
                }
                defer { group.cancelAll() }
                guard let result = try await group.next() else { throw CancellationError() }
                return result
            }
            self.loadState = .loaded(menu)
        } catch is CancellationError {
            self.loadState = .idle
        } catch {
            self.loadState = .failed("Unable to Load Playlists")
            DiagnosticsLogger.ui.error("Failed to load add-to-playlist options: \(error.localizedDescription)")
        }
    }

    private func createPlaylist() {
        guard !self.isCreatingPlaylist else { return }
        let owner = self.playerService.library.accountMutationOwner
        let isValid = { self.playerService.acceptsAccountMutationOwner(owner) }
        SongActionsHelper.presentCreatePlaylistDialog(
            informativeText: "Create a private playlist and add \"\(self.song.displayTitle)\" to it.",
            request: SongActionsHelper.PlaylistCreationRequest(
                client: self.client,
                videoIds: [self.song.videoId],
                thumbnailURL: self.song.thumbnailURL,
                whileValid: isValid
            ),
            onWillCreate: {
                guard !self.isCreatingPlaylist else { return false }
                self.isCreatingPlaylist = true
                return true
            },
            completion: { result in
                self.isCreatingPlaylist = false
                guard isValid() else { return }
                switch result {
                case .success:
                    Task { await self.load(forceRefresh: true) }
                case let .failure(failure):
                    self.loadState = .failed(failure.message)
                }
            }
        )
    }
}
