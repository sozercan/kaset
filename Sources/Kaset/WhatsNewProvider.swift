import Foundation

enum WhatsNewProvider {
    static let fallbackCollection = [
        WhatsNew(
            version: "1.0.0",
            content: .features([
                .init(icon: "play.circle.fill", title: "Background Playback", subtitle: "Keep listening even when the window is closed"),
                .init(icon: "rectangle.grid.2x2.fill", title: "Native Interface", subtitle: "Built with SwiftUI for a true macOS experience"),
                .init(icon: "keyboard.fill", title: "Media Keys", subtitle: "Control playback with your keyboard"),
                .init(
                    icon: "person.crop.circle.badge.checkmark",
                    title: "Guest Browsing",
                    subtitle: "Browse public music and videos without signing in"
                ),
            ]),
            learnMoreURL: URL(string: "https://github.com/sozercan/kaset/releases")
        ),
    ]

    private static let preferredHeadings: Set = ["whats new", "whats changed"]
    private static let hiddenHeadings: Set = ["whats new", "whats changed", "installation", "verification", "new contributors", "full changelog"]

    static func fetchWhatsNew(
        for version: WhatsNew.Version = .current(),
        store: WhatsNewVersionStore = WhatsNewVersionStore(),
        respectingPresentedVersions: Bool = true,
        session: URLSession = .shared
    ) async -> WhatsNew? {
        if respectingPresentedVersions, store.hasPresented(version) {
            return nil
        }
        for tag in self.releaseTags(for: version) {
            if let release = await self.fetchRelease(tag: tag, session: session), release.version == version {
                return release
            }
        }
        return self.fallbackCollection.first { $0.version == version }
    }

    private static func releaseTags(for version: WhatsNew.Version) -> [String] {
        guard version.patch == 0 else { return ["v\(version)"] }
        let shortForms = ["v\(version.major).\(version.minor)\(version.suffix)"] + (version.minor == 0 ? ["v\(version.major)\(version.suffix)"] : [])
        return ["v\(version)"] + shortForms
    }

    private static func fetchRelease(tag: String, session: URLSession) async -> WhatsNew? {
        guard let url = URL(string: "https://api.github.com/repos/sozercan/kaset/releases/tags/\(tag)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSON(data: data),
              let tagName = json["tag_name"].string,
              let body = json["body"].string,
              let htmlURL = json["html_url"].string
        else { return nil }
        let version = WhatsNew.Version(tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName)
        return WhatsNew(version: version, content: .releaseNotes(self.cleanReleaseBody(body)), learnMoreURL: URL(string: htmlURL))
    }

    static func cleanReleaseBody(_ body: String) -> String {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var kept: [String] = []
        var hiddenLevel: Int?
        for line in self.preferredSection(of: lines) {
            let heading = MarkdownHeading(line)
            if let hiddenLevel, (heading?.level ?? .max) > hiddenLevel {
                continue
            }
            hiddenLevel = heading.flatMap { self.hiddenHeadings.contains($0.text) ? $0.level : nil }
            let isBlank = line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hiddenLevel == nil, !isBlank || kept.last.map({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) == true {
                kept.append(line)
            }
        }
        while kept.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            kept.removeLast()
        }
        return kept.joined(separator: "\n")
    }

    private static func preferredSection(of lines: [String]) -> [String] {
        guard let start = lines.firstIndex(where: { MarkdownHeading($0).map { self.preferredHeadings.contains($0.text) } == true }),
              let level = MarkdownHeading(lines[start])?.level
        else { return lines }
        let rest = lines[(start + 1)...]
        return Array(rest.prefix { (MarkdownHeading($0)?.level ?? .max) > level })
    }
}

struct MarkdownHeading {
    let level: Int
    let text: String

    init?(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let level = trimmed.prefix { $0 == "#" }.count
        let remainder = trimmed.dropFirst(level)
        guard (1 ... 6).contains(level), remainder.first == " " else { return nil }
        self.level = level
        self.text = remainder
            .replacing(/\s+#+$/, with: "")
            .replacing(/[’‘']/, with: "")
            .replacing(/\s+/, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}
