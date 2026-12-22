import Foundation

enum YouTubeCommentTimestamps {
    struct Match: Equatable {
        let range: Range<String.Index>
        let time: TimeInterval
    }

    struct Segment: Equatable {
        let text: String
        let link: URL?
    }

    private static let linkPrefix = "kaset-timestamp:"

    static func matches(in text: String, videoDuration: TimeInterval?) -> [Match] {
        guard text.contains(":") else { return [] }
        let pattern = #/(?:[0-9]{1,2}:[0-5][0-9]|[0-9]{1,3}):[0-5][0-9](?!:?[0-9])(?!(?:[AaPp]\.?[Mm]| ?(?:AM|PM|pm|[ap]\.m|[AP]\.M))\b)/#
        return text.matches(of: pattern).compactMap { match in
            guard self.canStart(at: match.range.lowerBound, in: text),
                  let time = ParsingHelpers.parseDuration(String(text[match.range])),
                  videoDuration.map({ time < $0 }) ?? true
            else { return nil }
            return Match(range: match.range, time: time)
        }
    }

    static func segments(of text: String, videoDuration: TimeInterval?) -> [Segment] {
        var segments: [Segment] = []
        var cursor = text.startIndex
        for match in self.matches(in: text, videoDuration: videoDuration) {
            if cursor < match.range.lowerBound {
                segments.append(Segment(text: String(text[cursor ..< match.range.lowerBound]), link: nil))
            }
            segments.append(Segment(text: String(text[match.range]), link: self.link(to: match.time)))
            cursor = match.range.upperBound
        }
        if cursor < text.endIndex {
            segments.append(Segment(text: String(text[cursor...]), link: nil))
        }
        return segments
    }

    static func time(from url: URL) -> TimeInterval? {
        let link = url.absoluteString
        guard link.hasPrefix(self.linkPrefix) else { return nil }
        return Int(link.dropFirst(self.linkPrefix.count)).map(TimeInterval.init)
    }

    private static func link(to time: TimeInterval) -> URL? {
        URL(string: "\(self.linkPrefix)\(Int(time))")
    }

    private static func canStart(at index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return true }
        let previous = text[text.index(before: index)]
        return !previous.isNumber && previous != ":" && !(previous.isASCII && previous.isLetter)
    }
}
