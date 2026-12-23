import Foundation

enum MusicItemParser {
    static func song(responsive renderer: JSON, fallbackThumbnailURL: URL? = nil) -> Song? {
        guard let videoId = renderer.itemVideoId else { return nil }
        let creditsVideoId = renderer.trackCreditsVideoId
        return Song(
            id: videoId,
            title: renderer.flexTitle,
            artists: Self.flexArtists(renderer),
            album: Self.flexAlbum(renderer),
            duration: Self.flexDuration(renderer),
            thumbnailURL: renderer.thumbnailURL ?? fallbackThumbnailURL,
            videoId: videoId,
            isPlayable: renderer.isPlayable,
            musicVideoType: renderer.itemMusicVideoType,
            isExplicit: renderer.isExplicit,
            playlistSetVideoId: renderer.playlistSetVideoId,
            audioTrackVideoId: creditsVideoId == videoId ? nil : creditsVideoId
        )
    }

    static func browseItem(_ endpoint: JSON, title: String?, renderer: JSON, artists: [Credit]) -> HomeSectionItem? {
        guard let title else { return nil }
        let thumbnailURL = renderer.thumbnailURL
        switch endpoint.browseTarget {
        case let .album(id):
            let labels = (renderer["subtitle", "runs"].array + renderer.flexRuns(1)).compactMap(\.trimmedText)
            var album = Album(id: id, title: title, artists: artists, thumbnailURL: thumbnailURL, year: nil, trackCount: nil)
            album.kind = Album.Kind(pageType: endpoint.pageType, labels: labels)
            return .album(album)
        case let .playlist(id):
            return .playlist(Playlist(
                id: id,
                title: title,
                description: nil,
                thumbnailURL: thumbnailURL,
                trackCount: nil,
                author: Self.playlistAuthor(renderer)
            ))
        case let .artist(id), let .profile(id):
            return .artist(Artist(id: id, name: title, thumbnailURL: thumbnailURL, profileKind: Artist.profileKind(forPageType: endpoint.pageType)))
        case .podcastShow, .podcastEpisode, nil:
            return nil
        }
    }

    static func panelRenderer(_ item: JSON) -> JSON {
        let direct = item["playlistPanelVideoRenderer"]
        return direct.exists ? direct : item["playlistPanelVideoWrapperRenderer", "primaryRenderer", "playlistPanelVideoRenderer"]
    }

    static func panelSong(_ panel: JSON, videoId: String? = nil) -> Song? {
        guard panel.exists, let videoId = videoId ?? panel["videoId"].string else { return nil }
        return Song(
            id: videoId,
            title: panel["title"].firstRunText,
            artists: Self.bylineArtists(panel),
            duration: panel["lengthText"].firstRunText.flatMap(ParsingHelpers.parseDuration),
            thumbnailURL: panel["thumbnail", "thumbnails"].array.last?["url"].string
                .flatMap { URL(string: ParsingHelpers.normalizeURL($0)) },
            videoId: videoId,
            likeStatus: SongMetadataParser.likeStatus(panel),
            isExplicit: panel.isExplicit
        )
    }

    static func bylineArtists(_ panel: JSON) -> [Credit] {
        var artists: [Credit] = []
        for run in panel["longBylineText", "runs"].array {
            guard let text = run["text"].string else { continue }
            if text == " • " || text == " · " {
                break
            }
            guard text != " & ", text != ", " else { continue }
            artists.append(run["navigationEndpoint", "browseEndpoint"].credit(named: text) ?? .text(text))
        }
        return artists
    }

    static func subtitleArtists(_ renderer: JSON) -> [Credit] {
        let fields = renderer["subtitle", "runs"].array.split { ["•", "·"].contains($0.trimmedText) }
        let parsed = fields.map { field in
            field.reduce(into: (artists: [Credit](), linked: false)) { result, run in
                guard let name = run.trimmedText, !name.isEmpty, !ParsingHelpers.isArtistSeparator(name) else { return }
                let endpoint = run["navigationEndpoint", "browseEndpoint"]
                if endpoint.exists {
                    guard let artist = endpoint.credit(named: name) else { return }
                    result.artists.append(artist)
                    result.linked = true
                } else if !run["navigationEndpoint"].exists, !ParsingHelpers.isMetadataText(name) {
                    result.artists.append(.text(name))
                }
            }
        }
        let linked = parsed.filter(\.linked).flatMap(\.artists)
        return linked.isEmpty ? parsed.first { !$0.artists.isEmpty }?.artists ?? [] : linked
    }

    static func flexArtists(_ renderer: JSON) -> [Credit] {
        var artists: [Credit] = []
        var fallbackName: String?
        for run in renderer.flexRuns(1) {
            guard let name = run.trimmedText, !name.isEmpty, !ParsingHelpers.isArtistSeparator(name) else { continue }
            if let credit = run["navigationEndpoint", "browseEndpoint"].credit(named: name) {
                artists.append(credit)
            } else if fallbackName == nil, !run["navigationEndpoint"].exists, !ParsingHelpers.isMetadataText(name) {
                fallbackName = name
            }
        }
        guard artists.isEmpty, let fallbackName else { return artists }
        return [.text(fallbackName)]
    }

    static func flexAlbum(_ renderer: JSON) -> Album? {
        let columns = renderer["flexColumns"].array.count
        guard columns > 1 else { return nil }
        for run in (1 ..< min(4, columns)).flatMap(renderer.flexRuns) {
            guard let title = run["text"].string, !title.isEmpty,
                  let id = run["navigationEndpoint", "browseEndpoint"].browseTarget?.album
            else { continue }
            return Album(id: id, title: title, artists: [], thumbnailURL: nil, year: nil, trackCount: nil)
        }
        return nil
    }

    static func flexDuration(_ renderer: JSON) -> TimeInterval? {
        if let fixed = renderer["fixedColumns"].array.lazy.compactMap({
            $0["musicResponsiveListItemFixedColumnRenderer", "text"].firstRunText
        }).first {
            return ParsingHelpers.parseDuration(fixed)
        }
        let flexDuration = renderer["flexColumns"].array.indices.reversed().lazy
            .flatMap { renderer.flexRuns($0).reversed() }
            .filter { !$0["navigationEndpoint"].exists }
            .compactMap { $0["text"].string.flatMap(ParsingHelpers.parseDuration) }
            .first
        let label = renderer["overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer",
                             "accessibilityPlayData", "accessibilityData", "label"].string
        return flexDuration ?? label.flatMap(ParsingHelpers.accessibilityDuration)
    }

    static func firstLinkedCredit(_ runs: [JSON]) -> Credit? {
        runs.lazy.compactMap { run -> Credit? in
            guard let name = run.trimmedText, !name.isEmpty, name != "•" else { return nil }
            return run["navigationEndpoint", "browseEndpoint"].credit(named: name)
        }.first
    }

    static func playlistAuthor(_ renderer: JSON) -> Credit? {
        let subtitle = renderer["subtitle", "runs"]
        return Self.playlistAuthor(runs: subtitle.exists ? subtitle.array : renderer.flexRuns(1))
    }

    static func playlistAuthor(runs: [JSON]) -> Credit? {
        if let credit = firstLinkedCredit(runs) {
            return credit
        }
        let isSeparator: (JSON) -> Bool = { ["•", "·"].contains($0.trimmedText) }
        guard runs.contains(where: isSeparator) else {
            return Self.playlistAuthor(text: runs.compactMap { $0["text"].string }.joined())
        }
        return runs.split(whereSeparator: isSeparator).lazy
            .map { $0.compactMap { $0["text"].string }.joined() }
            .compactMap(Self.playlistAuthor(text:))
            .first
    }

    static func playlistAuthor(text: String) -> Credit? {
        ParsingHelpers.normalizedLegacyPlaylistAuthorName(text).map(Credit.text)
    }

    static func facepileCredit(_ renderer: JSON) -> Credit? {
        let stack = renderer["facepile", "avatarStackViewModel"]
        guard let name = stack["text", "content"].string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return nil
        }
        return stack["rendererContext", "commandContext", "onTap", "innertubeCommand", "browseEndpoint"].credit(named: name) ?? .text(name)
    }

    static func song(_ song: Song, duration: TimeInterval) -> Song {
        Song(
            id: song.id, title: song.title, artists: song.artists, album: song.album, duration: duration,
            thumbnailURL: song.thumbnailURL, videoId: song.videoId, isPlayable: song.isPlayable, videoAvailability: song.videoAvailability,
            musicVideoType: song.musicVideoType, likeStatus: song.likeStatus, libraryMembership: song.libraryMembership,
            feedbackTokens: song.feedbackTokens, isExplicit: song.isExplicit, playlistSetVideoId: song.playlistSetVideoId,
            audioTrackVideoId: song.audioTrackVideoId, videoCounterpartId: song.videoCounterpartId
        )
    }
}
