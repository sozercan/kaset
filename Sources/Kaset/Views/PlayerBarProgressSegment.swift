import CoreGraphics
import Foundation

struct PlayerBarProgressMarker: Identifiable, Hashable {
    let id: String
    let fraction: Double
    let title: String?
    let subtitle: String?

    init(id: String, fraction: Double, title: String? = nil, subtitle: String? = nil) {
        self.id = id
        self.fraction = min(max(0, fraction), 1)
        self.title = title
        self.subtitle = subtitle
    }
}

struct PlayerBarProgressSegment: Identifiable, Hashable {
    let id: String
    let start: Double
    let end: Double
    let index: Int
    let count: Int
    let title: String
    var subtitle: String?
    var itemLabel = String(localized: "Track")
    var rangeText = ""

    func contains(_ fraction: Double) -> Bool {
        fraction >= self.start && fraction < self.end
    }

    func playedFraction(at progress: Double) -> CGFloat {
        guard self.end > self.start else { return 0 }
        return CGFloat(min(max(0, (progress - self.start) / (self.end - self.start)), 1))
    }

    func frame(trackWidth: CGFloat, gap: CGFloat) -> ClosedRange<CGFloat> {
        let rawX = CGFloat(self.start) * trackWidth
        let rawWidth = CGFloat(self.end - self.start) * trackWidth
        guard rawWidth > 0 else { return rawX ... rawX }
        let leftGap: CGFloat = self.index == 0 ? 0 : gap / 2
        let rightGap: CGFloat = self.index == self.count - 1 ? 0 : gap / 2
        let scale = leftGap + rightGap > 0 ? min(leftGap + rightGap, max(0, rawWidth - min(1, rawWidth))) / (leftGap + rightGap) : 0
        return rawX + leftGap * scale ... rawX + rawWidth - rightGap * scale
    }

    var detailText: String {
        let ordinal = "\(self.itemLabel) \(self.index + 1)/\(self.count)"
        return self.rangeText.isEmpty ? ordinal : "\(ordinal)  ·  \(self.rangeText)"
    }

    var accessibilityDescription: String {
        ["\(self.itemLabel) \(self.index + 1)/\(self.count)", self.title, self.subtitle ?? "", self.rangeText]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    static func mixTracks(_ tracklist: MixTracklist?, duration: TimeInterval) -> [PlayerBarProgressSegment] {
        guard let tracklist, duration > 0 else { return [] }
        return tracklist.entries.enumerated().map { index, entry in
            let end = entry.endTime ?? duration
            return PlayerBarProgressSegment(
                id: entry.id.uuidString,
                start: min(max(0, entry.startTime / duration), 1),
                end: min(max(0, end / duration), 1),
                index: index,
                count: tracklist.entries.count,
                title: entry.title,
                subtitle: entry.artist,
                rangeText: "\(entry.startTime.playbackClock) – \(end.playbackClock)"
            )
        }
    }
}

extension [PlayerBarProgressSegment] {
    func segment(at fraction: Double) -> PlayerBarProgressSegment? {
        self.last { $0.contains(fraction) }
    }
}
