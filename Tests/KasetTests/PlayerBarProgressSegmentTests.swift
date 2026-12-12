import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.model))
struct PlayerBarProgressSegmentTests {
    @Test("Segment lookup uses half-open boundaries and preserves temporal gaps")
    func segmentLookup() {
        let segments = Self.gapped
        #expect(segments.segment(at: 0)?.id == "first")
        #expect(segments.segment(at: 0.25)?.id == "second")
        #expect(segments.segment(at: 0.55) == nil)
        #expect(segments.segment(at: 0.75)?.id == "third")
    }

    @Test("Played fraction clamps before, within, and after a segment")
    func playedFraction() {
        let segment = Self.gapped[1]
        #expect(segment.playedFraction(at: 0.2) == 0)
        #expect(segment.playedFraction(at: 0.375) == 0.5)
        #expect(segment.playedFraction(at: 0.8) == 1)
        #expect(Self.segment(0.7, 0.6).playedFraction(at: 0.65) == 0)
    }

    @Test("Segment frames keep outer edges flush and split gaps between neighbours")
    func segmentFrames() {
        let thirds = (0 ..< 3).map { Self.segment(Double($0) / 3, Double($0 + 1) / 3, index: $0) }
        let frames = thirds.map { $0.frame(trackWidth: 120, gap: 3) }
        #expect(frames[0] == 0 ... 38.5)
        #expect(frames[1] == 41.5 ... 78.5)
        #expect(frames[2].lowerBound == 81.5)
        #expect(abs(frames[2].upperBound - 120) < 0.0001)

        let invalid = Self.segment(0.6, 0.5).frame(trackWidth: 120, gap: 3)
        #expect(invalid.upperBound - invalid.lowerBound == 0)
        let narrow = Self.segment(0.5, 0.5 + 2.0 / 120).frame(trackWidth: 120, gap: 3)
        #expect(abs(narrow.upperBound - narrow.lowerBound - 1) < 0.0001)
        #expect(narrow.lowerBound >= 60 && narrow.upperBound <= 62.0001)
    }

    @Test("Detail and accessibility text include the item label, title, artist, and range")
    func descriptions() {
        let track = Self.gapped[1]
        #expect(track.detailText == "\(String(localized: "Track")) 2/3  ·  1:00 – 2:00")
        #expect(track.accessibilityDescription == "\(String(localized: "Track")) 2/3, Second, Artist B, 1:00 – 2:00")
    }

    @Test("Mix tracklists become clamped segments with formatted ranges")
    func mixTracks() {
        let tracklist = MixTracklist(
            videoId: "mix",
            entries: [
                MixTrackEntry(startTime: 0, endTime: 60, title: "One", artist: "A"),
                MixTrackEntry(startTime: 60, endTime: nil, title: "Two", artist: "B"),
            ],
            source: .chapters
        )
        let segments = PlayerBarProgressSegment.mixTracks(tracklist, duration: 240)
        #expect(segments.map(\.start) == [0, 0.25])
        #expect(segments.map(\.end) == [0.25, 1])
        #expect(segments[1].rangeText == "1:00 – 4:00")
        #expect(PlayerBarProgressSegment.mixTracks(tracklist, duration: 0).isEmpty)
        #expect(PlayerBarProgressSegment.mixTracks(nil, duration: 240).isEmpty)
    }

    private static func segment(_ start: Double, _ end: Double, index: Int = 1) -> PlayerBarProgressSegment {
        PlayerBarProgressSegment(id: "s\(index)-\(start)", start: start, end: end, index: index, count: 3, title: "Segment")
    }

    private static let gapped = [
        PlayerBarProgressSegment(id: "first", start: 0, end: 0.25, index: 0, count: 3, title: "First", subtitle: "Artist A", rangeText: "0:00 – 1:00"),
        PlayerBarProgressSegment(id: "second", start: 0.25, end: 0.5, index: 1, count: 3, title: "Second", subtitle: "Artist B", rangeText: "1:00 – 2:00"),
        PlayerBarProgressSegment(id: "third", start: 0.6, end: 0.8, index: 2, count: 3, title: "Third", rangeText: "2:30 – 3:30"),
    ]
}
