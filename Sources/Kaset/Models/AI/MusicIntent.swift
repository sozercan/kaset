import Foundation

enum MusicIntent: Equatable {
    enum Control: Equatable {
        case pause
        case resume
        case skip
        case previous
        case like
        case dislike
        case clearQueue
        case shuffleQueue
        case toggleShuffle
    }

    enum Source: Equatable {
        case search
        case charts
        case moodsAndGenres(terms: [String])
    }

    struct Query: Equatable {
        let text: String
        let description: String
        let source: Source
    }

    case control(Control)
    case inspectQueue
    case play(Query)
    case queue(Query)
    case shuffleLikedSongs
    case search(String)
}
