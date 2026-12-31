import Foundation

struct AskResponseAudit {
    private struct Observation {
        var count = 0
        var samples: [String] = []
    }

    private static let fixedKeys: Set = [
        "apiUrl", "clickTrackingParams", "clientMessageId", "command", "commandMetadata", "content", "contents", "continuation",
        "conversationId", "currentVideoEndpoint", "engagementPanels", "formDataDecoratorCommand", "frameworkUpdates",
        "getAnswerCommand", "globalConfiguration", "header", "identifier", "inputComposerFormData", "label",
        "onResponseReceivedCommand", "onResponseReceivedCommands", "pageContext", "panelIdentifier", "params", "placeholder",
        "placeholderText", "playerOverlays", "playerResponse", "previousClientMessageId", "responseContext", "responseType",
        "runs", "sendUserQueryCommand", "simpleText", "subStreamResponseCompleted", "tag", "targetId", "text", "timedCommand",
        "title", "token", "topbar", "trackingParams", "updateConversationIdCommand", "videoSummaryContentViewModel",
        "videoSummaryParagraphViewModel", "watchNextResponse", "webCommandMetadata", "wireChunks", "youchatPendingResponseEntity",
    ]
    static let markers: Set = [
        "CONTINUATION_REQUEST_TYPE_GET_PANEL", "PAai_companion", "PAyouchat", "engagement-panel-youchat",
        "formDataDecoratorCommand", "getAnswerCommand", "inputComposerFormData", "sendUserQueryCommand",
        "updateConversationIdCommand", "videoSummaryContentViewModel", "videoSummaryParagraphViewModel", "youchatPendingResponseEntity",
    ]
    static let endpoints: Set = ["/youtubei/v1/get_answer", "/youtubei/v1/get_panel", "/youtubei/v1/get_watch", "/youtubei/v1/streaming_panel"]
    private static let opaqueFragments = ["token", "params", "tracking", "visitor", "datasync", "nonce", "serialized", "integrity", "authorization", "cookie"]
    private static let opaqueNames: Set = ["continuation", "clientmessageid", "previousclientmessageid", "pendingsuggestedqueryidentifier", "pagecontext"]
    private static let textFields: Set = [
        "accessibilitylabel", "content", "description", "header", "label", "message", "placeholder", "placeholdertext", "simpletext", "text", "title",
    ]

    private var markers: [String: Observation] = [:]
    private var endpoints: [String: Observation] = [:]
    private var opaqueFields: [String: Observation] = [:]
    private var visited = 0
    private var truncated = false

    init(_ root: JSON) {
        self.walk(root, path: "$", depth: 0, relevant: false)
    }

    var hasEvidence: Bool {
        self.truncated || !self.markers.isEmpty || !self.endpoints.isEmpty || !self.opaqueFields.isEmpty
    }

    var rendered: String {
        var lines = ["Ask Gemini / YouChat response audit", "  Traversed nodes: \(self.visited)\(self.truncated ? " (bounded; traversal truncated)" : "")"]
        let groups = [("AI identifiers and commands", self.markers), ("AI-related YouTube InnerTube apiUrl paths", self.endpoints),
                      ("Opaque AI request fields (values redacted)", self.opaqueFields)]
        for (title, observations) in groups {
            lines.append("  \(title):")
            lines += observations.isEmpty ? ["    - none detected"] : observations.keys.sorted().flatMap { name in
                let observation = observations[name] ?? Observation()
                let samples = observation.samples.isEmpty ? [] : ["      samples: " + observation.samples.joined(separator: ", ")]
                return ["    - \(name): \(observation.count) occurrence(s)"] + samples
            }
        }
        return lines.joined(separator: "\n")
    }

    static func safeKey(_ key: String) -> String? {
        if self.fixedKeys.contains(key) {
            return key
        }
        let families = [("Renderer", "renderer"), ("ViewModel", "view-model"), ("Command", "command"), ("Endpoint", "endpoint"), ("Entity", "entity")]
        return families.first { key.hasSuffix($0.0) }.map { "<\($0.1)-key>" }
    }

    static func canonical(_ value: String) -> String {
        String(value.lowercased().unicodeScalars.filter { (48 ... 57).contains($0.value) || (97 ... 122).contains($0.value) })
    }

    static func isConversationID(_ key: String) -> Bool {
        self.canonical(key).hasSuffix("conversationid")
    }

    static func isOpaque(_ key: String, _ value: JSON) -> Bool {
        let name = Self.canonical(key)
        return Self.opaqueNames.contains(name) || name.hasSuffix("conversationid") || name.hasSuffix("continuationtoken")
            || Self.opaqueFragments.contains { name.contains($0) } || (name.contains("continuation") && value.string != nil)
    }

    static func markerLabel(_ candidate: String) -> String? {
        if self.markers.contains(candidate) {
            return candidate
        }
        let schema = ["renderer", "viewmodel", "command", "endpoint", "entity"].contains { Self.canonical(candidate).hasSuffix($0) }
        let simple = candidate.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "$-._").contains($0) || $0.isASCII && CharacterSet.alphanumerics.contains($0) }
        return schema && simple && candidate.count <= 128 && candidate.lowercased().contains("youchat") ? "otherYouChatSchemaMarker" : nil
    }

    static func innerTubePath(_ raw: String) -> String? {
        guard !raw.isEmpty, raw.count <= 2048, let components = URLComponents(string: raw) else { return nil }
        if components.scheme != nil || components.host != nil {
            guard components.scheme?.lowercased() == "https", let host = components.host?.lowercased(),
                  host == "youtube.com" || host.hasSuffix(".youtube.com")
            else { return nil }
        } else if !raw.hasPrefix("/") || raw.hasPrefix("//") {
            return nil
        }
        let path = components.percentEncodedPath
        let segments = path.split(separator: "/")
        let allowed = CharacterSet(charactersIn: "-_abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        guard !path.contains("%"), path.hasPrefix("/youtubei/v1/"), path.count <= 256, (3 ... 6).contains(segments.count),
              segments.allSatisfy({ $0.count <= 64 && $0.unicodeScalars.allSatisfy(allowed.contains) })
        else { return nil }
        return path
    }

    private static func isAIEndpoint(_ key: String, _ value: JSON) -> String? {
        guard key == "apiUrl", let path = value.string.flatMap(innerTubePath), endpoints.contains(path) else { return nil }
        return path
    }

    private static func appending(_ key: String, to path: String) -> String {
        let safe = Self.safeKey(key) ?? "<redacted-key>"
        return safe.hasPrefix("<") ? "\(path)[\"\(safe)\"]" : "\(path).\(safe)"
    }

    private static func hasSignal(_ object: [String: JSON]) -> Bool {
        object.contains { key, value in
            Self.markerLabel(key) != nil || Self.isConversationID(key) || value.string.flatMap(Self.markerLabel) != nil
                || Self.isAIEndpoint(key, value) != nil
        }
    }

    private static func record(_ name: String, _ sample: String, in observations: inout [String: Observation]) {
        observations[name, default: Observation()].count += 1
        if observations[name]?.samples.count ?? 0 < 5, observations[name]?.samples.contains(sample) == false {
            observations[name]?.samples.append(sample)
        }
    }

    private mutating func walk(_ value: JSON, path: String, depth: Int, relevant: Bool) {
        guard depth <= 80, self.visited < 100_000 else {
            self.truncated = true
            return
        }
        self.visited += 1
        let children = value.children
        self.truncated = self.truncated || children.count > 2048
        let relevant = relevant || Self.hasSignal(value.object)
        for (index, (key, nested)) in children.prefix(2048).enumerated() {
            guard self.visited < 100_000 else {
                self.truncated = true
                return
            }
            guard let key else {
                self.walk(nested, path: "\(path)[\(index)]", depth: depth + 1, relevant: relevant)
                continue
            }
            let nestedPath = Self.appending(key, to: path)
            let nestedRelevant = self.observe(key, nested, path: nestedPath, relevant: relevant)
            self.walk(nested, path: nestedPath, depth: depth + 1, relevant: nestedRelevant)
        }
    }

    private mutating func observe(_ key: String, _ value: JSON, path: String, relevant: Bool) -> Bool {
        let keyMarker = Self.markerLabel(key)
        let valueMarker = value.string.flatMap { Self.markers.contains($0) ? $0 : nil }
        let relevant = relevant || keyMarker != nil || valueMarker != nil
        keyMarker.map { Self.record($0, path + " [key]", in: &self.markers) }
        valueMarker.map { Self.record($0, path + " [value]", in: &self.markers) }
        Self.isAIEndpoint(key, value).map { Self.record($0, path, in: &self.endpoints) }
        let opaque = Self.isOpaque(key, value)
        if opaque, relevant || Self.isConversationID(key) {
            let length = value.string.map { "characters=\($0.count)" } ?? "present"
            Self.record(Self.safeKey(key) ?? "<opaque-field>", "\(path) (\(length))", in: &self.opaqueFields)
        } else if !opaque, relevant, Self.textFields.contains(Self.canonical(key)), let text = value.string {
            Self.record((Self.safeKey(key) ?? "<ai-text>") + " text", "\(path) (characters=\(text.count), value hidden)", in: &self.opaqueFields)
        }
        return relevant
    }
}
