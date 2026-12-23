import Foundation

@MainActor
enum PlaylistDetailComposer {
    static func replacingRadioTracks(in detail: TrackCollectionDetail, with allTracks: [Song]) -> TrackCollectionDetail {
        var detail = detail
        detail.collection.trackCount = allTracks.count
        detail.tracks = PlaylistPlaybackActions.tracksForPlaylistPlayback(browseTracks: detail.tracks, queueTracks: allTracks)
        return detail
    }

    static func mergingOriginalMetadata(into detail: TrackCollectionDetail, original: TrackCollection) -> TrackCollectionDetail {
        var detail = detail
        detail.collection = switch (detail.collection, original) {
        case let (.playlist(loaded), .playlist(original)): .playlist(Self.merged(loaded, original: original))
        case let (.album(loaded), .album(original)): .album(Self.merged(loaded, original: original))
        case let (loaded, _): loaded
        }
        detail.collection.thumbnailURL = detail.collection.thumbnailURL ?? original.thumbnailURL ?? detail.tracks.first?.thumbnailURL
        return detail
    }

    private static func merged(_ loaded: Playlist, original: Playlist) -> Playlist {
        var playlist = loaded
        playlist.title = loaded.title == "Unknown Playlist" ? original.title : loaded.title
        playlist.description = loaded.description ?? original.description
        playlist.author = loaded.author ?? Self.fallbackAuthor(original.author)
        playlist.canDelete = loaded.canDelete || original.canDelete
        return playlist
    }

    private static func merged(_ loaded: Album, original: Album) -> Album {
        var album = loaded
        album.title = loaded.title == "Unknown Album" ? original.title : loaded.title
        album.artists = loaded.artists.isEmpty ? original.artists : loaded.artists
        album.year = loaded.year ?? original.year
        album.kind = loaded.kind ?? original.kind
        album.libraryTargetId = loaded.libraryTargetId ?? original.libraryTargetId
        return album
    }

    private static func fallbackAuthor(_ author: Artist?) -> Artist? {
        guard let author else { return nil }
        if author.hasNavigableId {
            return author
        }
        return ParsingHelpers.normalizedLegacyPlaylistAuthorName(author.name).map {
            Artist(
                id: author.id,
                name: $0,
                thumbnailURL: author.thumbnailURL,
                subtitle: author.subtitle,
                profileKind: author.profileKind
            )
        }
    }

    static func uniqueByVideoId(_ tracks: [Song]) -> [Song] {
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.videoId).inserted }
    }
}
