import Foundation

@MainActor
enum PlaylistDetailComposer {
    static func replacingRadioTracks(in detail: TrackCollectionDetail, with allTracks: [Song]) -> TrackCollectionDetail {
        var detail = detail
        detail.collection.trackCount = allTracks.count
        detail.entries = PlaylistPlaybackActions.tracksForPlaylistPlayback(browseTracks: detail.tracks, queueTracks: allTracks).map { PlaylistEntry($0) }
        return detail
    }

    static func mergingOriginalMetadata(into detail: TrackCollectionDetail, original: TrackCollection) -> TrackCollectionDetail {
        var detail = detail
        detail.collection = switch (detail.collection, original) {
        case let (.playlist(loaded), .playlist(original)): .playlist(Self.merged(loaded, original: original))
        case let (.album(loaded), .album(original)): .album(Self.merged(loaded, original: original))
        case let (loaded, _): loaded
        }
        detail.collection.thumbnailURL = detail.collection.thumbnailURL ?? original.thumbnailURL ?? detail.entries.first?.song.thumbnailURL
        return detail
    }

    private static func merged(_ loaded: Playlist, original: Playlist) -> Playlist {
        var playlist = loaded
        playlist.title = loaded.title ?? original.title
        playlist.description = loaded.description ?? original.description
        playlist.author = loaded.author ?? original.author
        playlist.canDelete = loaded.canDelete || original.canDelete
        return playlist
    }

    private static func merged(_ loaded: Album, original: Album) -> Album {
        var album = loaded
        album.title = loaded.title ?? original.title
        album.artists = loaded.artists.isEmpty ? original.artists : loaded.artists
        album.year = loaded.year ?? original.year
        album.kind = loaded.kind ?? original.kind
        album.libraryTargetId = loaded.libraryTargetId ?? original.libraryTargetId
        return album
    }

    static func uniqueByVideoId(_ entries: [PlaylistEntry]) -> [PlaylistEntry] {
        var seen = Set<String>()
        return entries.filter { seen.insert($0.song.videoId).inserted }
    }
}
