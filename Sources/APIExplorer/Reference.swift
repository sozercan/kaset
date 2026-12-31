enum Reference {
    static let endpoints = """
    ╔══════════════════════════════════════════════════════════════════════════════╗
    ║                      YouTube Music API Endpoint Reference                     ║
    ╚══════════════════════════════════════════════════════════════════════════════╝

    ═══════════════════════════════════════════════════════════════════════════════
    📚 BROWSE ENDPOINTS (POST /browse with browseId)
    ═══════════════════════════════════════════════════════════════════════════════

    🌐 PUBLIC (No Auth Required)
    ───────────────────────────────────────────────────────────────────────────────
    FEmusic_home                  Home feed with personalized recommendations
    FEmusic_explore               Explore page (new releases, charts shortcuts)
    FEmusic_charts                Top songs, albums, trending by country/genre
    FEmusic_moods_and_genres      Browse by mood (Chill, Focus) or genre (Pop, Rock)
    FEmusic_new_releases          Recently released albums, singles, videos
    FEmusic_podcasts              Podcast discovery
    FEmusic_radio_builder         Radio controls and form entities (creation unverified)

    🔐 AUTHENTICATED (Requires Sign-in)
    ───────────────────────────────────────────────────────────────────────────────
    FEmusic_liked_playlists       User's saved/created playlists
    FEmusic_liked_albums          User's saved albums
    FEmusic_liked_videos          Liked songs (returns playlist format)
    FEmusic_history               Listening history (organized by time)
    FEmusic_library_landing       Library overview page
    FEmusic_tastebuilder          Artist-selection data; acceptance is not replayable in discover
    FEmusic_listening_review      Recap probe (signed-in sample returned a message only)
    FEmusic_library_artists       Rejected with HTTP 400 in current sessions
    FEmusic_library_corpus_artists Followed artists (returns public UC... pages)
    FEmusic_library_corpus_track_artists  Artists chip from Library (returns MPLAUC... pages)
    FEmusic_library_songs         Unverified legacy ID; the Songs chip issues FEmusic_liked_videos
    FEmusic_library_non_music_audio_list       Dedicated podcast library
    FEmusic_library_non_music_audio_channels_list Podcast library channel filter (preserve params)
    FEmusic_library_user_profile_channels_list Profiles filter (preserve issued params)
    FEmusic_recently_played       Recently played content
    FEmusic_offline               Downloaded content (may not work on desktop)

    🔐 UPLOADS (User-Uploaded Content)
    ───────────────────────────────────────────────────────────────────────────────
    FEmusic_library_privately_owned_landing   Uploads landing page
    FEmusic_library_privately_owned_tracks    User-uploaded songs
    FEmusic_library_privately_owned_releases  Upload Albums chip (empty signed-in sample verified)
    FEmusic_library_privately_owned_albums    Rejected legacy probe; use the issued releases route
    FEmusic_library_privately_owned_artists   Artists from user uploads

    🌐 DYNAMIC BROWSE IDs (Pattern-based)
    ───────────────────────────────────────────────────────────────────────────────
    VL{playlistId}                Playlist detail (e.g., VLPLxyz...)
    UC{channelId}                 Artist/Channel detail (e.g., UCxyz...)
    MPLAUC{libraryArtistId}       Library artist detail (from Artists chip, requires auth)
    MPREb_{albumId}               Album detail
    MPLYt_{lyricsId}              Lyrics content
    MPTC{creditsId}               Song credits dialog (use server-issued browseId)
    MPTR{relatedId}               Related tracks, playlists, artists (from next tabs)
    FEmusic_moods_and_genres_category   Mood/Genre category (with params)

    ═══════════════════════════════════════════════════════════════════════════════
    📡 ACTION ENDPOINTS
    ═══════════════════════════════════════════════════════════════════════════════

    🌐 PUBLIC
    ───────────────────────────────────────────────────────────────────────────────
    search                        Search for content
                                  Body: {"query": "search term"}

    music/get_search_suggestions  Autocomplete suggestions
                                  Body: {"input": "partial query"}

    player                        Video metadata, streaming formats, thumbnails
                                  Body: {"videoId": "VIDEO_ID"}

    next                          Track info, lyrics ID, radio queue, feedback tokens
                                  Body: {"videoId": "VIDEO_ID"}

    music/get_queue               Queue data for videos or full playlist tracks
                                  Body: {"videoIds": ["ID1", "ID2"]}
                                    or: {"playlistId": "RDCLAK..."}  (returns ALL tracks)
                                  Note: Response uses playlistPanelVideoWrapperRenderer
                                        wrapper structure, not direct playlistPanelVideoRenderer

    guide                         Sidebar navigation structure
                                  Body: {}

    🔐 RATINGS (Requires Auth)
    ───────────────────────────────────────────────────────────────────────────────
    like/like                     Like a song/album/playlist
                                  Body: {"target": {"videoId": "VIDEO_ID"}}

    like/dislike                  Dislike a song
                                  Body: {"target": {"videoId": "VIDEO_ID"}}

    like/removelike               Remove like/dislike rating
                                  Body: {"target": {"videoId": "VIDEO_ID"}}

    🔐 LIBRARY MANAGEMENT (Requires Auth)
    ───────────────────────────────────────────────────────────────────────────────
    feedback                      Add/remove from library via feedback tokens
                                  Body: {"feedbackTokens": ["TOKEN"]}

    subscription/subscribe        Subscribe to an artist
                                  Body: {"channelIds": ["UC..."]}

    subscription/unsubscribe      Unsubscribe from an artist
                                  Body: {"channelIds": ["UC..."]}

    🔐 PLAYLIST MANAGEMENT (Requires Auth)
    ───────────────────────────────────────────────────────────────────────────────
    playlist/get_add_to_playlist  Get playlists for "Add to Playlist" menu
                                  Body: {"videoId": "VIDEO_ID"}

    playlist/create               Create a new playlist
                                  Body: {"title": "Name", "privacyStatus": "PRIVATE"}

    playlist/delete               Delete a playlist
                                  Body: {"playlistId": "PLxyz..."}

    browse/edit_playlist          Add/remove tracks from playlist
                                  Body: {"playlistId": "...", "actions": [...]}

    🔐 ACCOUNT (Requires Auth)
    ───────────────────────────────────────────────────────────────────────────────
    account/account_menu          Account settings and options
                                  Body: {}

    notification/get_notification_menu   User notifications
                                  Body: {}

    stats/watchtime               Listening statistics
                                  Body: {}

    ═══════════════════════════════════════════════════════════════════════════════
    📌 OPTIONAL LIBRARY SORT PARAMS
    ═══════════════════════════════════════════════════════════════════════════════

    ggMGKgQIARAA    Alphabetical A-Z
    ggMGKgQIARAB    Alphabetical Z-A
    ggMGKgQIABAB    Recently Added

    Saved albums use FEmusic_liked_albums and do not require params for the default order.
    Example: swift run api-explorer browse FEmusic_liked_albums

    FEmusic_library_corpus_track_artists is the Library Artists chip endpoint.
    It requires sign-in for useful content but does not need sort params.
    Signed-in responses return MPLAUC... browseIds (MUSIC_PAGE_TYPE_LIBRARY_ARTIST).
    Browsing an MPLAUC... page directly also requires sign-in.

    ═══════════════════════════════════════════════════════════════════════════════
    ▶️ YOUTUBE MODE (--youtube: www.youtube.com, WEB client)
    ═══════════════════════════════════════════════════════════════════════════════

    🌐/🔐 BROWSE (auth used automatically when cookies are available)
    ───────────────────────────────────────────────────────────────────────────────
    FEwhat_to_watch               Home feed (personalized recommendations)
    FE{gaming,news,sports,live,fashion,learning}_destination
                                  Explore destination feeds
    FEsubscriptions               Subscriptions feed (requires auth)
    FElibrary                     Library overview (requires auth)
    FEhistory                     Watch history (requires auth)
    FEplaylist_aggregation        User playlists list (requires auth)
    VLWL                          Watch Later playlist (requires auth)
    VLLL                          Liked videos playlist (requires auth)
    VL{playlistId}                Playlist detail
    UC{channelId}                 Channel page (tab via params)

    📡 ACTIONS
    ───────────────────────────────────────────────────────────────────────────────
    search                        Body: {"query": "..."} (+"params" for filters)
    next                          Watch-next/related: Body: {"videoId": "..."}
    guide                         Sidebar incl. subscriptions list. Body: {}
    like/like, like/removelike    Body: {"target": {"videoId": "..."}}
    subscription/subscribe        Body: {"channelIds": ["UC..."]}
    subscription/unsubscribe      Body: {"channelIds": ["UC..."]}
    browse/edit_playlist          Watch Later add/remove via playlistId "WL"

    🤖 AI / PANEL TRANSPORTS (experimental, inspect with redacted audit commands)
    ───────────────────────────────────────────────────────────────────────────────
    get_answer                    Timed/polling AI answer command transport
    get_panel                     Engagement-panel continuation/bootstrap transport
    streaming_panel               Chunked engagement-panel response transport
    get_watch                     Combined player + watch-next bootstrap transport

    Audit a video:                swift run api-explorer ask-video-audit <VIDEO_ID>
    Compare Ask request profiles: swift run api-explorer ask-video-parity <VIDEO_ID>
    Inspect wire format:          swift run api-explorer --youtube wire-action <ep> '{}'
    Discover read-only routes:    swift run api-explorer discover help
    Signed-in Library filters:   swift run api-explorer discover browse '{"browseId":"FEmusic_library_landing"}'
    Transcript navigation:       next may issue getTranscriptEndpoint; guest replay returned 400

    ═══════════════════════════════════════════════════════════════════════════════
    💡 USAGE TIPS
    ═══════════════════════════════════════════════════════════════════════════════

    Check auth status:     swift run api-explorer auth
    Explore with verbose:  swift run api-explorer browse FEmusic_charts -v
    Dynamic browse ID:     swift run api-explorer browse VLPLrAXtmErZgOeiKm4sgNOknGvNjby9efdf
    Action with body:      swift run api-explorer action player '{"videoId":"dQw4w9WgXcQ"}'

    * Param-based library endpoints above return HTTP 400 without both auth AND params

    """

    static let help = """
    YouTube Music and YouTube API Explorer
    ======================================

    A standalone tool for exploring YouTube Music and regular YouTube API endpoints.
    Supports public and authenticated endpoints (reads cookies from Kaset app).

    Usage:
      swift run api-explorer <command> [options]

    Commands:
      browse <browseId> [params]     Explore a browse endpoint
      action <endpoint> [body]       Explore a JSON action endpoint
      wire-action <endpoint> [body]  Safely inspect JSON, streaming, or opaque responses
      discover <endpoint> [body]     Inspect read-only navigation, filters, and response shapes
      ask-video-audit <videoId>      Audit Ask Gemini / YouChat without sending a prompt
      ask-video-parity <videoId>     Compare ordered read-only Ask request profiles
      ask-video-live-test <videoId>  Replay the server-issued summary suggestion
      ask-video-free-text-test <videoId>
                                     Validate one server-commanded free-text request
      search-audit <query>           Audit live Music search shapes, filters, and continuations
      continuation <token> [ep]      Explore a continuation (ep: 'browse', 'search', or 'next')
      audio-probe <videoId>          Test native audio as a guest without printing stream URLs
      audio-probe-account <videoId>  Test the 256 kbps audio a signed-in Premium account receives
      play-report-probe <videoId>    Check the signed-in play reporting addresses without reporting a play
      play-report-send <videoId>     Report a 22-second play to the signed-in account's history (changes account data)
      queue-probe <videoId> [playlistId]
                                     Summarize the Music next/radio queue shape
      analyze-file <path>            Safely summarize a saved JSON response
      list                           List all known endpoints
      auth                           Check authentication status
      accounts                       Discover available accounts (via authuser)
      brandaccounts                  List all brand accounts with their IDs
      ytcfg [url]                    Probe an HTTPS YouTube page's ytcfg identity
                                     (DATASYNC_ID/SESSION_INDEX)
      signin-probe <brandId> [N] [next]
                                     Read-only: follow a synthesized brand /signin and report
                                     whether the session identity flips (issue #277)
      signin-probe-real [next]       Read-only: follow the server-issued brand signin URL
      help                           Show this help message

    Options:
      -v, --verbose                  Show raw JSON or expand audits; discover/queue-probe stay redacted
      -o, --output <file>            Save mode-0600 output; discover/queue-probe stay redacted
      --body-file <path|->           Read a sensitive JSON body from a chmod-600 file or stdin
      --prompt-file <path|->         Read a private prompt from a mode-0600 file or stdin
      --confirm-live-ai              Required acknowledgement for live Ask commands
      --confirm-history-write        Required acknowledgement for play-report-send
      --fresh-chats N                Run 1-3 independent summary chats (default: 1)
      --follow-up                    Replay the first server-issued follow-up suggestion
      --follow <index>               Follow a numbered discover entry, repeat up to 5 times
      --limit N                      Show 1-500 discover entries (default: 40)
      --authuser N                   Use Google account at index N (for multi-account)
      --brand <ID>                   Use brand account ID (21-digit number)
      --client-version <version>     Override the resolved InnerTube client version
      --hl <code>                    Override the InnerTube `hl` language parameter
                                     (default: en). Use to compare how a locale
                                     code localizes real responses.
      --youtube, --yt                Target regular YouTube (www.youtube.com, WEB client)
                                     instead of YouTube Music
      --ios-music                    Use IOS_MUSIC with discover, including mobile Home models
      --android-music                Use ANDROID_MUSIC with discover
      --mobile-web-key               Add the resolved web API key to mobile discovery
      --mobile-cookie-only           Omit SAPISIDHASH while retaining cookies for comparison
      --mobile-token-file <path>     Read a mobile OAuth access token from a mode-0600 file
      --no-auth, --guest             Force signed-out requests even if Kaset cookies exist

    YouTube mode examples:
      # Browse YouTube surfaces (auth used automatically when cookies exist)
      swift run api-explorer --youtube --guest browse FEwhat_to_watch     # Signed-out Home feed
      swift run api-explorer --youtube --guest browse FEgaming_destination # Signed-out Explore destination
      swift run api-explorer --youtube browse FEsubscriptions     # Subscriptions feed
      swift run api-explorer --youtube browse FEhistory           # Watch history
      swift run api-explorer --youtube browse VLWL                # Watch Later
      swift run api-explorer --youtube browse VLLL                # Liked videos
      swift run api-explorer --youtube --guest action search '{"query":"swift concurrency"}'
      swift run api-explorer --youtube action next '{"videoId":"dQw4w9WgXcQ"}'
      swift run api-explorer --youtube action guide '{}'          # Sidebar + subscriptions list
      swift run api-explorer ask-video-audit dQw4w9WgXcQ          # Redacted AI audit
      swift run api-explorer ask-video-parity dQw4w9WgXcQ         # Read-only profile matrix
      swift run api-explorer ask-video-live-test dQw4w9WgXcQ --confirm-live-ai --follow-up
      swift run api-explorer ask-video-free-text-test dQw4w9WgXcQ --confirm-live-ai --prompt-file -
      swift run api-explorer --youtube wire-action get_watch '{"playerRequest":{"videoId":"dQw4w9WgXcQ"},"watchNextRequest":{"videoId":"dQw4w9WgXcQ"}}'
      swift run api-explorer --youtube wire-action streaming_panel --body-file /path/to/private-body.json

    Examples:
      # Explore public endpoints
      swift run api-explorer browse FEmusic_home
      swift run api-explorer browse FEmusic_charts
      swift run api-explorer browse FEmusic_moods_and_genres -v

      # Explore authenticated endpoints (requires Kaset sign-in)
      swift run api-explorer browse FEmusic_liked_playlists
      swift run api-explorer browse FEmusic_history
      swift run api-explorer browse FEmusic_library_corpus_track_artists

      # Discover brand accounts and use them
      swift run api-explorer brandaccounts                            # List brand accounts with IDs
      swift run api-explorer browse FEmusic_liked_playlists --brand <ID>  # Use brand account

      # Action endpoints
      swift run api-explorer action search '{"query":"never gonna give you up"}'
      swift run api-explorer action player '{"videoId":"dQw4w9WgXcQ"}'
      swift run api-explorer action next '{"playlistId":"RDEM...","videoId":"abc123"}'
      swift run api-explorer queue-probe dQw4w9WgXcQ

      # Deeply audit YouTube Music search response coverage
      swift run api-explorer --guest search-audit "ambient electronic mix"

      # Continuation (for pagination / infinite mix)
      swift run api-explorer continuation <token>           # browse endpoint (default)
      swift run api-explorer --guest continuation <token> search # guest filtered search results
      swift run api-explorer continuation <token> next      # next endpoint (for mix queues)

      # Safely inspect a saved response without printing raw token values
      swift run api-explorer analyze-file path/to/response.json

      # Check auth status
      swift run api-explorer auth

        Authentication:
            For authenticated endpoints, sign in to a debug build of Kaset first.
            Packaged debug builds export auth cookies to:
                ~/Library/Containers/com.sertacozercan.Kaset.debug/Data/Library/Application Support/Kaset/cookies.dat
            Unpackaged debug builds (swift run Kaset) export them to:
                ~/Library/Application Support/Kaset/cookies.dat
            Use --guest/--no-auth to validate signed-out behavior without
            reading those cookies.

    """
}
