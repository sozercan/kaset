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

        var output = resolved
        for (token, value) in Self.values(for: snapshot) {
            output = output.replacingOccurrences(of: token, with: value)
        }
        output = output.replacingOccurrences(of: "\\n", with: "\n")
        return Self.paddedForScrolling(output)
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
