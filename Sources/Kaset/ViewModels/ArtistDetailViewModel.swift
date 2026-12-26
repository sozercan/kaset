import Foundation
import Observation

@MainActor
@Observable
final class ArtistDetailViewModel {
    static let previewSongCount = 5

    let client: any YTMusicClientProtocol
    private(set) var detail = Loadable<ArtistDetail>.idle
    private(set) var isSubscribing = false
    private let artist: Artist
    private let libraryViewModel: LibraryViewModel?
    @ObservationIgnored private var allSongs: [Song] = []

    init(artist: Artist, client: any YTMusicClientProtocol, libraryViewModel: LibraryViewModel? = nil) {
        self.artist = artist
        self.client = client
        self.libraryViewModel = libraryViewModel
    }

    var loadingState: LoadingState {
        self.detail.state
    }

    var artistDetail: ArtistDetail? {
        self.detail.value
    }

    var displayedSongs: [Song] {
        Array((self.artistDetail?.songs ?? []).prefix(Self.previewSongCount))
    }

    var hasMoreSongs: Bool {
        guard let detail = self.artistDetail else { return false }
        return detail.songs.count > Self.previewSongCount || detail.hasMoreSongs
    }

    func load() async {
        guard self.loadingState != .loading else { return }
        self.detail = .loading
        do {
            self.detail = try await .loaded(self.client.getArtist(self.artist))
        } catch {
            self.detail = Loadable(failure: error)
        }
    }

    func refresh() async {
        await self.load()
    }

    func toggleSubscription() async {
        guard let detail = self.artistDetail, let channelId = detail.channelId else { return }
        self.isSubscribing = true
        defer { self.isSubscribing = false }
        do {
            if detail.isSubscribed {
                try await SongActionsHelper.unsubscribeFromArtist(
                    detail.artist,
                    channelId: channelId,
                    client: self.client,
                    libraryViewModel: self.libraryViewModel
                )
            } else {
                try await SongActionsHelper.subscribeToArtist(
                    detail.artist,
                    channelId: channelId,
                    client: self.client,
                    libraryViewModel: self.libraryViewModel
                )
            }
            self.detail.update { $0.isSubscribed = !detail.isSubscribed }
        } catch {
            DiagnosticsLogger.api.error("Failed to toggle subscription: \(error.localizedDescription)")
        }
    }

    func getAllSongs() async -> [Song] {
        guard self.allSongs.isEmpty else { return self.allSongs }
        guard let detail = self.artistDetail, let browseId = detail.songsBrowseId,
              let songs = try? await self.client.getArtistSongs(browseId: browseId, params: detail.songsParams),
              !songs.isEmpty
        else {
            return self.artistDetail?.songs ?? []
        }
        self.allSongs = songs
        return songs
    }
}
