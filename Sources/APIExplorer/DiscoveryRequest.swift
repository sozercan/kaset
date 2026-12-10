import Foundation

enum DiscoveryError: Error, Equatable {
    case unsupportedRequest
    case invalidMobileToken
}

struct DiscoveryRequest: Sendable {
    static let allowedFields: [String: Set<String>] = [
        "browse": ["browseId", "params", "continuation"],
        "search": ["query", "params", "continuation"],
        "next": [
            "videoId", "playlistId", "params", "continuation", "index", "playlistSetVideoId",
            "isAudioOnly", "enablePersistentPlaylistPanel", "tunerSettingValue",
        ],
        "player": ["videoId"],
        "music/get_queue": ["videoIds", "playlistId"],
        "music/get_search_suggestions": ["input"],
        "get_transcript": ["params"],
    ]

    static let requiredFields: [String: Set<String>] = [
        "browse": ["browseId", "continuation"],
        "search": ["query", "continuation"],
        "next": ["videoId", "playlistId", "continuation"],
        "player": ["videoId"],
        "music/get_queue": ["videoIds", "playlistId"],
        "music/get_search_suggestions": ["input"],
        "get_transcript": ["params"],
    ]

    let endpoint: String
    let body: [String: JSON]

    init(endpoint: String, body: [String: JSON]) throws {
        guard var allowed = Self.allowedFields[endpoint], let required = Self.requiredFields[endpoint] else {
            throw DiscoveryError.unsupportedRequest
        }
        if endpoint == "browse", body["browseId"]?.string == "FEmusic_charts" {
            allowed.insert("formData")
        }
        guard !body.isEmpty, Set(body.keys).isSubset(of: allowed), !required.isDisjoint(with: body.keys),
              body.allSatisfy(Self.isValid)
        else { throw DiscoveryError.unsupportedRequest }
        self.endpoint = endpoint
        self.body = body
    }

    static func isCountryCode(_ value: String) -> Bool {
        value.utf8.count == 2 && value.unicodeScalars.allSatisfy { (65 ... 90).contains($0.value) }
    }

    private static func isValid(_ key: String, _ value: JSON) -> Bool {
        switch (key, value) {
        case let ("formData", .object(form)):
            let countries = form["selectedValues"]?.array ?? []
            return form.count == 1 && countries.count == 1 && countries.allSatisfy { $0.string.map(Self.isCountryCode) == true }
        case let ("videoIds", .array(ids)):
            return (1 ... 50).contains(ids.count) && ids.allSatisfy { ($0.string?.count ?? 0) > 0 && ($0.string?.count ?? 0) <= 128 }
        case let ("index", .number(number)):
            return Int(exactly: number).map { (0 ... 100_000).contains($0) } == true
        case ("isAudioOnly", .bool), ("enablePersistentPlaylistPanel", .bool):
            return true
        case ("formData", _), ("videoIds", _), ("index", _), ("isAudioOnly", _), ("enablePersistentPlaylistPanel", _):
            return false
        default:
            return value.nonEmptyString.map { $0.utf8.count <= 32768 } == true
        }
    }

    var identity: Data {
        (try? JSON.object(["endpoint": .string(self.endpoint), "body": .object(self.body)]).data()) ?? Data()
    }

    var summary: String {
        let body = JSON.object(self.body)
        let destination = body["browseId"].string.map { " " + Discovery.browseFamily($0) } ?? ""
        let country = body["formData", "selectedValues"][0].string.map { " country=" + $0 } ?? ""
        return self.endpoint + destination + country + " fields=[" + self.body.keys.sorted().joined(separator: ", ") + "]"
    }
}

struct DiscoveryNavigation: Sendable {
    let request: DiscoveryRequest
    let source: String
    let label: String?

    var summary: String {
        self.request.summary + " via " + self.source + (self.label.map { " label=" + $0 } ?? "")
    }

    var priority: Int {
        let browseID = self.request.body["browseId"]?.string ?? ""
        let source = self.source.lowercased()
        let rules: [(Bool, Int)] = [
            (self.request.endpoint == "get_transcript", 0),
            (self.request.body["formData"] != nil, 3),
            (browseID.hasPrefix("MPTC"), 0),
            (browseID.hasPrefix("MPTR"), 1),
            (browseID.hasPrefix("MPLY"), 2),
            (source.contains("chip"), 3),
            (self.source == "musicMultiSelectMenuItemRenderer" || source.contains("dropdown"), 4),
            (self.request.body["continuation"] != nil, 5),
            (self.request.endpoint == "browse", 6),
        ]
        return rules.first { $0.0 }?.1 ?? 7
    }
}
