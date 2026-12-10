import Foundation

@MainActor
enum PlaylistDetailComposer {
    static func replacingRadioTracks(in detail: PlaylistDetail, with allTracks: [Song], original: Playlist) -> PlaylistDetail {
        let playlist = Playlist(
            id: detail.id,
            title: detail.title,
            description: detail.description,
            thumbnailURL: detail.thumbnailURL,
            trackCount: allTracks.count,
            author: detail.author,
            canDelete: detail.canDelete || original.canDelete
        )
        return PlaylistDetail(
            playlist: playlist,
            tracks: PlaylistPlaybackActions.tracksForPlaylistPlayback(browseTracks: detail.tracks, queueTracks: allTracks),
            duration: detail.duration,
            libraryTargetId: detail.libraryTargetId ?? original.libraryTargetId
        )
    }

    static func mergingOriginalMetadata(into detail: PlaylistDetail, original: Playlist) -> PlaylistDetail {
        let thumbnailURL = detail.thumbnailURL ?? original.thumbnailURL ?? detail.tracks.first?.thumbnailURL
        let fallbackTitle = Self.fallbackTitle(for: detail, original: original)
        guard fallbackTitle != nil || (detail.thumbnailURL == nil && thumbnailURL != nil) else { return detail }
        let playlist = Playlist(
            id: original.id,
            title: fallbackTitle ?? detail.title,
            description: detail.description ?? original.description,
            thumbnailURL: thumbnailURL,
            trackCount: max(detail.tracks.count, detail.trackCount ?? 0, original.trackCount ?? 0),
            author: detail.author ?? Self.fallbackAuthor(original.author),
            canDelete: detail.canDelete || original.canDelete
        )
        return PlaylistDetail(
            playlist: playlist,
            tracks: detail.tracks,
            duration: detail.duration,
            libraryTargetId: detail.libraryTargetId ?? original.libraryTargetId
        )
    }

    private static func fallbackTitle(for detail: PlaylistDetail, original: Playlist) -> String? {
        guard detail.title == "Unknown Playlist" else { return nil }
        if !["", "Unknown Playlist"].contains(original.title) {
            return original.title
        }
        guard detail.isAlbum else { return nil }
        let albumTitles = Set(detail.tracks.compactMap(\.album?.title).filter { !$0.isEmpty })
        return albumTitles.count == 1 ? albumTitles.first : nil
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

    static func detail(_ detail: PlaylistDetail, tracks: [Song], trackCount: Int?) -> PlaylistDetail {
        let playlist = Playlist(
            id: detail.id,
            title: detail.title,
            description: detail.description,
            thumbnailURL: detail.thumbnailURL,
            trackCount: trackCount,
            author: detail.author,
            canDelete: detail.canDelete
        )
        return PlaylistDetail(
            playlist: playlist,
            tracks: tracks,
            duration: detail.duration,
            libraryTargetId: detail.libraryTargetId
        )
    }
}
