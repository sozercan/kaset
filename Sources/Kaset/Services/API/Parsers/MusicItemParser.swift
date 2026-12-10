import Foundation

enum MusicItemParser {
    static func song(responsive renderer: JSON, fallbackThumbnailURL: URL? = nil) -> Song? {
        guard let videoId = renderer.itemVideoId else { return nil }
        let creditsVideoId = renderer.trackCreditsVideoId
        return Song(
            id: videoId,
            title: renderer.flexTitle ?? "Unknown",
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

    enum BrowseKind {
        case album
        case playlist
        case artist
    }

    static func browseKind(_ browseId: String, pageType: String?) -> BrowseKind? {
        switch pageType {
        case "MUSIC_PAGE_TYPE_ALBUM": return .album
        case "MUSIC_PAGE_TYPE_PLAYLIST": return .playlist
        case let type? where JSON.artistPageTypes.contains(type): return .artist
        default: break
        }
        if browseId.hasPrefix("MPRE") || browseId.hasPrefix("OLAK") {
            return .album
        }
        if ["VL", "PL", "RD"].contains(where: browseId.hasPrefix) {
            return .playlist
        }
        return Artist.isNavigableId(browseId) ? .artist : nil
    }

    static func browseItem(_ endpoint: JSON, title: String, renderer: JSON, artists: [Artist]) -> HomeSectionItem? {
        guard let browseId = endpoint["browseId"].string else { return nil }
        let thumbnailURL = renderer.thumbnailURL
        switch Self.browseKind(browseId, pageType: endpoint.pageType) {
        case .album:
            return .album(Album(id: browseId, title: title, artists: artists, thumbnailURL: thumbnailURL, year: nil, trackCount: nil))
        case .playlist:
            return .playlist(Playlist(
                id: browseId,
                title: title,
                description: nil,
                thumbnailURL: thumbnailURL,
                trackCount: nil,
                author: Self.playlistAuthor(renderer)
            ))
        case .artist:
            return .artist(Artist(id: browseId, name: title, thumbnailURL: thumbnailURL, profileKind: Artist.profileKind(forPageType: endpoint.pageType)))
        case nil:
            return nil
        }
    }

    static func panelRenderer(_ item: JSON) -> JSON {
        let direct = item["playlistPanelVideoRenderer"]
        return direct.exists ? direct : item["playlistPanelVideoWrapperRenderer", "primaryRenderer", "playlistPanelVideoRenderer"]
    }

    static func queueSong(_ item: JSON) -> Song? {
        guard var song = panelSong(panelRenderer(item)) else { return nil }
        song.hasVideo = Self.hasLinkedVideo(item)
        return song
    }

    static func hasLinkedVideo(_ item: JSON) -> Bool {
        item["playlistPanelVideoWrapperRenderer", "counterpart"].array.contains {
            $0["counterpartRenderer", "playlistPanelVideoRenderer", "navigationEndpoint", "watchEndpoint"].watchMusicVideoType?.hasVideoContent == true
        }
    }

    static func panelSong(_ panel: JSON, videoId: String? = nil) -> Song? {
        guard panel.exists, let videoId = videoId ?? panel["videoId"].string else { return nil }
        return Song(
            id: videoId,
            title: panel["title"].firstRunText ?? "Unknown",
            artists: Self.bylineArtists(panel),
            duration: panel["lengthText"].firstRunText.flatMap(ParsingHelpers.parseDuration),
            thumbnailURL: panel["thumbnail", "thumbnails"].array.last?["url"].string
                .flatMap { URL(string: ParsingHelpers.normalizeURL($0)) },
            videoId: videoId,
            likeStatus: SongMetadataParser.likeStatus(panel),
            isExplicit: panel.isExplicit
        )
    }

    static func bylineArtists(_ panel: JSON) -> [Artist] {
        var artists: [Artist] = []
        for run in panel["longBylineText", "runs"].array {
            guard let text = run["text"].string else { continue }
            if text == " • " || text == " · " {
                break
            }
            guard text != " & ", text != ", " else { continue }
            let id = run["navigationEndpoint", "browseEndpoint", "browseId"].string
                ?? ParsingHelpers.stableId(title: "artist", components: text)
            artists.append(Artist(id: id, name: text))
        }
        return artists
    }

    static func subtitleArtists(_ renderer: JSON) -> [Artist] {
        let fields = renderer["subtitle", "runs"].array.split { ["•", "·"].contains($0.trimmedText) }
        let parsed = fields.map { field in
            field.reduce(into: (artists: [Artist](), linked: false)) { result, run in
                guard let name = run.trimmedText, !name.isEmpty, !ParsingHelpers.isArtistSeparator(name) else { return }
                let endpoint = run["navigationEndpoint", "browseEndpoint"]
                if endpoint.exists {
                    guard let artist = endpoint.artist(named: name) else { return }
                    result.artists.append(artist)
                    result.linked = true
                } else if !run["navigationEndpoint"].exists, !ParsingHelpers.isMetadataText(name) {
                    result.artists.append(Artist(id: ParsingHelpers.stableId(title: "artist", components: name), name: name))
                }
            }
        }
        let linked = parsed.filter(\.linked).flatMap(\.artists)
        return linked.isEmpty ? parsed.first { !$0.artists.isEmpty }?.artists ?? [] : linked
    }

    static func flexArtists(_ renderer: JSON) -> [Artist] {
        var artists: [Artist] = []
        var fallbackName: String?
        for run in renderer.flexRuns(1) {
            guard let name = run.trimmedText, !name.isEmpty, !ParsingHelpers.isArtistSeparator(name) else { continue }
            let endpoint = run["navigationEndpoint", "browseEndpoint"]
            if let id = endpoint["browseId"].string, Artist.isNavigableId(id) {
                artists.append(Artist(id: id, name: name, profileKind: Artist.profileKind(forPageType: endpoint.pageType)))
            } else if fallbackName == nil, !run["navigationEndpoint"].exists, !ParsingHelpers.isMetadataText(name) {
                fallbackName = name
            }
        }
        guard artists.isEmpty, let fallbackName else { return artists }
        return [Artist(id: ParsingHelpers.stableId(title: "upload-artist", components: fallbackName), name: fallbackName)]
    }

    static func flexAlbum(_ renderer: JSON) -> Album? {
        let columns = renderer["flexColumns"].array.count
        guard columns > 1 else { return nil }
        for run in (1 ..< min(4, columns)).flatMap(renderer.flexRuns) {
            guard let title = run["text"].string, !title.isEmpty,
                  let id = run["navigationEndpoint", "browseEndpoint", "browseId"].string,
                  id.hasPrefix("MPRE") || id.hasPrefix("OLAK")
            else { continue }
            return Album(id: id, title: title, artists: nil, thumbnailURL: nil, year: nil, trackCount: nil)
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

    static func firstNavigableArtist(_ runs: [JSON]) -> Artist? {
        runs.lazy.compactMap { run -> Artist? in
            guard let name = run.trimmedText, !name.isEmpty, name != "•" else { return nil }
            return run["navigationEndpoint", "browseEndpoint"].artist(named: name)
        }.first
    }

    static func playlistAuthor(_ renderer: JSON) -> Artist? {
        let subtitle = renderer["subtitle", "runs"]
        return Self.playlistAuthor(runs: subtitle.exists ? subtitle.array : renderer.flexRuns(1))
    }

    static func playlistAuthor(runs: [JSON]) -> Artist? {
        if let artist = firstNavigableArtist(runs) {
            return artist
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

    static func playlistAuthor(text: String) -> Artist? {
        ParsingHelpers.normalizedLegacyPlaylistAuthorName(text).map { Artist.inline(name: $0, namespace: "playlist-author") }
    }

    static func facepileArtist(_ renderer: JSON) -> Artist? {
        let stack = renderer["facepile", "avatarStackViewModel"]
        guard let name = stack["text", "content"].string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return nil
        }
        return stack["rendererContext", "commandContext", "onTap", "innertubeCommand", "browseEndpoint"].artist(named: name)
    }

    static func song(_ song: Song, duration: TimeInterval) -> Song {
        Song(
            id: song.id, title: song.title, artists: song.artists, album: song.album, duration: duration,
            thumbnailURL: song.thumbnailURL, videoId: song.videoId, isPlayable: song.isPlayable, hasVideo: song.hasVideo,
            musicVideoType: song.musicVideoType, likeStatus: song.likeStatus, isInLibrary: song.isInLibrary,
            feedbackTokens: song.feedbackTokens, isExplicit: song.isExplicit, playlistSetVideoId: song.playlistSetVideoId,
            audioTrackVideoId: song.audioTrackVideoId
        )
    }
}
