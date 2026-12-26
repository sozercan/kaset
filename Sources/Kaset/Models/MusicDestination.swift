import Foundation

enum MusicDestination: Hashable {
    case collection(TrackCollection)
    case artist(Artist)
    case link(BrowseLink)
    case topSongs(TopSongsDestination)
    case podcast(PodcastShow)
    case discography(ArtistSeeAllDestination)
    case artistEpisodes(ArtistSeeAllDestination)

    static func album(_ album: Album) -> Self {
        .collection(.album(album))
    }

    static func playlist(_ playlist: Playlist) -> Self {
        .collection(.playlist(playlist))
    }
}
