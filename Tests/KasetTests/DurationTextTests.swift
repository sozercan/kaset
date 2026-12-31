import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct DurationTextTests {
    @Test("Accessibility labels give the trailing duration, not numbers in the title", arguments: [
        ("Play Song, 3 minutes, 21 seconds", 201), ("Mix 1 hour, 2 minutes, 5 seconds", 3725), ("Set 2 hours", 7200),
        ("Play 5 minutes alone, 2 minutes, 1 second", 121), ("Song 3 minutes 20 seconds", 200), ("45 seconds", 45),
        ("Play 5 minutes alone", nil), ("Play Song", nil), ("", nil),
    ] as [(String, TimeInterval?)])
    func accessibilityDuration(label: String, expected: TimeInterval?) {
        #expect(ParsingHelpers.accessibilityDuration(label) == expected)
    }

    @Test("Metadata durations add compound units", arguments: [
        ("1 hr 4 min", 3840), ("42 min", 2520), ("1:02:03", 3723), ("1 hr nonsense", nil), ("min", nil),
    ] as [(String, TimeInterval?)])
    func metadataDuration(text: String, expected: TimeInterval?) {
        #expect(SearchMetadata.durationSeconds(text) == expected)
    }

    @Test("Names made of duration letters stay artists", arguments: [("Minutemen", false), ("3 minutes, 20 seconds", true)])
    func naturalLanguageDuration(text: String, expected: Bool) {
        #expect(ParsingHelpers.isNaturalLanguageDuration(text) == expected)
    }

    @Test("Song durations show hours", arguments: [(3725, "1:02:05"), (225, "3:45"), (nil, "--:--")] as [(TimeInterval?, String)])
    func songDuration(duration: TimeInterval?, expected: String) {
        #expect(Song(id: "a", title: "A", artists: [], duration: duration, videoId: "a").durationDisplay == expected)
    }
}
