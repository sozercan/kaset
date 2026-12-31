import Foundation

enum Queue {
    private static let diagnosticKeys: Set = [
        "autoplay", "browseId", "compactVideoRenderer", "content", "contents", "continuation", "continuations", "item",
        "longBylineText", "musicQueueRenderer", "nextRadioContinuationData", "playerOverlayAutoplayRenderer", "playerOverlayRenderer",
        "playerOverlays", "playlistId", "playlistPanelRenderer", "playlistPanelVideoRenderer", "playlistPanelVideoWrapperRenderer",
        "primaryRenderer", "responseContext", "runs", "simpleText", "singleColumnMusicWatchNextResultsRenderer", "tabRenderer",
        "tabbedRenderer", "tabs", "text", "title", "videoId", "watchNextTabbedResultsRenderer",
    ]

    static func probe(videoID: String, playlistID: String?, settings: Settings) async -> Bool {
        let body: [String: JSON] = [
            "videoId": .string(videoID), "playlistId": .string(playlistID ?? "RDAMVM" + videoID), "enablePersistentPlaylistPanel": true,
            "isAudioOnly": true, "tunerSettingValue": "AUTOMIX_SETTING_NORMAL",
        ]
        let credentials = settings.credentials
        print("🎧 Probing queue (identifiers and text stay hidden)\n   playlist: \(playlistID == nil ? "derived from seed" : "supplied")")
        print("   endpoint: next\n   auth: \(credentials == nil ? "guest/no cookies" : "cookies available")\n")
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials?.cookies ?? [])
            let (json, status) = try await api.json("next", body, auth: credentials)
            print("\(HTTP.icon(status)) HTTP \(status)")
            guard ![401, 403].contains(status) else {
                print("❌ Authentication required")
                return false
            }
            print(Self.summary(json, seed: videoID))
            let sanitized = try settings.verbose || settings.output != nil ? Self.sanitized(json).data(pretty: true) : Data()
            if settings.verbose {
                print("\n📄 Sanitized response (scalar values and unknown keys redacted):\n" + String(decoding: sanitized, as: UTF8.self))
            }
            if let output = settings.output {
                try PrivateFile.write(sanitized, to: output)
                print("\n💾 Saved sanitized response to: \(output)")
            }
            return HTTP.isSuccess(status)
        } catch {
            print("❌ Queue probe failed (error code: \((error as NSError).code))")
            return false
        }
    }

    static func summary(_ json: JSON, seed: String) -> String {
        let panel = json["contents", "singleColumnMusicWatchNextResultsRenderer", "tabbedRenderer", "watchNextTabbedResultsRenderer", "tabs"][0][
            "tabRenderer", "content", "musicQueueRenderer", "content", "playlistPanelRenderer"
        ]
        let ids = panel["contents"].array.compactMap { item in
            (item["playlistPanelVideoRenderer"].exists ? item["playlistPanelVideoRenderer"] : item["playlistPanelVideoWrapperRenderer", "primaryRenderer", "playlistPanelVideoRenderer"])["videoId"].string
        }
        let seeds = ids.indices.filter { ids[$0] == seed }.map(String.init)
        let autoplay = json["playerOverlays", "playerOverlayRenderer", "autoplay", "playerOverlayAutoplayRenderer", "item", "compactVideoRenderer", "videoId"]
        let flag = { (present: Bool) in present ? "yes" : "no" }
        return """
        Queue summary:
          • Parsed songs: \(ids.count)
          • Seed positions: \(seeds.isEmpty ? "none" : seeds.joined(separator: ", "))
          • Has first parsed song: \(flag(!ids.isEmpty))
          • Has second parsed song: \(flag(ids.count > 1))
          • Has autoplay overlay: \(flag(autoplay.string != nil))
          • Has continuation: \(flag(panel["continuations"][0]["nextRadioContinuationData", "continuation"].string != nil))
        """
    }

    static func sanitized(_ value: JSON) -> JSON {
        switch value {
        case let .object(object):
            .object(Dictionary(uniqueKeysWithValues: object.keys.sorted().enumerated().map { index, key in
                (Self.diagnosticKeys.contains(key) ? key : "[REDACTED_KEY_\(index)]", Self.sanitized(object[key] ?? .null))
            }))
        case let .array(array): .array(array.map(Self.sanitized))
        case .null: .null
        default: "[REDACTED]"
        }
    }

    static func ratingAudit(_ data: Data) -> String {
        guard let json = try? JSON(data: data) else { return "\n👍 Queue rating audit (redacted): unavailable (non-JSON response)" }
        let rows = json.values("playlistPanelVideoRenderer").filter { $0.kind == "object" }
        let direct = rows.count { $0["menu", "menuRenderer", "topLevelButtons"].array.contains { $0["likeButtonRenderer"].exists } }
        let shapes = rows.flatMap { row in
            row["menu", "menuRenderer", "items"].array.compactMap { Self.toggleShape($0["toggleMenuServiceItemRenderer"], videoID: row["videoId"].string) }
        }
        let lines = ["Queue rows: \(rows.count)", "Rows with direct like status: \(direct)", "Rating toggles: \(shapes.count)"]
            + Section.tally(shapes).sorted { $0.key < $1.key }.map { "\($0.value)× \($0.key)" }
        return "\n👍 Queue rating audit (redacted):\n" + lines.map { "  • \($0)\n" }.joined()
    }

    private static func toggleShape(_ toggle: JSON, videoID: String?) -> String? {
        guard case .object = toggle else { return nil }
        let endpoints = ["defaultServiceEndpoint", "toggledServiceEndpoint"].map { Self.endpoint(toggle[$0], videoID: videoID) }
        guard endpoints.contains(where: { $0 != nil }) else { return nil }
        let state = switch toggle["isToggled"] {
        case let .bool(value): String(value)
        case .null: "absent"
        default: "invalid"
        }
        let targets = endpoints.compactMap { $0?.target }
        let target = targets.isEmpty ? "missing" : (targets.allSatisfy { $0 == "match" } ? "match" : (targets.contains("mismatch") ? "mismatch" : "invalid"))
        return "isToggled=\(state) default=\(endpoints[0]?.status ?? "none") toggled=\(endpoints[1]?.status ?? "none") targets=\(target)"
    }

    private static func endpoint(_ endpoint: JSON, videoID: String?) -> (status: String, target: String)? {
        let like = endpoint["likeEndpoint"]
        guard like.exists else { return nil }
        guard case .object = like else { return ("malformed", "invalid") }
        let status = like["status"].string.map { ["LIKE", "DISLIKE", "INDIFFERENT"].contains($0) ? $0 : "other" } ?? "missing"
        guard let videoID, let target = like["target", "videoId"].string else { return (status, "missing") }
        return (status, videoID == target ? "match" : "mismatch")
    }
}
