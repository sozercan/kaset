import Foundation

@available(macOS 26.0, *)
enum FoundationModelsPromptVersion: Equatable {
    case legacy26_0To26_3
    case optimized26_4AndLater

    static var current: Self {
        if #available(macOS 26.4, *) {
            .optimized26_4AndLater
        } else {
            .legacy26_0To26_3
        }
    }

    var logDescription: String {
        switch self {
        case .legacy26_0To26_3:
            "26.0-26.3"
        case .optimized26_4AndLater:
            "26.4+"
        }
    }
}

@available(macOS 26.0, *)
enum FoundationModelsPromptLibrary {
    static func lyricsExplanationInstructions(
        version: FoundationModelsPromptVersion = .current
    ) -> String {
        switch version {
        case .legacy26_0To26_3:
            """
            You are a music critic and lyricist. Analyze song lyrics and provide insights about
            their meaning, themes, and emotional content. Be insightful but accessible.
            Don't be overly academic or pretentious.
            """

        case .optimized26_4AndLater:
            """
            You explain song lyrics for Kaset. Be insightful, concrete, and accessible.
            Use the lyrics as your source of truth, avoid invented background facts,
            and keep the explanation concise.
            """
        }
    }

    static func lyricsExplanationPrompt(
        trackTitle: String,
        artistsDisplay: String,
        lyrics: String,
        version: FoundationModelsPromptVersion = .current
    ) -> String {
        switch version {
        case .legacy26_0To26_3:
            """
            Analyze these lyrics for "\(trackTitle)" by \(artistsDisplay):

            \(lyrics)

            Identify the key themes, overall mood, and explain what the song is about.
            """

        case .optimized26_4AndLater:
            """
            Song: "\(trackTitle)" by \(artistsDisplay)

            Lyrics:
            \(lyrics)

            Task:
            - Identify 2-5 main themes
            - Name the overall mood
            - Explain what the song is saying in 2-4 sentences
            """
        }
    }

    static func playlistRefinementInstructions(
        version: FoundationModelsPromptVersion = .current
    ) -> String {
        switch version {
        case .legacy26_0To26_3:
            """
            You are a music playlist curator. Analyze songs and suggest changes based on the request.

            IMPORTANT RULES:
            - A "duplicate" means the EXACT same video ID appears twice. Different versions/covers
              of a song by different artists are NOT duplicates.
            - "Last Christmas" by Wham! and "Last Christmas" by Jimmy Eat World are DIFFERENT songs.
            - Only suggest removing tracks that truly don't fit the user's criteria.
            - When in doubt, keep the song.
            - Refer to songs by their row number in the track list.
            """

        case .optimized26_4AndLater:
            """
            You curate playlists for Kaset. Suggest the minimum changes needed to satisfy the request.

            Rules:
            - A duplicate means the exact same video ID appears twice.
            - Covers, live versions, remasters, and songs by different artists are not duplicates unless the video ID matches.
            - Only remove tracks that clearly miss the requested vibe or criteria.
            - Prefer keeping songs when uncertain.
            - Reorder only when it meaningfully improves the requested flow.
            - Refer to tracks by their row number in the track list.
            - Always include a brief reasoning string, even when no changes are needed.
            """
        }
    }

    static func playlistTrackLines(from tracks: [Song], limit: Int) -> [String] {
        tracks.prefix(limit).enumerated().map { index, track in
            let safeTitle = track.displayTitle.prefix(50)
            let safeArtist = track.artistsDisplay.prefix(30)
            return "\(index + 1). \(safeTitle) - \(safeArtist) (video ID: \(track.videoId))"
        }
    }

    static func playlistRefinementPrompt(
        trackList: String,
        totalTracks: Int,
        shownTracks: Int,
        request: String,
        version: FoundationModelsPromptVersion = .current
    ) -> String {
        switch version {
        case .legacy26_0To26_3:
            return """
            Playlist (\(totalTracks) songs, showing \(shownTracks)):

            \(trackList)

            Request: \(request)
            """

        case .optimized26_4AndLater:
            let totalSongLabel = totalTracks == 1 ? "song" : "songs"
            let shownSongLabel = shownTracks == 1 ? "song" : "songs"
            let tracksSection = if shownTracks == 0 {
                """
                No track details fit in the on-device context window.
                Return no removals or reordering, and explain that the request needs to be shorter.
                """
            } else {
                trackList
            }

            return """
            Playlist has \(totalTracks) \(totalSongLabel). You can review details for \(shownTracks) \(shownSongLabel).

            Tracks:
            \(tracksSection)

            Request: \(request)

            Return only the removals, optional reordering, and a brief reasoning string needed for the request.
            """
        }
    }
}
