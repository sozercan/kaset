import Foundation

struct NowPlayingTrackSnapshot: Equatable {
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval?
    let state: String
    let source: String
    let url: String

    init(
        title: String,
        artist: String = "",
        album: String = "",
        duration: TimeInterval? = nil,
        state: String,
        source: String,
        url: String = ""
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.state = state
        self.source = source
        self.url = url
    }
}
