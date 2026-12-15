import Foundation

struct DiscoveryAudit {
    private enum Mode {
        case navigable(source: String, label: String?)
        case schemaOnly
    }

    private static let sideEffectKeys: Set = [
        "serviceEndpoint", "defaultServiceEndpoint", "toggledServiceEndpoint", "commandExecutorCommand",
        "formData", "submitEndpoint", "acceptButton", "onDeselectedCommand",
    ]

    private static let labelRenderers: Set = [
        "chipCloudChipRenderer", "tabRenderer", "menuNavigationItemRenderer", "menuServiceItemRenderer",
        "toggleMenuServiceItemRenderer", "musicMultiSelectMenuItemRenderer", "musicSortFilterButtonRenderer",
        "musicCarouselShelfBasicHeaderRenderer", "musicCardShelfHeaderBasicRenderer", "dismissableDialogContentSectionRenderer",
    ]

    private static let observers: [String: @Sendable (inout DiscoveryAudit, JSON) -> Void] = [
        "counterpart": { audit, _ in audit.counterpartCount += 1 },
        "counterpartRenderer": { audit, _ in audit.counterpartCount += 1 },
        "musicSpeedDialShelfModel": { audit, model in
            let items = model["data", "items"].array
            audit.speedDialItemCount += items.count
            audit.speedDialShortcutCount += items.count { $0["isShortcut"].bool == true }
        },
        "musicCarouselShelfRenderer": { audit, shelf in
            guard case .object = shelf else { return }
            let title = Self.knownLabel(shelf["header", "musicCarouselShelfBasicHeaderRenderer"]) ?? "<label>"
            audit.homeShelves.append("label=\(title); items=\(shelf["contents"].array.count)")
        },
        "dismissableDialogContentSectionRenderer": { audit, section in
            audit.creditSectionCount += 1
            let populated = section["subtitle", "runs"].array.contains { $0["text"].string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }
            audit.populatedCreditSectionCount += populated ? 1 : 0
        },
        "chipCloudChipRenderer": { audit, chip in
            if chip["isSelected"].bool == true {
                audit.selectedChips.insert(Self.knownLabel(chip) ?? "<label>")
            }
        },
        "musicSortFilterButtonRenderer": { audit, button in
            if case .object = button {
                audit.sortMenuTitles.insert(Self.knownLabel(button) ?? "<label>")
            }
        },
        "pageType": { audit, type in audit.recordPageType(type) },
        "musicVideoType": { audit, type in audit.recordPageType(type) },
    ]

    private(set) var navigation: [DiscoveryNavigation] = []
    private(set) var renderers: [String: Int] = [:]
    private(set) var rendererFields: [String: Set<String>] = [:]
    private(set) var schema: Set<String> = []
    private(set) var labels: [String: Int] = [:]
    private(set) var pageTypes: [String: Int] = [:]
    private(set) var observedCommands: [String: Int] = [:]
    private(set) var counterpartCount = 0
    private(set) var creditSectionCount = 0
    private(set) var populatedCreditSectionCount = 0
    private(set) var chartCountryCount = 0
    private(set) var selectedChartCountries: [String] = []
    private(set) var selectedChips: Set<String> = []
    private(set) var sortMenuTitles: Set<String> = []
    private(set) var speedDialItemCount = 0
    private(set) var speedDialShortcutCount = 0
    private(set) var homeShelves: [String] = []
    private(set) var truncated = false
    private(set) var schemaTruncated = false
    let session: Session
    let apiErrorSummary: String?
    let hasContent: Bool
    private var identities: Set<Data> = []
    private var visitedNodes = 0

    var hasAPIError: Bool {
        self.apiErrorSummary != nil
    }

    init(response: JSON, request: DiscoveryRequest) {
        let flags = Set(response["responseContext", "serviceTrackingParams"].array.flatMap { $0["params"].array }
            .filter { ["logged_in", "yt_li"].contains($0["key"].string ?? "") }
            .map { $0["value"].string ?? "" })
        let loggedOut = response["responseContext", "mainAppWebResponseContext", "loggedOut"].bool
        self.session = Session(loggedOut: loggedOut.map { [$0] } ?? (flags == ["0"] ? [true] : (flags == ["1"] ? [false] : [])))
        self.apiErrorSummary = response["error"].exists ? Self.describe(error: response["error"]) : nil
        self.hasContent = [
            "contents", "continuationContents", "onResponseReceivedActions", "onResponseReceivedEndpoints",
            "onResponseReceivedCommands", "actions", "videoDetails", "queueDatas",
        ].contains { !response[$0].object.isEmpty || !response[$0].array.isEmpty }
        self.collectChartCountries(response, request: request)
        self.walk(response, path: "$", mode: .navigable(source: "root", label: nil), request: request, depth: 0)
        self.navigation = self.navigation.enumerated()
            .sorted { ($0.element.priority, $0.offset) < ($1.element.priority, $1.offset) }
            .map(\.element)
    }

    private static func describe(error: JSON) -> String {
        let statuses: Set = [
            "INVALID_ARGUMENT", "UNAUTHENTICATED", "PERMISSION_DENIED", "NOT_FOUND",
            "FAILED_PRECONDITION", "RESOURCE_EXHAUSTED", "INTERNAL", "UNAVAILABLE",
        ]
        let messages = [
            "Request contains an invalid argument.": "invalid argument",
            "API key not valid. Please pass a valid API key.": "invalid API key",
            "Request had invalid authentication credentials.": "invalid authentication",
            "Login Required": "login required",
        ]
        let status = error["status"].string.flatMap { statuses.contains($0) ? $0 : nil } ?? "unrecognized status"
        return status + "; " + (error["message"].string.flatMap { messages[$0] } ?? "message hidden")
    }

    private static func knownLabel(_ renderer: JSON) -> String? {
        ["title", "text", "label"].lazy.compactMap { renderer[$0].text }.first { Discovery.safeLabels.contains($0) }
    }

    private mutating func recordPageType(_ type: JSON) {
        if let type = type.string, Discovery.safePageTypes.contains(type) {
            self.pageTypes[type, default: 0] += 1
        }
    }

    private mutating func append(_ endpoint: String, _ body: [String: JSON], source: String, label: String?) {
        guard let request = try? DiscoveryRequest(endpoint: endpoint, body: body) else { return }
        guard self.navigation.count < 2000 else {
            self.truncated = true
            return
        }
        if self.identities.insert(request.identity).inserted {
            self.navigation.append(DiscoveryNavigation(request: request, source: source, label: label))
        }
    }

    private mutating func collectChartCountries(_ response: JSON, request: DiscoveryRequest) {
        guard request.endpoint == "browse", request.body["browseId"]?.string == "FEmusic_charts" else { return }
        var countries = Set<String>()
        for choice in response["frameworkUpdates", "entityBatchUpdate", "mutations"].array.map({ $0["payload", "musicFormBooleanChoice"] }) {
            guard let country = choice["opaqueToken"].string, DiscoveryRequest.isCountryCode(country) else { continue }
            if choice["selected"].bool == true, !self.selectedChartCountries.contains(country) {
                self.selectedChartCountries.append(country)
            }
            if countries.insert(country).inserted {
                let body: [String: JSON] = ["browseId": "FEmusic_charts", "formData": ["selectedValues": [.string(country)]]]
                self.append("browse", body, source: "musicFormBooleanChoice", label: "Charts country " + country)
            }
        }
        self.chartCountryCount = countries.count
    }

    private mutating func collectNavigation(_ object: [String: JSON], source: String, label: String?, request: DiscoveryRequest) {
        self.collectSelection(object, source: source, label: label, request: request)
        for key in ["browseEndpoint", "browseSectionListReloadEndpoint", "searchEndpoint", "watchEndpoint", "watchPlaylistEndpoint"] {
            guard case let .object(payload)? = object[key], payload["formData"] == nil else { continue }
            let endpoint = key == "searchEndpoint" ? "search" : (key.hasPrefix("watch") ? "next" : "browse")
            var body = payload.filter { DiscoveryRequest.allowedFields[endpoint]?.contains($0.key) == true }
            if endpoint == "next", request.endpoint == "next" {
                for contextKey in ["isAudioOnly", "enablePersistentPlaylistPanel", "tunerSettingValue"] where body[contextKey] == nil {
                    body[contextKey] = request.body[contextKey]
                }
            }
            self.append(endpoint, body, source: source, label: label)
        }
        for key in ["nextContinuationData", "nextRadioContinuationData", "reloadContinuationData", "continuationCommand"] {
            guard let payload = object[key], let continuation = payload["continuation"].string ?? payload["token"].string else { continue }
            self.append(request.endpoint, request.body.merging(["continuation": .string(continuation)]) { $1 }, source: key, label: label)
        }
    }

    private mutating func collectSelection(_ object: [String: JSON], source: String, label: String?, request: DiscoveryRequest) {
        let selectionKey = ["chipCloudChipRenderer": "navigationEndpoint", "musicMultiSelectMenuItemRenderer": "selectedCommand"][source]
        guard request.endpoint == "browse", let selectionKey else { return }
        let commands = (object[selectionKey] ?? .null)["commandExecutorCommand", "commands"].array
        self.truncated = self.truncated || commands.count > 2000
        for command in commands.prefix(2000) {
            if case let .object(browse) = command["browseEndpoint"], browse["formData"] == nil {
                self.append("browse", browse.filter { DiscoveryRequest.allowedFields["browse"]?.contains($0.key) == true }, source: source, label: label)
            }
            let reload = command["browseSectionListReloadEndpoint"]
            if !reload["formData"].exists, let continuation = reload["continuation", "reloadContinuationData", "continuation"].string {
                self.append("browse", request.body.merging(["continuation": .string(continuation)]) { $1 }, source: source, label: label)
            }
        }
    }

    private mutating func walk(_ value: JSON, path: String, mode: Mode, request: DiscoveryRequest, depth: Int) {
        guard depth <= 70, self.visitedNodes < 100_000 else {
            self.truncated = true
            return
        }
        self.visitedNodes += 1
        if case let .object(object) = value {
            if object["getTranscriptEndpoint", default: .null]["params"].string != nil {
                self.append("get_transcript", ["params": object["getTranscriptEndpoint", default: .null]["params"]], source: "getTranscriptEndpoint", label: nil)
            }
            if case let .navigable(source, label) = mode {
                self.collectNavigation(object, source: source, label: label, request: request)
            }
        }
        let limit = value.array.isEmpty ? Int.max : 2000
        self.truncated = self.truncated || value.array.count > limit
        for (key, nested) in value.children.prefix(limit) {
            guard let key else {
                self.walk(nested, path: path + "[]", mode: mode, request: request, depth: depth + 1)
                continue
            }
            let safeKey = Discovery.schemaKey(key)
            let nestedPath = path + "." + safeKey
            self.recordSchema(nestedPath + ": " + nested.kind)
            if key.hasSuffix("Endpoint") || key.hasSuffix("Command") {
                self.observedCommands[safeKey, default: 0] += 1
            }
            let nestedMode = self.observe(key, nested, mode: mode)
            self.walk(nested, path: nestedPath, mode: nestedMode, request: request, depth: depth + 1)
        }
    }

    private mutating func observe(_ key: String, _ nested: JSON, mode: Mode) -> Mode {
        guard case var .navigable(source, label) = mode else { return .schemaOnly }
        if key.hasSuffix("Renderer") || key.hasSuffix("ViewModel") || (key.hasPrefix("music") && key.hasSuffix("Model")) {
            let safeKey = Discovery.schemaKey(key)
            self.renderers[safeKey, default: 0] += 1
            label = nil
            if case let .object(renderer) = nested {
                self.rendererFields[safeKey, default: []].formUnion(renderer.keys.map(Discovery.schemaKey))
                if Self.labelRenderers.contains(key), let ownLabel = Self.knownLabel(nested) {
                    label = ownLabel
                    self.labels[ownLabel, default: 0] += 1
                }
            }
            source = safeKey
        }
        Self.observers[key]?(&self, nested)
        return Self.sideEffectKeys.contains(key) ? .schemaOnly : .navigable(source: source, label: label)
    }

    private mutating func recordSchema(_ entry: String) {
        if self.schema.count < 1500 {
            self.schema.insert(entry)
        } else {
            self.schemaTruncated = true
        }
    }

    func rendered(limit: Int = 40, verbose: Bool = false) -> String {
        var lines = [
            "Server session: " + (self.session == .guest ? "guest" : (self.session == .signedIn ? "signed-in" : "unconfirmed")),
            "Response: " + (self.hasAPIError ? "API error" : (self.hasContent ? "content envelope present, inspect counts below" : "no content envelope")),
        ]
        lines += self.apiErrorSummary.map { ["API error category: " + $0] } ?? []
        lines.append("Renderers and models:")
        lines += self.renderers.keys.sorted().map { key in
            let fields = verbose ? " fields=[" + (self.rendererFields[key] ?? []).sorted().joined(separator: ", ") + "]" : ""
            return "  \(key): \(self.renderers[key, default: 0])\(fields)"
        }
        for (title, values) in [("Recognized UI labels", self.labels), ("Content types", self.pageTypes), ("Observed command kinds", self.observedCommands)]
            where !values.isEmpty
        {
            lines += [title + ":"] + values.keys.sorted().map { "  \($0): \(values[$0, default: 0])" }
        }
        lines.append("Counterpart fields: \(self.counterpartCount); credit sections: \(self.creditSectionCount)")
        lines.append("Speed dial models: \(self.renderers["musicSpeedDialShelfModel", default: 0]); items: \(self.speedDialItemCount); shortcuts: \(self.speedDialShortcutCount)")
        let optional: [(Bool, String)] = [
            (!self.homeShelves.isEmpty, (["Web carousel shelves:"] + self.homeShelves.map { "  " + $0 }).joined(separator: "\n")),
            (self.creditSectionCount > 0, "Credit sections containing text: \(self.populatedCreditSectionCount)"),
            (self.chartCountryCount > 0, "Chart country choices: \(self.chartCountryCount)"),
            (!self.selectedChartCountries.isEmpty, "Selected chart countries: " + self.selectedChartCountries.joined(separator: ", ")),
            (!self.selectedChips.isEmpty, "Selected chips: " + self.selectedChips.sorted().joined(separator: ", ")),
            (!self.sortMenuTitles.isEmpty, "Sort menu titles: " + self.sortMenuTitles.sorted().joined(separator: ", ")),
        ]
        lines += optional.filter(\.0).map(\.1)
        lines.append("Read-only navigation (\(self.navigation.count)):")
        lines += self.navigation.prefix(limit).enumerated().map { "  [\($0)] \($1.summary)" }
        lines += self.navigation.count > limit ? ["  Use --limit \(min(self.navigation.count, 500)) to show more entries."] : []
        lines += self.truncated ? ["Audit limits reached; counts and navigation may be incomplete."] : []
        if verbose {
            lines += ["Schema (all scalar values hidden):"] + self.schema.sorted().map { "  " + $0 }
            lines += self.schemaTruncated ? ["Schema output capped at 1500 paths; navigation traversal continues independently."] : []
        }
        return lines.joined(separator: "\n")
    }
}
