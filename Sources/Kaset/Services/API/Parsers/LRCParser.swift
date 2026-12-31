import Foundation

enum LRCParser {
    static func parse(_ raw: String) -> SyncedLyrics? {
        var offsetMs = 0
        var lines: [SyncedLyricLine] = []
        for line in raw.components(separatedBy: .newlines) {
            if let metadata = line.wholeMatch(of: #/\[([a-z]+):([^\]]+)\]\s*/#) {
                if metadata.1 == "offset", let offset = Int(metadata.2.trimmingCharacters(in: .whitespaces)) {
                    offsetMs = offset
                }
                continue
            }
            let stamps = line.matches(of: #/\[(\d{2,}):(\d{2})\.(\d{2,3})\]/#)
            let text = line.replacing(#/\[\d{2,}:\d{2}\.\d{2,3}\]|<\d{2,}:\d{2}\.\d{2,3}>/#, with: "")
                .trimmingCharacters(in: .whitespaces)
            lines += stamps.map { stamp in
                let fraction = String(stamp.3.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
                let time = (Int(stamp.1) ?? 0) * 60000 + (Int(stamp.2) ?? 0) * 1000 + (Int(fraction) ?? 0)
                return SyncedLyricLine(timeInMs: max(0, time - offsetMs), duration: 0, text: text)
            }
        }
        guard !lines.isEmpty else { return nil }
        lines.sort { $0.timeInMs < $1.timeInMs }
        if let first = lines.first, first.timeInMs > 300 {
            lines.insert(SyncedLyricLine(timeInMs: 0, duration: 0, text: ""), at: 0)
        }
        for index in lines.indices {
            lines[index].duration = lines.indices.contains(index + 1) ? lines[index + 1].timeInMs - lines[index].timeInMs : 5000
        }
        return SyncedLyrics(lines: lines, source: "Parsed")
    }
}
