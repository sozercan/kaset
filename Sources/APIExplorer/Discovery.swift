import Darwin
import Foundation

struct DiscoveryRun: Sendable {
    enum MobileAuth: Sendable {
        case web
        case cookieOnly
        case token(path: String)
    }

    struct Mobile: Sendable {
        var kind: MobileProfile.Kind
        var webKey = false
        var auth = MobileAuth.web
    }

    var endpoint: String
    var inlineBody: String?
    var bodyFile: String?
    var follow: [Int] = []
    var limit = 40
    var mobile: Mobile?
}

enum Discovery {
    static let schemaKeys: Set<String> = [
        "responseContext", "mainAppWebResponseContext", "loggedOut", "serviceTrackingParams", "service", "params",
        "key", "value", "visitorData", "trackingParams", "clickTrackingParams", "error", "code", "status", "message",
        "contents", "content", "continuationContents", "continuationItems", "onResponseReceivedActions", "onResponseReceivedEndpoints", "onResponseReceivedCommands",
        "actions", "videoDetails", "queueDatas", "tabs", "header", "footer", "items", "options", "menu", "data",
        "title", "subtitle", "secondSubtitle", "text", "label", "simpleText", "runs", "secondaryText",
        "browseId", "videoId", "videoIds", "playlistId", "playlistSetVideoId", "query", "input", "index",
        "isAudioOnly", "enablePersistentPlaylistPanel", "tunerSettingValue", "continuation", "continuations", "token",
        "nextContinuationData", "nextRadioContinuationData", "reloadContinuationData", "isSelected", "selected",
        "formData", "selectedValues", "opaqueToken", "selectionFormValue", "formItemEntityKey", "newCheckedState",
        "frameworkUpdates", "entityBatchUpdate", "mutations", "payload", "musicFormBooleanChoice",
        "pageType", "musicVideoType", "browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig",
        "thumbnail", "thumbnails", "image", "sources", "url", "width", "height", "icon", "iconType", "badges",
        "flexColumns", "fixedColumns", "playlistItemData", "overlay", "shelfId", "counterpart", "isShortcut",
        "newElement", "type", "componentType", "model", "onTap", "onLongPress", "commands", "command", "acceptButton",
        "feedbackToken", "feedbackTokens", "dismissalToken", "accessToken", "accountId",
        "browseEndpoint", "browseSectionListReloadEndpoint", "searchEndpoint", "watchEndpoint", "watchPlaylistEndpoint",
        "navigationEndpoint", "navigationCommand", "playNavigationEndpoint", "startPlaybackCommand", "innertubeCommand",
        "serviceEndpoint", "defaultServiceEndpoint", "toggledServiceEndpoint", "submitEndpoint", "feedbackEndpoint",
        "getTranscriptEndpoint", "continuationEndpoint", "continuationCommand", "commandExecutorCommand", "serialCommand",
        "selectedCommand", "onDeselectedCommand", "musicLibraryPersistLaunchNavigationCommand", "musicCheckboxFormItemMutatedCommand",
        "musicBrowseFormBinderCommand", "reloadContinuationItemsCommand", "appendContinuationItemsAction",
        "singleColumnBrowseResultsRenderer", "twoColumnBrowseResultsRenderer", "singleColumnMusicWatchNextResultsRenderer",
        "tabbedSearchResultsRenderer", "twoColumnSearchResultsRenderer", "tabRenderer", "tabbedRenderer",
        "watchNextTabbedResultsRenderer", "sectionListRenderer", "itemSectionRenderer", "gridRenderer", "gridHeaderRenderer",
        "musicShelfRenderer", "musicPlaylistShelfRenderer", "musicCardShelfRenderer", "musicCardShelfHeaderBasicRenderer",
        "musicCarouselShelfRenderer", "musicCarouselShelfBasicHeaderRenderer", "musicImmersiveCarouselShelfRenderer",
        "musicDescriptionShelfRenderer", "musicTwoRowItemRenderer", "musicResponsiveListItemRenderer", "musicMultiRowListItemRenderer",
        "musicResponsiveListItemFlexColumnRenderer", "musicResponsiveListItemFixedColumnRenderer", "musicResponsiveHeaderRenderer",
        "musicDetailHeaderRenderer", "musicEditablePlaylistDetailHeaderRenderer", "musicImmersiveHeaderRenderer", "musicVisualHeaderRenderer",
        "musicQueueRenderer", "playlistPanelRenderer", "playlistPanelVideoRenderer", "playlistPanelVideoWrapperRenderer",
        "chipCloudRenderer", "chipCloudChipRenderer", "feedFilterChipBarRenderer", "musicSortFilterButtonRenderer",
        "musicMultiSelectMenuRenderer", "musicMultiSelectMenuItemRenderer", "musicNavigationButtonRenderer",
        "menuRenderer", "menuNavigationItemRenderer", "menuServiceItemRenderer", "toggleMenuServiceItemRenderer",
        "musicMenuTitleRenderer", "buttonRenderer", "toggleButtonRenderer", "musicPlayButtonRenderer", "likeButtonRenderer",
        "musicThumbnailRenderer", "musicItemThumbnailOverlayRenderer", "musicInlineBadgeRenderer", "metadataBadgeRenderer",
        "continuationItemRenderer", "counterpartRenderer", "dismissableDialogContentSectionRenderer",
        "tastebuilderRenderer", "tastebuilderItemRenderer", "messageRenderer", "notificationTextRenderer",
        "elementRenderer", "musicSpeedDialShelfModel", "musicGridItemCarouselModel", "musicListItemCarouselModel",
        "musicQuickPicksModel", "timedLyricsModel", "searchSuggestionsSectionRenderer", "searchSuggestionRenderer",
        "historySuggestionRenderer", "transcriptRenderer", "transcriptSearchPanelRenderer", "transcriptSegmentListRenderer",
        "transcriptSegmentRenderer", "transcriptSectionHeaderRenderer", "engagementPanelSectionListRenderer",
    ]

    static let publicBrowseIDs: Set<String> = [
        "FEmusic_home", "FEmusic_explore", "FEmusic_charts", "FEmusic_moods_and_genres", "FEmusic_moods_and_genres_category",
        "FEmusic_new_releases", "FEmusic_podcasts", "FEmusic_radio_builder",
        "FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_liked_videos", "FEmusic_history",
        "FEmusic_library_landing", "FEmusic_library_artists", "FEmusic_library_corpus_artists", "FEmusic_library_corpus_track_artists",
        "FEmusic_library_songs", "FEmusic_library_non_music_audio_list", "FEmusic_library_non_music_audio_channels_list",
        "FEmusic_library_user_profile_channels_list", "FEmusic_tastebuilder", "FEmusic_listening_review",
        "FEmusic_recently_played", "FEmusic_offline", "FEmusic_library_privately_owned_landing", "FEmusic_library_privately_owned_tracks",
        "FEmusic_library_privately_owned_albums", "FEmusic_library_privately_owned_releases", "FEmusic_library_privately_owned_artists",
        "FEsubscriptions", "FElibrary", "FEhistory", "FEplaylist_aggregation",
        "FEwhat_to_watch", "FEgaming_destination", "FEnews_destination", "FEsports_destination",
        "FElive_destination", "FEfashion_destination", "FElearning_destination",
    ]

    static let safePageTypes: Set<String> = [
        "MUSIC_PAGE_TYPE_ALBUM", "MUSIC_PAGE_TYPE_AUDIOBOOK", "MUSIC_PAGE_TYPE_ARTIST", "MUSIC_PAGE_TYPE_LIBRARY_ARTIST",
        "MUSIC_PAGE_TYPE_ARTIST_DISCOGRAPHY", "MUSIC_PAGE_TYPE_USER_CHANNEL", "MUSIC_PAGE_TYPE_PLAYLIST",
        "MUSIC_PAGE_TYPE_PODCAST_SHOW_DETAIL_PAGE", "MUSIC_PAGE_TYPE_TRACK_CREDITS", "MUSIC_PAGE_TYPE_TRACK_RELATED",
        "MUSIC_VIDEO_TYPE_ATV", "MUSIC_VIDEO_TYPE_OMV", "MUSIC_VIDEO_TYPE_UGC", "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC",
        "MUSIC_VIDEO_TYPE_PODCAST_EPISODE",
    ]

    static let safeLabels: Set<String> = [
        "All", "Albums", "Artists", "Songs", "Videos", "Playlists", "Podcasts", "Episodes", "Profiles", "Channels",
        "Featured playlists", "Community playlists", "Uploads", "Your library", "Downloads",
        "Recently added", "Recently saved", "Recently played", "A to Z", "Z to A", "Popular", "Newest first",
        "Speed dial", "Speed Dial", "Listen again", "Quick picks",
        "Workout", "Focus", "Relax", "Commute", "Energize", "Sleep", "Party", "Romance", "Feel good", "Sad",
        "Discover", "Familiar", "New releases", "Deep cuts", "Upbeat", "Downbeat", "Chill",
        "Song credits", "View song credits", "Performed by", "Written by", "Produced by", "Music metadata provided by",
        "Lyrics", "Related", "Up next", "Start radio", "Create a radio", "Tune your music",
        "You might also like", "Recommended playlists", "Similar artists", "About the artist", "Other versions",
        "More from the artist", "From the album", "Featured on", "Music videos", "Recommended music videos",
        "Not interested", "Don't recommend channel", "Remove from history", "Pin to Listen again", "Unpin from Listen again",
        "Artist variety", "Song selection", "Low", "Medium", "High", "Blend", "Familiarity", "Popularity",
        "United States", "United Kingdom", "Turkey", "Türkiye", "Japan", "Global", "Top songs", "Top music videos",
    ]

    static func schemaKey(_ key: String) -> String {
        self.schemaKeys.contains(key) ? key : "<key>"
    }

    static func browseFamily(_ value: String) -> String {
        if self.publicBrowseIDs.contains(value) {
            return value
        }
        let family = ["FEmusic_", "MPLA", "MPTC", "MPTR", "MPLY", "MPRE", "MPSP", "VL", "UC"].first { value.hasPrefix($0) }
        return family.map { $0 + "…" } ?? "<browse-id>"
    }

    static func help() -> String {
        var lines = [
            "Usage: discover <endpoint> <body-json> [--guest] [--follow N] [-v] [-o report.txt]",
            "Use --body-file <mode-0600-path|-> for private IDs or opaque request parameters.",
            "Supported read-only endpoints and fields:",
        ]
        for endpoint in DiscoveryRequest.allowedFields.keys.sorted() {
            lines.append("  " + endpoint + ": " + (DiscoveryRequest.allowedFields[endpoint] ?? []).sorted().joined(separator: ", "))
        }
        lines += [
            "Navigation indices are local to each response. Repeat --follow for up to five hops.",
            "Responses can reorder between runs. Inspect the selected route at each step.",
            "Authentication is reused for every hop when Kaset cookies exist; --guest suppresses it.",
            "-v adds field/type paths, never raw values. -o saves only the redacted report.",
            "--ios-music or --android-music uses that mobile profile on every hop, with no web API key.",
            "--mobile-web-key adds the resolved web API key to mobile discovery for auth comparison.",
            "--mobile-cookie-only omits SAPISIDHASH on mobile discovery while retaining saved cookies.",
            "--mobile-token-file <mode-0600-path> uses a mobile OAuth access token instead of web cookies.",
            "Token files must be owned by you, have mode 0600 and no extended ACL, and not be symlinks.",
            "The report destination must not refer to the cookie archive, token file, or request-body file, including redirected stdin.",
            "Do not put tokens in command arguments, reports, or chat. Token acquisition is separate.",
            "Web-cookie mobile probes were rejected; cookie-only probes returned a guest session.",
            "A content envelope or HTTP 200 alone does not prove a feature works or auth succeeded.",
            "Only FEmusic_charts accepts formData, with one two-letter country in selectedValues.",
            "Library chips and sort menus expose only their browse reads; bundled state changes stay hidden.",
            "Taste-profile acceptance buttons are inspected without exposing a replayable action.",
            "Examples:",
            "  swift run api-explorer discover browse '{\"browseId\":\"FEmusic_charts\"}' --guest",
            "  swift run api-explorer discover next '{\"videoId\":\"dQw4w9WgXcQ\"}' --guest",
            "  swift run api-explorer discover browse '{\"browseId\":\"FEmusic_home\"}' --guest --follow 0",
            "  swift run api-explorer discover browse '{\"browseId\":\"FEmusic_home\"}' --ios-music --guest -v",
        ]
        return lines.joined(separator: "\n")
    }

    static func outputOverwritesInput(
        _ output: String, bodyFile: String?, tokenFile: String?, cookieFile: URL?, standardInput: Int32 = STDIN_FILENO
    ) -> Bool {
        let inputs = [tokenFile, bodyFile == "-" ? nil : bodyFile, cookieFile?.path].compactMap(\.self)
        return inputs.contains { PrivateFile.sameFile($0, output) }
            || (bodyFile == "-" && PrivateFile.descriptor(standardInput, refersTo: output))
    }
}

extension Discovery {
    private struct Transcript {
        var reports: [String] = []

        mutating func record(_ report: String) {
            print(report)
            self.reports.append(report)
        }
    }

    private struct Plan {
        let request: DiscoveryRequest
        let credentials: Credentials?
        let client: Client
        let needsKey: Bool
    }

    static func run(_ run: DiscoveryRun, settings: Settings) async -> Bool {
        guard let body = try? PrivateFile.requestBody(inline: run.inlineBody, file: run.bodyFile) else {
            print("❌ Could not read the discovery request body")
            return false
        }
        var transcript = Transcript()
        let tokenFile: String? = if case let .token(path)? = run.mobile?.auth {
            path
        } else {
            nil
        }
        if let output = settings.output,
           Self.outputOverwritesInput(output, bodyFile: run.bodyFile, tokenFile: tokenFile, cookieFile: Credentials.backupFile())
        {
            transcript.record("The discovery report destination must differ from the cookie archive, --body-file, and --mobile-token-file, including redirected stdin.")
            return false
        }
        var succeeded: Bool
        do {
            let plan = try Self.plan(run, body: body, settings: settings, transcript: &transcript)
            succeeded = try await Self.explore(plan, run: run, settings: settings, transcript: &transcript)
        } catch {
            transcript.record(Self.message(for: error))
            succeeded = false
        }
        return Self.save(transcript, to: settings.output) && succeeded
    }

    private static func message(for error: any Error) -> String {
        switch error as? DiscoveryError {
        case .invalidMobileToken:
            "Invalid mobile access-token file. Use a raw token of 1-8192 bytes in a mode-0600 regular file owned by you, without a symlink or extended ACL."
        case .unsupportedRequest:
            "Unsupported discovery request. See discover help for allowed endpoints and fields; only the chart country form is accepted."
        case nil:
            "Discovery failed while reading the request or contacting YouTube. Sensitive error details are hidden."
        }
    }

    private static func save(_ transcript: Transcript, to output: String?) -> Bool {
        guard let output else { return true }
        do {
            try PrivateFile.write(Data((transcript.reports.joined(separator: "\n\n") + "\n").utf8), to: output)
            print("Saved a redacted discovery report with owner-only permissions.")
            return true
        } catch {
            print("Could not save the discovery report with owner-only permissions.")
            return false
        }
    }

    private static func token(_ path: String) throws -> String {
        do { return try PrivateFile.accessToken(path) } catch { throw DiscoveryError.invalidMobileToken }
    }

    private static func plan(_ run: DiscoveryRun, body: [String: JSON], settings: Settings, transcript: inout Transcript) throws -> Plan {
        let request = try DiscoveryRequest(endpoint: run.endpoint, body: body)
        let auth: MobileProfile.Auth? = switch run.mobile?.auth {
        case let .token(path)?: try .bearer(Self.token(path))
        case .cookieOnly?: .cookieOnly
        case .web?: .web
        case nil: nil
        }
        let bearer = if case .bearer? = auth {
            true
        } else {
            false
        }
        let credentials = bearer ? nil : settings.credentials
        let authenticated = credentials?.isUsable ?? false
        let cookies = authenticated || (auth == .cookieOnly && credentials?.cookieHeader != nil)
        let authentication = bearer ? "mobile OAuth supplied on every hop" : (cookies ? "web cookies supplied on every hop" : "guest")
        transcript.record("Read-only discovery. Response values, account IDs, and tokens stay hidden.")
        transcript.record("Client: \(run.mobile?.kind.rawValue ?? settings.target.clientName); authentication: \(authentication)")
        guard let mobile = run.mobile, let auth else {
            transcript.record("Captured: " + ISO8601DateFormatter().string(from: Date()))
            return Plan(request: request, credentials: credentials, client: .web, needsKey: true)
        }
        let profile = MobileProfile(mobile.kind, version: settings.clientVersion)
        transcript.record("Mobile profile version: \(profile.version); source: \(settings.clientVersion == nil ? "configured default" : "override")")
        transcript.record("Mobile web API key: \(mobile.webKey ? "resolved from web configuration" : "omitted")")
        transcript.record("Mobile authorization header: \(bearer ? "Bearer" : (authenticated && auth != .cookieOnly ? "SAPISIDHASH" : "omitted"))")
        if cookies {
            transcript.record("Mobile web-cookie authentication must be confirmed by the server session, not credential presence.")
        }
        transcript.record("Captured: " + ISO8601DateFormatter().string(from: Date()))
        return Plan(request: request, credentials: credentials, client: .mobile(profile, auth), needsKey: mobile.webKey)
    }

    private static func explore(_ plan: Plan, run: DiscoveryRun, settings: Settings, transcript: inout Transcript) async throws -> Bool {
        let cookies = plan.credentials.flatMap { $0.isUsable ? $0.cookies : nil } ?? []
        let api = try await InnerTube.connect(settings, cookies: cookies, needsKey: plan.needsKey)
        var request = plan.request
        for step in 0 ... run.follow.count {
            let wire = try await api.send(request.endpoint, request.body, auth: plan.credentials, client: plan.client)
            guard let response = try? JSON(data: wire.data), case .object = response else {
                transcript.record("Step \(step): \(request.summary)\nHTTP \(wire.status); response is not a JSON object. Use wire-action to inspect its format.")
                return false
            }
            let audit = DiscoveryAudit(response: response, request: request)
            transcript.record("Step \(step): \(request.summary)\nHTTP \(wire.status); bytes=\(wire.data.count)\n" + audit.rendered(limit: run.limit, verbose: settings.verbose))
            guard wire.succeeded, !audit.hasAPIError else { return false }
            guard step < run.follow.count else { break }
            let index = run.follow[step]
            guard audit.navigation.indices.contains(index) else {
                transcript.record("Selected navigation index is absent in this response. Re-run discover to inspect current entries.")
                return false
            }
            transcript.record("Following [\(index)] \(audit.navigation[index].summary)")
            request = audit.navigation[index].request
        }
        return true
    }
}
