import Foundation
import Testing
@testable import Kaset

private let fiveTracks = ["Artist A - Track One", "Artist B - Track Two", "Artist C - Track Three", "Artist D - Track Four", "Artist E - Track Five"]
private let threeTracks = Array(fiveTracks.prefix(3))
private let threeTrackTimes = ["00:00", "03:00", "06:00"]

private func rows(_ times: [String], _ titles: [String]) -> String {
    zip(times, titles).map { "\($0) \($1)" }.joined(separator: "\n")
}

private func expected(_ starts: [Int], _ titles: [String]) -> [String] {
    zip(starts, titles).map { "\($0) \($1)" }
}

private struct DescriptionCase: CustomTestStringConvertible {
    let testDescription: String
    let videoTitle: String
    let description: String
    let entries: [String]

    init(_ name: String, _ videoTitle: String, _ description: String, _ entries: [String]) {
        self.testDescription = name
        self.videoTitle = videoTitle
        self.description = description
        self.entries = entries
    }
}

private let descriptionCases: [DescriptionCase] = [
    DescriptionCase(
        "Heading among prose with mixed timestamp styles", "Description Mix",
        "Notes before the tracklist block.\n\nTracklist:\n00:00 - Artist A - Track One\n03:15 Artist B – Track Two\n[06:30] Artist C — Track Three\n\nMore links after the tracklist.",
        expected([0, 195, 390], threeTracks)
    ),
    DescriptionCase("Leading hours", "Mix", "Tracklist:\n0:00 A - One\n1:02:03 B - Two\n2:00:00 C - Three", ["0 A - One", "3723 B - Two", "7200 C - Three"]),
    DescriptionCase("Trailing timestamps", "Mix", "Tracklist:\nA - One 0:00\nB - Two 1:02:03\nC - Three 2:00:00", ["0 A - One", "3723 B - Two", "7200 C - Three"]),
    DescriptionCase("Bracketed timestamps", "Mix", "Tracklist:\n[0:00] A - One\n[1:02:03] B - Two\n[2:00:00] C - Three", ["0 A - One", "3723 B - Two", "7200 C - Three"]),
    DescriptionCase("Parenthesized timestamps", "Mix", "Tracklist:\n(0:00) A - One\n(1:02:03) B - Two\n(2:00:00) C - Three", ["0 A - One", "3723 B - Two", "7200 C - Three"]),
    DescriptionCase("Numbered rows", "Mix", "Tracklist:\n1. A - One 0:00\n2. B - Two 1:02:03\n3. C - Three 2:00:00", ["0 A - One", "3723 B - Two", "7200 C - Three"]),
    DescriptionCase(
        "Longest increasing run", "Techno Mix",
        "Tracklist:\n12:00 Premiere starts\n" + rows(["00:00", "03:00", "06:00", "09:00", "15:00"], fiveTracks),
        expected([0, 180, 360, 540, 900], fiveTracks)
    ),
    DescriptionCase(
        "Longest valid block beats artist count", "Progressive Session",
        rows(["00:00", "04:00", "08:00", "12:00", "16:00"], fiveTracks) + "\nAlternate sequence:\n"
            + rows(["00:00", "03:00", "06:00", "09:00", "12:00", "15:00", "18:00", "21:00"], Array(fiveTracks.prefix(4)) + ["Drift", "Glow", "Horizon", "Finale"]),
        expected([0, 180, 360, 540, 720, 900, 1080, 1260], Array(fiveTracks.prefix(4)) + ["Drift", "Glow", "Horizon", "Finale"])
    ),
    DescriptionCase("Invalid timestamp before a valid one", "Mix", "Tracklist:\n1:75:00 typo then 0:00 A - One\n1:00 B - Two\n2:00 C - Three", ["0 A - One", "60 B - Two", "120 C - Three"]),
    DescriptionCase(
        "Structured duplicate rows win", "Duplicated Mix",
        "Summary:\n" + rows(threeTrackTimes, ["Intro - Welcome", "Host - Segment", "Outro - Closing"]) + "\nTracklist:\n" + rows(threeTrackTimes, threeTracks),
        expected([0, 180, 360], threeTracks)
    ),
    DescriptionCase("Cumulative minutes above 99", "Long Mix", "Tracklist:\n" + rows(["00:00", "99:59", "100:05"], threeTracks), expected([0, 5999, 6005], threeTracks)),
    DescriptionCase("Agenda", "Conference Agenda", rows(threeTrackTimes, ["Introduction", "Sponsor", "Q&A"]), []),
    DescriptionCase("Headed title-only rows", "Title-only Mix", "Tracklist:\n" + rows(threeTrackTimes, ["Intro", "First Song", "Finale"]), expected([0, 180, 360], ["Intro", "First Song", "Finale"])),
    DescriptionCase("Inline heading", "Inline", "Tracklist: 00:00 Intro\n03:00 First Song\n06:00 Finale", expected([0, 180, 360], ["Intro", "First Song", "Finale"])),
    DescriptionCase(
        "Heading applies to the first run only", "Music and Talk",
        "Tracklist:\n" + rows(threeTrackTimes, threeTracks) + "\n" + rows(["00:00", "10:00", "20:00", "30:00"], ["Welcome", "Keynote", "Q&A", "Closing"]),
        expected([0, 180, 360], threeTracks)
    ),
    DescriptionCase("Negated tracklist prose", "Conference Agenda", "No tracklist is available.\n" + rows(["00:00", "10:00", "30:00"], ["Host - Welcome", "Jane Doe - Keynote", "Panel - Q&A"]), []),
    DescriptionCase("Heading separated by prose", "Conference Agenda", "Tracklist:\nUnavailable\n" + rows(["00:00", "10:00", "30:00"], ["Welcome", "Keynote", "Q&A"]), []),
    DescriptionCase("Dash agenda", "Conference Agenda", rows(["00:00", "10:00", "30:00"], ["Host - Welcome", "Jane Doe - Keynote", "Panel - Q&A"]), []),
    DescriptionCase(
        "Long dash agenda", "Conference Agenda",
        rows(["00:00", "10:00", "20:00", "30:00", "40:00"], ["Host - Welcome", "Jane Doe - Keynote", "Panel - Q&A", "Sponsor - Demo", "Host - Closing"]), []
    ),
    DescriptionCase("Headingless mix", "Deep Progressive Techno #11", rows(["00:00", "08:40", "15:15", "23:00", "30:00"], fiveTracks), expected([0, 520, 915, 1380, 1800], fiveTracks)),
    DescriptionCase(
        "Blank-separated headingless mix", "Techno Mix",
        rows(["00:00", "08:40", "15:15", "23:00", "30:00"], fiveTracks).replacingOccurrences(of: "\n", with: "\n\n"),
        expected([0, 520, 915, 1380, 1800], fiveTracks)
    ),
    DescriptionCase(
        "Localized heading", "Sesión progresiva",
        "Lista de canciones:\n" + rows(["00:00", "04:00", "08:00"], ["Artista A - Canción Uno", "Artista B - Canción Dos", "Artista C - Canción Tres"]),
        expected([0, 240, 480], ["Artista A - Canción Uno", "Artista B - Canción Dos", "Artista C - Canción Tres"])
    ),
    DescriptionCase(
        "Presentation title words do not veto song rows", "Progressive House Podcast #42",
        rows(["00:00", "04:00", "08:00", "12:00", "16:00"], ["A - Welcome Home", "B - Opening Night", "C - Night Drive", "D - Pulse", "E - Afterglow"]),
        expected([0, 240, 480, 720, 960], ["A - Welcome Home", "B - Opening Night", "C - Night Drive", "D - Pulse", "E - Afterglow"])
    ),
    DescriptionCase(
        "Agenda words in song titles", "Deep House Mix",
        rows(["00:00", "04:00", "08:00"], ["A - Welcome Home", "B - Opening Night", "C - Closing Time"]),
        expected([0, 240, 480], ["A - Welcome Home", "B - Opening Night", "C - Closing Time"])
    ),
    DescriptionCase(
        "Highly structured headingless rows", "Progressive House Session",
        rows((0 ..< 8).map { String(format: "%02d:00", $0 * 5) }, (0 ..< 8).map { "Artist \($0) - Track \($0)" }),
        expected((0 ..< 8).map { $0 * 300 }, (0 ..< 8).map { "Artist \($0) - Track \($0)" })
    ),
    DescriptionCase(
        "Music-topic agenda", "Techno Music Conference Discussion",
        rows(["00:00", "05:00", "10:00", "15:00", "20:00"], ["Host - Welcome", "Guest - Context", "Panel - Discussion", "Sponsor - Demo", "Host - Closing"]), []
    ),
    DescriptionCase(
        "Electronic music workshop", "Electronic Music Workshop",
        rows(["00:00", "05:00", "10:00", "15:00", "20:00"], ["Alice - Opening remarks", "Bob - Production context", "Carol - Sound design demo", "Dave - Panel discussion", "Alice - Closing remarks"]), []
    ),
    DescriptionCase("Partial timestamp component", "Mix", "Tracklist:\n" + rows(threeTrackTimes + ["12:345"], threeTracks + ["Fake Artist - Fake Track"]), expected([0, 180, 360], threeTracks)),
    DescriptionCase(
        "Blank-separated headed groups", "Mix",
        "Tracklist:\n" + rows(threeTrackTimes, threeTracks) + "\n\n" + rows(["09:00", "12:00"], Array(fiveTracks.suffix(2))),
        expected([0, 180, 360, 540, 720], fiveTracks)
    ),
    DescriptionCase(
        "Explicit heading beats a longer agenda", "Techno Music Discussion",
        rows(["00:00", "05:00", "10:00", "15:00", "20:00"], ["Host - Welcome", "Guest - Context", "Panel - Discussion", "Sponsor - Demo", "Host - Closing"])
            + "\nTracklist:\n" + rows(["00:00", "08:00", "16:00"], threeTracks),
        expected([0, 480, 960], threeTracks)
    ),
    DescriptionCase(
        "Overflowing components", "Overflow",
        "Tracklist:\n" + rows(["00:00", "03:15", "06:30", "9223372036854775808:03:15"], threeTracks + ["Fake Artist - Fake Track"]),
        expected([0, 195, 390], threeTracks)
    ),
]

@Suite(.tags(.model))
struct MixDescriptionParserTests {
    @Test("Parses description tracklists", arguments: descriptionCases)
    private func parse(_ testCase: DescriptionCase) {
        let tracklist = MixDescriptionParser.tracklist(description: testCase.description, videoTitle: testCase.videoTitle, videoId: "v")
        let rendered = (tracklist?.entries ?? []).map { entry in
            "\(Int(entry.startTime)) \(entry.artist.map { "\($0) - " } ?? "")\(entry.title)"
        }
        #expect(rendered == testCase.entries)
    }

    @Test("Description entries end at the next start and the last uses the video duration")
    func endTimes() throws {
        let description = "Tracklist:\n" + rows(threeTrackTimes, threeTracks)
        let tracklist = try #require(MixDescriptionParser.tracklist(description: description, videoTitle: nil, videoId: "v"))
        #expect(tracklist.source == .description)
        #expect(tracklist.entries.map(\.endTime) == [180, 360, nil])
        #expect(tracklist.effectiveDuration(for: tracklist.entries[2], videoDuration: 420) == 60)
    }
}
