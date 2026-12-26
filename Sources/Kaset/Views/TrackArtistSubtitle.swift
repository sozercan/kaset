import Foundation

enum TrackArtistSubtitle {
    static func isRedundant(trackArtists: [String], albumArtists: [String]) -> Bool {
        let track = Set(trackArtists.map { $0.lowercased() })
        let album = Set(albumArtists.map { $0.lowercased() })
        return !track.isEmpty && track == album
    }
}
