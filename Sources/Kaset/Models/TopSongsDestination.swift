import Foundation

struct TopSongsDestination: Hashable {
    let artistId: ChannelID
    let artistName: String
    let title: String
    let songs: [Song]
    let songsBrowseId: String?
    let songsParams: String?

    init(
        artistId: ChannelID,
        artistName: String,
        title: String = String(localized: "Top songs"),
        songs: [Song],
        songsBrowseId: String?,
        songsParams: String?
    ) {
        self.artistId = artistId
        self.artistName = artistName
        self.title = title
        self.songs = songs
        self.songsBrowseId = songsBrowseId
        self.songsParams = songsParams
    }
}
