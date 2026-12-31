import Foundation

enum FrontendAudit {
    private static let capabilities: [(label: String, needles: [String])] = ["get_answer", "get_panel", "streaming_panel", "get_watch"]
        .map { ("/youtubei/v1/" + $0, ["/youtubei/v1/" + $0, "\"\($0)\""]) }
        + ["PAyouchat", "engagement-panel-youchat", "PAai_companion", "inputComposerFormData", "sendUserQueryCommand",
           "CONTINUATION_REQUEST_TYPE_GET_PANEL", "youchatPendingResponseEntity"].map { ($0, [$0]) }

    private static let flowMarkers = [
        "chipData", "lastMessageIdEntityKey", "sendUserQueryCommand", "inputComposerFormData",
        "pendingSuggestedQueryIdentifier", "clientMessageId", "userInputText",
    ]

    private static let preservedIdentifiers: Set = [
        "CONTINUATION_REQUEST_TYPE_GET_PANEL", "clientMessageId", "chipData", "clickTrackingParams", "content", "continuation",
        "continuationCommand", "conversationId", "currentUtcTimeMillis", "formData", "formDataDecoratorCommand", "get_panel", "id",
        "innertubeCommand", "inputComposerFormData", "lastMessageIdEntityKey", "listMutationCommand", "onClick", "pageContext",
        "pendingStateEntityKey", "pendingSuggestedQueryIdentifier", "playerOffsetMs", "previousClientMessageId", "request",
        "sendUserQueryCommand", "streaming_panel", "text", "token", "transparentWhenLoading", "userInputText",
    ]

    static func capabilitySummary(html: String, mainJavaScript: String?) -> String {
        var lines = [
            "YouTube AI frontend capability audit", "  HTML characters scanned: \(html.count)",
            "  Main JavaScript: \(mainJavaScript == nil ? "not provided" : "provided")",
        ]
        var detected = 0
        for capability in Self.capabilities {
            let inHTML = capability.needles.reduce(0) { $0 + html.components(separatedBy: $1).count - 1 }
            let inScript = mainJavaScript.map { script in capability.needles.reduce(0) { $0 + script.components(separatedBy: $1).count - 1 } }
            detected += inHTML > 0 || (inScript ?? 0) > 0 ? 1 : 0
            let status = { (count: Int) in count > 0 ? "present (\(count))" : "absent" }
            lines.append("  - \(capability.label): HTML=\(status(inHTML)), mainJS=\(inScript.map(status) ?? "not scanned")")
        }
        return (lines + ["  Detected capabilities: \(detected)/\(Self.capabilities.count)", "  Source contents: not displayed"])
            .joined(separator: "\n")
    }

    static func flowSummary(mainJavaScript source: String) -> String {
        var lines = ["YouTube AI frontend flow contexts", "  Source is normalized; non-schema identifiers and string values are removed"]
        for marker in Self.flowMarkers {
            var contexts: [String] = []
            var start = source.startIndex
            while contexts.count < 4, let range = source.range(of: marker, range: start ..< source.endIndex) {
                let lower = source.index(range.lowerBound, offsetBy: -520, limitedBy: source.startIndex) ?? source.startIndex
                let upper = source.index(range.upperBound, offsetBy: 760, limitedBy: source.endIndex) ?? source.endIndex
                let context = Self.normalize(source[lower ..< upper])
                contexts += contexts.contains(context) ? [] : [context]
                start = range.upperBound
            }
            lines += ["  - \(marker): \(contexts.count) normalized context(s)"] + contexts.map { "    " + $0 }
        }
        return lines.joined(separator: "\n")
    }

    static func normalize(_ source: Substring) -> String {
        var scalars = source.unicodeScalars[...]
        var output = ""
        let identifierStart = CharacterSet.letters.union(CharacterSet(charactersIn: "$_"))
        let identifier = identifierStart.union(.decimalDigits)
        while let scalar = scalars.first {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                output += output.hasSuffix(" ") ? "" : " "
                scalars = scalars.drop(while: CharacterSet.whitespacesAndNewlines.contains)
            } else if scalar == "\"" || scalar == "'" {
                let value = Self.quoted(&scalars)
                output += Self.preservedIdentifiers.contains(value) ? "\"\(value)\"" : "\"<s>\""
            } else if identifierStart.contains(scalar) {
                let name = String(String.UnicodeScalarView(scalars.prefix(while: identifier.contains)))
                scalars = scalars.drop(while: identifier.contains)
                output += Self.preservedIdentifiers.contains(name) ? name : "v"
            } else if CharacterSet.decimalDigits.contains(scalar) {
                scalars = scalars.drop(while: CharacterSet.decimalDigits.contains)
                output += "n"
            } else {
                output.unicodeScalars.append(scalar)
                scalars = scalars.dropFirst()
            }
        }
        return output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func quoted(_ scalars: inout Substring.UnicodeScalarView.SubSequence) -> String {
        let quote = scalars.removeFirst()
        var value = String.UnicodeScalarView()
        var escaped = false
        while let current = scalars.popFirst() {
            if escaped {
                escaped = false
            } else if current == "\\" {
                escaped = true
            } else if current == quote {
                break
            } else {
                value.append(current)
            }
        }
        return String(value)
    }

    static func mainScriptURL(in html: String, base: URL) -> URL? {
        guard let host = base.host?.lowercased(), host == "youtube.com" || host.hasSuffix(".youtube.com"),
              let tags = try? NSRegularExpression(pattern: #"<script\b[^>]*>"#, options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return nil }
        let candidates = tags.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match -> (URL, Int)? in
            guard let range = Range(match.range, in: html) else { return nil }
            let tag = String(html[range])
            let attributes = Self.attributes(tag)
            guard let source = attributes["src"], let url = Self.scriptURL(source, base: base) else { return nil }
            let score = Self.score(tag: tag.lowercased(), source: source.lowercased(), attributes: attributes)
            return score > 0 ? (url, score) : nil
        }
        return candidates.reduce(nil as (URL, Int)?) { best, candidate in (best?.1 ?? 0) >= candidate.1 ? best : candidate }?.0
    }

    private static func score(tag: String, source: String, attributes: [String: String]) -> Int {
        let identifiers = ["id", "name", "data-id", "data-name"].compactMap { attributes[$0]?.lowercased() }
        if tag.contains("ytmainappweb") {
            return 100
        }
        if identifiers.contains("base-js"), source.contains("/s/desktop/"), source.contains("/jsbin/") {
            return 90
        }
        return ["/jsbin/ytmainappweb", "/jsbin/www-main-app", "/jsbin/desktop_polymer"].contains(where: source.contains) ? 80 : 0
    }

    private static func attributes(_ tag: String) -> [String: String] {
        let pattern = #"([A-Za-z_:][A-Za-z0-9_.:-]*)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [:] }
        var result: [String: String] = [:]
        for match in expression.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
            guard let name = Range(match.range(at: 1), in: tag),
                  let value = (2 ... 4).lazy.compactMap({ Range(match.range(at: $0), in: tag) }).first
            else { continue }
            result[tag[name].lowercased()] = Self.decodeEntities(String(tag[value]))
        }
        return result
    }

    private static func scriptURL(_ source: String, base: URL) -> URL? {
        let decoded = Self.decodeEntities(source).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: decoded, relativeTo: base)?.absoluteURL, HTTP.sameOrigin(url, base),
              url.user == nil, url.password == nil
        else { return nil }
        return url
    }

    private static func decodeEntities(_ value: String) -> String {
        [("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'")].reduce(value) {
            $0.replacingOccurrences(of: $1.0, with: $1.1, options: .caseInsensitive)
        }
    }
}
