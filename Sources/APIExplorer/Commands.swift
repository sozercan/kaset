import Foundation

struct Probe {
    var endpoint: String
    var body: [String: JSON]
    var authenticated: Bool
    var search = SearchAudit.Context.automatic
    var signInHint = true
    var analysis: ((JSON) -> String)?
}

enum Commands {
    static let musicAuthBrowseIDs: Set = [
        "FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_liked_videos", "FEmusic_history", "FEmusic_library_landing",
        "FEmusic_library_artists", "FEmusic_library_corpus_artists", "FEmusic_library_corpus_track_artists", "FEmusic_library_songs",
        "FEmusic_library_non_music_audio_list", "FEmusic_library_non_music_audio_channels_list", "FEmusic_library_user_profile_channels_list",
        "FEmusic_tastebuilder", "FEmusic_listening_review", "FEmusic_recently_played", "FEmusic_offline",
        "FEmusic_library_privately_owned_landing", "FEmusic_library_privately_owned_tracks", "FEmusic_library_privately_owned_albums",
        "FEmusic_library_privately_owned_releases", "FEmusic_library_privately_owned_artists",
    ]
    static let youtubeAuthBrowseIDs: Set = ["FEsubscriptions", "FElibrary", "FEhistory", "FEplaylist_aggregation", "VLWL", "VLLL"]
    static let authActions: Set = [
        "like/like", "like/dislike", "like/removelike", "feedback", "subscription/subscribe", "subscription/unsubscribe",
        "playlist/get_add_to_playlist", "browse/edit_playlist", "playlist/create", "playlist/delete", "account/account_menu",
        "account/accounts_list", "notification/get_notification_menu", "stats/watchtime", "next",
    ]
    static let privateBodyEndpoints: Set = ["get_answer", "get_panel", "streaming_panel"]

    static func browseNeedsAuth(_ browseID: String, settings: Settings) -> Bool {
        let hasCookies = settings.credentials != nil
        guard settings.target == .music else { return Self.youtubeAuthBrowseIDs.contains(browseID) || hasCookies }
        let cookiePrefixes = ["VL", "PL", "MPRE", "OLAK"]
        return Self.musicAuthBrowseIDs.contains(browseID) || ["MPLAUC", "MPSPP"].contains(where: browseID.hasPrefix)
            || (hasCookies && cookiePrefixes.contains(where: browseID.hasPrefix))
    }

    static func actionNeedsAuth(_ endpoint: String, settings: Settings) -> Bool {
        !settings.guest && (self.authActions.contains(endpoint) || (settings.target == .youtube && settings.usableCredentials != nil))
    }

    static func browse(_ browseID: String, params: String?, settings: Settings) async -> Bool {
        let auth = Self.browseNeedsAuth(browseID, settings: settings)
        print("\(auth ? "🔐" : "🌐") Exploring browse endpoint: \(browseID)")
        params.map { print("   Params: \($0)") }
        Self.authLine(auth, settings: settings)
        var body: [String: JSON] = ["browseId": .string(browseID)]
        body["params"] = params.map(JSON.string)
        return await Self.run(Probe(endpoint: "browse", body: body, authenticated: auth), settings: settings)
    }

    static func action(_ endpoint: String, body: [String: JSON], settings: Settings) async -> Bool {
        let auth = Self.actionNeedsAuth(endpoint, settings: settings)
        print("\(auth ? "🔐" : "🌐") Exploring action endpoint: \(endpoint)")
        Self.authLine(auth, settings: settings)
        let search: SearchAudit.Context = endpoint == "search" && settings.target == .music ? .firstPage : .automatic
        return await Self.run(Probe(endpoint: endpoint, body: body, authenticated: auth, search: search), settings: settings)
    }

    static func continuation(_ token: String, endpoint: String, settings: Settings) async -> Bool {
        print("🔄 Exploring continuation request\n   Token: present (value hidden)\n   Endpoint: \(endpoint)\n")
        var body: [String: JSON] = ["continuation": .string(token)]
        if endpoint == "next" {
            body.merge(["enablePersistentPlaylistPanel": true, "isAudioOnly": true]) { $1 }
        }
        let search: SearchAudit.Context = endpoint == "search" && settings.target == .music ? .continuation : .automatic
        let probe = Probe(
            endpoint: endpoint, body: body, authenticated: settings.usableCredentials != nil, search: search, signInHint: false,
            analysis: Self.continuationAnalysis
        )
        return await Self.run(probe, settings: settings)
    }

    private static func authLine(_ needed: Bool, settings: Settings) {
        if needed {
            print("   Auth required: \(settings.credentials != nil ? "✅ cookies available" : "❌ no cookies found")")
        }
        print()
    }

    static func run(_ probe: Probe, settings: Settings) async -> Bool {
        let credentials = probe.authenticated ? settings.credentials : nil
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials?.cookies ?? [])
            let (json, status) = try await api.json(probe.endpoint, probe.body, auth: credentials)
            if [401, 403].contains(status) {
                print("❌ HTTP \(status) - Authentication required" + (probe.signInHint ? "\n   Run the Kaset app and sign in, then try again." : ""))
                return false
            }
            print("\(HTTP.icon(status)) HTTP \(status)\n\n" + ResponseSummary.live(json, verbose: settings.verbose, target: settings.target, search: probe.search))
            probe.analysis.map { print($0(json)) }
            let pretty = try json.data(pretty: true)
            if settings.verbose {
                print("\n📄 Raw response (pretty-printed):\n" + String(decoding: pretty, as: UTF8.self))
            }
            if let output = settings.output {
                try PrivateFile.write(pretty, to: output)
                print("\n💾 Saved with owner-only permissions: \(output)")
            }
            return HTTP.isSuccess(status)
        } catch {
            print("❌ Error: \(error.localizedDescription)")
            return false
        }
    }

    static func continuationAnalysis(_ json: JSON) -> String {
        var lines = ["\n📊 Continuation Analysis:"]
        let groups = SearchAudit.actionGroups(json)
        if case let .object(contents) = json["continuationContents"] {
            lines.append("   Found continuationContents with keys: \(contents.keys.sorted())")
            for key in contents.keys.sorted() {
                let renderer = contents[key] ?? .null
                if case let .array(items) = renderer["contents"] {
                    lines.append("   └─ \(key): \(items.count) items")
                    if key == "playlistPanelContinuation" {
                        let songs = items.count { $0["playlistPanelVideoRenderer"].exists || $0["playlistPanelVideoWrapperRenderer"].exists }
                        lines.append("   └─ Songs in continuation: \(songs)")
                    }
                }
                if case let .array(tokens) = renderer["continuations"] {
                    lines.append("   └─ \(key) has 'continuations' array (\(tokens.count) tokens)")
                    lines += tokens.first?["nextRadioContinuationData"].exists == true ? ["   └─ Has nextRadioContinuationData (more mix songs available)"] : []
                }
            }
        } else if !groups.isEmpty {
            lines.append("   Found action-envelope continuation format")
            for (index, group) in groups.enumerated() {
                lines += ["   └─ Group \(index): \(group.envelope).\(group.command)", "      └─ continuationItems: \(group.items.count) items"]
            }
        } else {
            lines += ["   ⚠️ No recognized continuation format found", "   Top-level keys: \(json.object.keys.sorted())"]
        }
        return lines.joined(separator: "\n")
    }

    static func wire(_ endpoint: String, body: [String: JSON], settings: Settings) async -> Bool {
        let auth = Self.actionNeedsAuth(endpoint, settings: settings)
        let credentials = auth ? settings.credentials : nil
        print("\(auth ? "🔐" : "🌐") Inspecting wire response: \(endpoint)")
        if auth {
            print("   Auth material: \(settings.usableCredentials != nil ? "✅ available" : "❌ unavailable")")
        }
        print("   Raw response values stay hidden\n")
        do {
            let api = try await InnerTube.connect(settings, cookies: credentials?.cookies ?? [])
            let response = try await api.send(endpoint, body, auth: credentials)
            print(WireAudit.summary(response))
            if endpoint == "next" {
                print(Queue.ratingAudit(response.data))
            }
            if let output = settings.output {
                try PrivateFile.write(response.data, to: output)
                print("\n💾 Saved raw response with owner-only permissions: \(output)")
                print("   ⚠️ Treat this file as sensitive; it may contain personalized or opaque data.")
            }
            return HTTP.isSuccess(response.status)
        } catch {
            print("❌ Error: \(error.localizedDescription)")
            return false
        }
    }

    static func analyzeFile(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        do {
            let json = try JSON(data: Data(contentsOf: url))
            guard case .object = json else {
                print("❌ Saved response is not a JSON object")
                return false
            }
            print("📄 Analyzing saved response: \(url.lastPathComponent)\n   Raw JSON and token values remain hidden\n")
            print(ResponseSummary.saved(json))
            return true
        } catch {
            print("❌ Failed to analyze saved response: \(error.localizedDescription)")
            return false
        }
    }
}
