import Foundation

enum NowPlayingTextTemplate {
    static let defaultTemplate = "{artist} - {title}"

    static let placeholders = [
        "{title}",
        "{artist}",
        "{album}",
        "{duration}",
        "{state}",
        "{source}",
        "{url}",
    ]

    static func render(_ template: String, snapshot: NowPlayingTrackSnapshot) -> String {
        let resolved = template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? Self.defaultTemplate
            : template
        let values = Dictionary(uniqueKeysWithValues: Self.values(for: snapshot))

        var output = ""
        var index = resolved.startIndex
        while index < resolved.endIndex {
            let character = resolved[index]

            if character == "\\" {
                let next = resolved.index(after: index)
                if next < resolved.endIndex, resolved[next] == "n" {
                    output.append("\n")
                    index = resolved.index(after: next)
                    continue
                }
            }

            if character == "{", let token = Self.token(at: index, in: resolved, values: values) {
                output += values[token] ?? ""
                index = resolved.index(index, offsetBy: token.count)
                continue
            }

            output.append(character)
            index = resolved.index(after: index)
        }

        return Self.paddedForScrolling(output)
    }

    private static func token(at index: String.Index, in template: String, values: [String: String]) -> String? {
        let remainder = template[index...]
        return values.keys
            .filter { remainder.hasPrefix($0) }
            .max { $0.count < $1.count }
    }

    static func paddedForScrolling(_ text: String) -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }
        return " \(text) "
    }

    static func values(for snapshot: NowPlayingTrackSnapshot) -> [(String, String)] {
        [
            ("{title}", snapshot.title),
            ("{artist}", snapshot.artist),
            ("{album}", snapshot.album),
            ("{duration}", self.formatDuration(snapshot.duration)),
            ("{state}", snapshot.state),
            ("{source}", snapshot.source),
            ("{url}", snapshot.url),
        ]
    }

    static func formatDuration(_ duration: TimeInterval?) -> String {
        guard let duration, duration.isFinite, duration > 0 else { return "" }
        let total = Int(duration.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
