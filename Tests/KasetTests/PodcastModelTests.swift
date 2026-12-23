import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PodcastModelTests {
    @Test(
        "Episode durations format as clock time or fall back to the server text",
        arguments: [
            (Int?.some(125), String?.none, String?.some("2:05")),
            (3725, nil, "1:02:05"),
            (0, nil, "0:00"),
            (3600, nil, "1:00:00"),
            (3599, nil, "59:59"),
            (nil, "36 min", "36 min"),
            (nil, nil, nil),
        ]
    )
    func formattedDuration(seconds: Int?, fallback: String?, expected: String?) {
        #expect(Self.episode(durationSeconds: seconds, duration: fallback).formattedDuration == expected)
    }

    @Test("Section items take their content's identity and compare by it")
    func sectionItemIdentity() {
        #expect(PodcastSectionItem.show(Self.show(id: "MPSPP123")).id == "MPSPP123")
        #expect(PodcastSectionItem.episode(Self.episode(id: "ep456")).id == "ep456")
        #expect(PodcastSectionItem.show(Self.show(id: "MPSPP123", title: "A")) == .show(Self.show(id: "MPSPP123", title: "B")))
    }

    @Test("Show details and episode pages have more only with a continuation token", arguments: [String?.some("next"), nil])
    func hasMore(token: String?) {
        #expect(PodcastShowDetail(show: Self.show(id: "MPSPP123"), episodes: [], continuationToken: token, isSubscribed: false).hasMore == (token != nil))
        #expect(PodcastEpisodesContinuation(episodes: [], continuationToken: token).hasMore == (token != nil))
    }

    @Test("A playing episode credits the podcast it links to")
    func episodeCreditsItsShow() throws {
        let song = Self.episode(showTitle: "Show", showBrowseId: "MPSPP123").playbackSong
        #expect(song.artists == [.show(id: "MPSPP123", name: "Show")])
        #expect(song.artistsDisplay == "Show")
        guard case let .podcast(show) = song.artists.linked?.destination else {
            Issue.record("The show credit does not open the podcast")
            return
        }
        #expect(show.id == "MPSPP123")

        let restored = try JSONDecoder().decode(Song.self, from: JSONEncoder().encode(song))
        #expect(restored.artists == song.artists)
        #expect(Self.episode(showTitle: "Show").playbackSong.artists == [.text("Show")])
        #expect(Self.episode().playbackSong.artists.isEmpty)
    }

    private static func show(id: String, title: String = "Show") -> PodcastShow {
        PodcastShow(id: id, title: title, author: nil, description: nil, thumbnailURL: nil, episodeCount: nil)
    }

    private static func episode(id: String = "ep", showTitle: String? = nil, showBrowseId: String? = nil, durationSeconds: Int? = nil, duration: String? = nil) -> PodcastEpisode {
        PodcastEpisode(
            id: id,
            title: "Episode",
            showTitle: showTitle,
            showBrowseId: showBrowseId,
            description: nil,
            thumbnailURL: nil,
            publishedDate: nil,
            duration: duration,
            durationSeconds: durationSeconds,
            playbackProgress: 0,
            isPlayed: false
        )
    }
}
