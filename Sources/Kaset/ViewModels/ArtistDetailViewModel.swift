import Foundation
import Observation

@MainActor
@Observable
final class ArtistDetailViewModel {
    static let previewSongCount = 5

    let client: any YTMusicClientProtocol
    private(set) var loadingState: LoadingState = .idle
    private(set) var artistDetail: ArtistDetail?
    private(set) var isSubscribing = false
    private let artist: Artist

    var displayName: String {
        let name = self.artistDetail?.name ?? self.artist.name
        return self.artist.name.isEmpty && name == "Unknown Artist" ? String(localized: "Unknown Artist") : name
    }

    private let libraryViewModel: LibraryViewModel?
    @ObservationIgnored private var allSongs: [Song] = []

    init(artist: Artist, client: any YTMusicClientProtocol, libraryViewModel: LibraryViewModel? = nil) {
        self.artist = artist
        self.client = client
        self.libraryViewModel = libraryViewModel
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
        self.loadingState = .loading
        do {
            self.artistDetail = try await self.merged(self.client.getArtist(id: self.artist.id))
            self.loadingState = .loaded
        } catch is CancellationError {
            self.loadingState = .idle
        } catch {
            self.loadingState = .error(LoadingError(from: error))
        }
    }

    func refresh() async {
        self.artistDetail = nil
        self.allSongs = []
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
            self.artistDetail?.isSubscribed = !detail.isSubscribed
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

    private func merged(_ detail: ArtistDetail) -> ArtistDetail {
        let keepsRouteName = detail.name == "Unknown Artist" && !["", "Unknown Artist"].contains(self.artist.name)
        let name = keepsRouteName ? self.artist.name : detail.artist.name
        let thumbnailURL = detail.thumbnailURL ?? self.artist.thumbnailURL
        let profileKind = detail.profileKind == .unknown ? self.artist.profileKind : detail.profileKind
        guard name != detail.artist.name || thumbnailURL != detail.thumbnailURL || profileKind != detail.profileKind else {
            return detail
        }
        var detail = detail
        detail.artist = Artist(
            id: detail.artist.id,
            name: name,
            thumbnailURL: thumbnailURL,
            subtitle: detail.artist.subtitle ?? self.artist.subtitle,
            profileKind: profileKind
        )
        detail.thumbnailURL = thumbnailURL
        return detail
    }
}
