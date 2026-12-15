import Foundation

enum ResponseSummary {
    static func live(_ json: JSON, verbose: Bool, target: Target, search: SearchAudit.Context = .automatic) -> String {
        let keys = json.object.keys.sorted()
        var output = "📋 Top-level keys (\(keys.count)): \(keys.joined(separator: ", "))\n"
        if json["error"].exists {
            return output + "❌ Error: \(Section.scalar(json["error", "code"])) - \(Section.scalar(json["error", "message"]))\n"
        }
        output += Self.structure(json, middle: Self.tabs(json, verbose: verbose)) { $0 }
        output += [Self.playlist, Self.occurrenceSources, Self.albumTargets, Self.chapters, Self.libraryFeedback, Self.byline, Self.navigation]
            .map { $0.render(json) }.joined()
        output += target == .music ? SearchAudit.summary(json, context: search) : ""
        return output + Self.histogram(json)
    }

    static func saved(_ json: JSON) -> String {
        let keys = json.object.keys.map(Discovery.schemaKey).sorted()
        let output = "📋 Top-level keys (\(keys.count)): \(keys.joined(separator: ", "))\n"
        if json["error"].exists {
            return output + "❌ Error object keys: {\(json["error"].object.keys.map(Discovery.schemaKey).sorted().joined(separator: ", "))} (values redacted)\n"
        }
        return output + Self.structure(json, key: Discovery.schemaKey)
            + [Self.occurrenceSources, Self.albumTargets, Self.libraryFeedback].map { $0.render(json) }.joined() + Self.histogram(json)
    }

    static func structure(_ json: JSON, middle: String = "", key name: (String) -> String) -> String {
        var output = ""
        if case let .object(contents) = json["contents"] {
            output += "\n📦 Contents structure:\n"
            for key in contents.keys.sorted() {
                let value = contents[key] ?? .null
                let shape = switch value {
                case let .object(object): "{\(object.keys.map(name).sorted().joined(separator: ", "))}"
                case let .array(array): "[\(array.count) items]"
                default: value.kind
                }
                output += "  • \(name(key)): \(shape)\n"
            }
        }
        output += middle
        if case let .object(header) = json["header"] {
            output += "\n🏷️ Header keys: \(header.keys.map(name).sorted().joined(separator: ", "))\n"
        }
        return output
    }

    private static func tabs(_ json: JSON, verbose: Bool) -> String {
        let tabs = json["contents", "singleColumnBrowseResultsRenderer", "tabs"].array
        guard !tabs.isEmpty else { return "" }
        var output = "\n📑 Found \(tabs.count) tab(s)\n"
        for (index, tab) in tabs.enumerated() {
            guard let title = tab["tabRenderer", "title"].string else { continue }
            output += "  Tab \(index): \"\(title)\"\n"
            let sections = tab["tabRenderer", "content", "sectionListRenderer", "contents"].array
            guard !sections.isEmpty else { continue }
            output += "    Sections: \(sections.count)\n"
            for (sectionIndex, section) in sections.prefix(10).enumerated() {
                let type = section.object.keys.min() ?? "unknown"
                output += "    [\(sectionIndex)] \(type)\n"
                let titles = verbose ? section[type, "header"].children.compactMap { $0.value["title", "runs"][0]["text"].string } : []
                output += titles.map { "        Title: \"\($0)\"\n" }.joined()
            }
            output += sections.count > 10 ? "    ... and \(sections.count - 10) more sections\n" : ""
        }
        return output
    }

    static func histogram(_ json: JSON) -> String {
        let counts = Section.byCount(Section.tally(json.objects.flatMap(\.keys).filter { $0.hasSuffix("Renderer") || $0.hasSuffix("ViewModel") }))
        return Section(title: "📊 Renderer histogram (top \(min(25, counts.count)) of \(counts.count))") { _ in
            counts.prefix(25).map { "  \(String(format: "%4d", $0.value))× \(Discovery.schemaKey($0.key))" }
        }.render(json)
    }

    static let chapters = Section(title: "🎬 Chapter markers") { json in
        let chapters = json.values("chapterRenderer").compactMap { renderer in
            renderer["title"].text.map {
                Chapter(videoID: nil, title: $0, start: renderer["timeRangeStartMillis"].int, end: nil, time: nil, thumbnail: renderer["thumbnail"].exists)
            }
        }
        let markers = json.values("macroMarkersListItemRenderer").compactMap { renderer -> Chapter? in
            guard let title = renderer["title"].text else { return nil }
            let repeatCommand = renderer["repeatButton"].first("repeatChapterCommand") ?? .null
            let watch = renderer["onTap", "watchEndpoint"]
            return Chapter(
                videoID: watch["videoId"].string, title: title,
                start: repeatCommand["startTimeMs"].int ?? watch["startTimeSeconds"].int.map { $0 * 1000 },
                end: repeatCommand["endTimeMs"].int, time: renderer["timeDescription"].text, thumbnail: renderer["thumbnail"].exists
            )
        }
        let (uniqueChapters, uniqueMarkers) = (Chapter.unique(chapters), Chapter.unique(markers))
        var lines: [String] = []
        if !uniqueChapters.isEmpty {
            let raw = chapters.count != uniqueChapters.count ? " (\(chapters.count) raw)" : ""
            lines += ["  • playerOverlays chapterRenderer: \(uniqueChapters.count) unique chapter(s)\(raw)",
                      "    Path: playerOverlays…multiMarkersPlayerBarRenderer.markersMap[].value.chapters[]"]
        }
        if !uniqueMarkers.isEmpty {
            let raw = markers.count != uniqueMarkers.count
                ? " (\(markers.count) raw; often duplicated in chapters panel + structured description/search preview)" : ""
            lines.append("  • macroMarkersListItemRenderer: \(uniqueMarkers.count) unique chapter(s)\(raw)")
        }
        let preferred = uniqueChapters.isEmpty ? uniqueMarkers : uniqueChapters
        let showVideoIDs = Set(preferred.compactMap(\.videoID)).count > 1
        lines += preferred.prefix(8).enumerated().map { "    \($0 + 1). \($1.line(showVideoID: showVideoIDs))" }
        lines += preferred.count > 8 ? ["    … and \(preferred.count - 8) more"] : []
        return lines
    }

    static let playlist = Section(title: "🎵 Playlist summary") { json in
        guard let shelf = json.first("musicPlaylistShelfRenderer") else { return [] }
        let rows = shelf["contents"].array
        let headers = [json.first("musicResponsiveHeaderRenderer"), json.first("musicDetailHeaderRenderer")].compactMap(\.self)
        let total = headers.lazy.compactMap { $0["secondSubtitle"].text.flatMap(Self.trackCount) }.first
        let author = json.first("musicResponsiveHeaderRenderer")?["facepile", "avatarStackViewModel", "text", "content"].nonEmptyString
        let continues = !shelf["continuations"].array.isEmpty || rows.last?["continuationItemRenderer"].exists == true
        return [
            headers.lazy.compactMap { $0["title"].text }.first.map { "  • Title: \($0)" },
            author.map { "  • Author: \($0)" },
            total.map { "  • Reported total tracks: \($0.formatted())" },
            "  • Initial track rows: \(rows.count { $0["musicResponsiveListItemRenderer"].exists })",
            "  • Has continuation: \(continues ? "yes" : "no")",
        ].compactMap(\.self)
    }

    static let occurrenceSources = Section(title: "🧩 Playlist occurrence ID sources") { json in
        let itemData = json.values("playlistItemData").count { $0["playlistSetVideoId"].nonEmptyString != nil }
        let removals = json.values("playlistEditEndpoint").flatMap { $0["actions"].array }.count {
            $0["action"].string == "ACTION_REMOVE_VIDEO" && $0["setVideoId"].nonEmptyString != nil
        }
        guard itemData + removals > 0 else { return [] }
        return [
            "  • playlistItemData.playlistSetVideoId: \(itemData)",
            "  • playlistEditEndpoint ACTION_REMOVE_VIDEO setVideoId: \(removals)",
        ]
    }

    static let albumTargets = Section(title: "💾 Album library target") { json in
        let targets = Set(json.values("playlistId").compactMap(\.string).filter { $0.hasPrefix("OLAK") })
        return targets.isEmpty ? [] : ["  • Found \(targets.count) unique OLAK playlist target(s) for album mutations"]
    }

    static let libraryFeedback = Section(title: "📚 Library feedback actions (token values redacted)") { json in
        func token(_ endpoint: JSON) -> String? {
            endpoint.values("feedbackToken").lazy.compactMap(\.nonEmptyString).first
        }
        func presence(_ value: String?) -> String {
            value == nil ? "missing" : "present"
        }
        let singles = json.values("menuServiceItemRenderer").compactMap { renderer -> String? in
            guard token(renderer["serviceEndpoint"]) != nil, let icon = Self.libraryIcon(renderer["icon", "iconType"].string) else { return nil }
            return "single icon=\(icon) token=present"
        }
        let toggles = json.values("toggleMenuServiceItemRenderer").compactMap { renderer -> String? in
            let primary = token(renderer["defaultServiceEndpoint"])
            let toggled = token(renderer["toggledServiceEndpoint"])
            guard primary != nil || toggled != nil, let icon = Self.libraryIcon(renderer["defaultIcon", "iconType"].string) else { return nil }
            let distinct = primary.flatMap { lhs in toggled.map { lhs != $0 ? "yes" : "no" } } ?? "unknown"
            return "toggle defaultIcon=\(icon) defaultToken=\(presence(primary)) toggledToken=\(presence(toggled)) distinct=\(distinct)"
        }
        return Section.tally(singles + toggles).sorted { $0.key < $1.key }.map { "  • \($0.key) count=\($0.value)" }
    }

    static let byline = Section(title: "🎤 Playlist-panel byline runs") { json in
        guard let renderer = json.first("playlistPanelVideoRenderer") else { return [] }
        return ["shortBylineText", "longBylineText"].flatMap { field in
            let runs = renderer[field, "runs"].array
            return ["  \(field): \(runs.count) run(s)"] + runs.enumerated().map { index, run in
                let browseID = run["navigationEndpoint", "browseEndpoint", "browseId"].string
                let kind = browseID.map { id in ["MPLAUC", "UC", "MPRE"].first(where: id.hasPrefix).map { $0 + "…" } ?? "other" } ?? "none"
                return "    [\(index)] text=\(String(reflecting: run["text"].string ?? "")) browse=\(kind)"
            }
        }
    }

    static let navigation = Section(title: "📂 Playlist browse targets") { json in
        var seen = Set<String>()
        let renderers = json.objects.flatMap { object in
            ["musicCardShelfRenderer", "musicTwoRowItemRenderer", "musicResponsiveListItemRenderer"].compactMap { object[$0] }
        }
        return renderers.compactMap { renderer -> String? in
            let endpoint = [renderer["navigationEndpoint"], renderer["onTap"], renderer["title"]].first(where: \.exists)
            guard let id = endpoint?.first("browseEndpoint")?["browseId"].string,
                  ["VL", "RD", "PL"].contains(where: id.hasPrefix), seen.insert(id).inserted
            else { return nil }
            let title = renderer["title"].text ?? renderer["flexColumns"][0]["musicResponsiveListItemFlexColumnRenderer", "text"].text ?? "Untitled"
            return "  • \(terminalSafe(title)): \(terminalSafe(id))"
        }.prefix(12).map(\.self)
    }

    private struct Chapter: Hashable {
        let videoID: String?
        let title: String
        let start: Int?
        let end: Int?
        let time: String?
        let thumbnail: Bool

        static func unique(_ items: [Chapter]) -> [Chapter] {
            var seen = Set<String>()
            return items.filter { seen.insert("\($0.videoID ?? "")|\($0.start ?? -1)|\($0.title)").inserted }
                .sorted { ($0.start ?? .max, $0.title) < ($1.start ?? .max, $1.title) }
        }

        func line(showVideoID: Bool) -> String {
            let end = self.end.map { "–" + Self.clock($0) } ?? ""
            let video = showVideoID ? " · videoId \(self.videoID ?? "unknown")" : ""
            return "\(self.time ?? Self.clock(self.start))\(end) — \(self.title)\(self.thumbnail ? " · thumbnail" : "")\(video)"
        }

        private static func clock(_ millis: Int?) -> String {
            guard let millis else { return "?:??" }
            let seconds = max(0, millis / 1000)
            let (hours, minutes) = (seconds / 3600, seconds % 3600 / 60)
            return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60) : String(format: "%d:%02d", minutes, seconds % 60)
        }
    }

    private static func trackCount(_ text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"([\d,]+)\s+(?:songs?|tracks?)"#, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        return Int(text[range].replacingOccurrences(of: ",", with: ""))
    }

    private static func libraryIcon(_ icon: String?) -> String? {
        let icon = icon ?? ""
        if ["LIBRARY_ADD", "LIBRARY_SAVED", "LIBRARY_REMOVE", "BOOKMARK_BORDER", "BOOKMARK"].contains(icon) {
            return icon
        }
        return icon.contains("LIBRARY") ? "LIBRARY_OTHER" : (icon.contains("BOOKMARK") ? "BOOKMARK_OTHER" : nil)
    }
}
