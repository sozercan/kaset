import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor
struct CommandExecutorTests {
    @Test("Controls drive the player and searches open the search view")
    func controls() async {
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player)

        let skipped = await executor.execute(.control(.skip), reservation: player.reserveMusicPlaybackIntent())
        let cleared = await executor.execute(.control(.clearQueue), reservation: player.reserveMusicPlaybackIntent())
        let opened = await executor.execute(.search("90s rock"), reservation: player.reserveMusicPlaybackIntent())

        #expect(skipped == .done("Skipped"))
        #expect(cleared == .done("Queue cleared"))
        #expect(opened == .openSearch("90s rock"))
        #expect(player.nextCallCount == 1)
        #expect(player.clearQueueCallCount == 1)
    }

    @Test("Queue summaries describe the current position")
    func queueSummary() {
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player)
        #expect(executor.queueSummary() == "Your queue is empty.")

        player.queue = Self.queue
        player.currentIndex = 2
        player.currentTrack = player.queue[2]
        player.state = .playing
        #expect(executor.queueSummary() == "Now playing \"Night Drive\" by Chromatics. That's the end of your queue.")

        player.currentIndex = 0
        player.currentTrack = player.queue[0]
        player.state = .paused
        #expect(executor.queueSummary() == "Currently on \"Dreams\" by Fleetwood Mac. Up next: \"Pink + White\" by Frank Ocean, \"Night Drive\" by Chromatics.")
    }

    @Test("Search results play with the resolved description")
    func playSearch() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        client.songsSearchResponse = SearchResponse(items: Self.queue.map(SearchResultItem.song))

        let outcome = await CommandExecutor(client: client, playerService: player)
            .execute(.play(Self.query("90s rock hits", "rock from the 1990s")), reservation: player.reserveMusicPlaybackIntent())

        #expect(outcome == .done("Playing rock from the 1990s"))
        #expect(client.searchQueries == ["90s rock hits"])
        #expect(player.queue.map(\.videoId) == ["song-1", "song-2", "song-3"])
    }

    @Test("Empty curated content falls back to search, and empty search reports failure")
    func curatedFallsBackToSearch() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        client.moodsAndGenresResponse = Self.landing(Self.category("Jazz", params: "jazz-params"))
        let intent = MusicIntent.queue(Self.query("jazz songs", "jazz", source: .moodsAndGenres(terms: ["jazz"])))
        let executor = CommandExecutor(client: client, playerService: player)

        let empty = await executor.execute(intent, reservation: player.reserveMusicPlaybackIntent())
        client.songsSearchResponse = SearchResponse(items: [.song(Self.song("Fallback", "fallback"))])
        let found = await executor.execute(intent, reservation: player.reserveMusicPlaybackIntent())

        #expect(empty == .failed("No songs found for \"jazz songs\""))
        #expect(found == .done("Playing jazz"))
        #expect(client.searchQueries == ["jazz songs", "jazz songs"])
        #expect(player.queue.map(\.videoId) == ["fallback"])
    }

    @Test("Queue additions append curated songs to an existing queue")
    func queueAppends() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        player.queue = [Self.song("Existing", "existing")]
        client.moodsAndGenresResponse = Self.landing(Self.category("Jazz", params: "jazz-params"))
        client.moodCategoryResponse = Self.landing(.song(Self.song("Take Five", "take-five")))

        let outcome = await CommandExecutor(client: client, playerService: player).execute(
            .queue(Self.query("jazz songs", "jazz", source: .moodsAndGenres(terms: ["jazz"]))),
            reservation: player.reserveMusicPlaybackIntent()
        )

        #expect(outcome == .done("Added jazz to queue"))
        #expect(player.queue.map(\.videoId) == ["existing", "take-five"])
        #expect(client.searchQueries.isEmpty)
    }

    @Test("Charts requests use the first substantial chart section")
    func charts() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        let songs = (1 ... 6).map { Self.song("Hit \($0)", "hit-\($0)") }
        client.sectionResponses[.charts] = Page(items: [
            HomeSection(id: "short", title: "Short", items: [.song(Self.song("Lone", "lone"))]),
            HomeSection(id: "top", title: "Top songs", items: songs.map(HomeSectionItem.song)),
        ])

        let outcome = await CommandExecutor(client: client, playerService: player)
            .execute(.play(Self.query("top hits", "hits", source: .charts)), reservation: player.reserveMusicPlaybackIntent())

        #expect(outcome == .done("Playing top songs"))
        #expect(player.queue.map(\.videoId) == songs.map(\.videoId))
    }

    @Test("Shuffling my likes plays the liked songs instead of toggling shuffle")
    func shuffleLikes() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        client.playlists.playlistDetails["LM"] = TrackCollectionDetail(collection: .playlist(LikedMusicPlaylist.playlist), entries: Self.queue.map { PlaylistEntry($0) })
        let executor = CommandExecutor(client: client, playerService: player)
        for command in ["Shuffle my likes", "shuffle my library", "shuffle liked songs"] {
            #expect(CommandIntentParser.localIntent(for: command) == .shuffleLikedSongs)
            #expect(CommandIntentParser.fallbackIntent(for: command) == .shuffleLikedSongs)
        }

        let outcome = await executor.execute(.shuffleLikedSongs, reservation: player.reserveMusicPlaybackIntent())

        #expect(outcome == .done(String(localized: "Shuffling your liked songs")))
        #expect(Set(player.queue.map(\.videoId)) == ["song-1", "song-2", "song-3"])
        #expect(!player.shuffleEnabled)
    }

    @Test("Shuffling my likes includes the songs beyond the first page")
    func shuffleAllLikes() async {
        let client = MockYTMusicClient()
        let player = MockPlayerService()
        client.playlists.playlistDetails["LM"] = TrackCollectionDetail(collection: .playlist(LikedMusicPlaylist.playlist), entries: Self.queue.map { PlaylistEntry($0) })
        client.playlists.playlistContinuationTracks["LM"] = [[Self.song("Four", "song-4"), Self.queue[0]], [Self.song("Five", "song-5")]]

        _ = await CommandExecutor(client: client, playerService: player).execute(.shuffleLikedSongs, reservation: player.reserveMusicPlaybackIntent())

        #expect(player.queue.map(\.videoId).sorted() == ["song-1", "song-2", "song-3", "song-4", "song-5"])
        #expect(client.playlists.getPlaylistContinuationRequiresAuthFlags == [true, true])
    }

    @Test("Favorites are not liked songs", arguments: ["shuffle my favorites", "shuffle my favourites"])
    func favoritesAreNotLikes(command: String) {
        #expect(CommandIntentParser.fallbackIntent(for: command) == .control(.toggleShuffle))
    }

    @Test("A cancelled command cannot claim or exercise playback ownership")
    func cancelledCommandCannotClaimPlayback() async {
        let player = MockPlayerService()
        let executor = CommandExecutor(client: MockYTMusicClient(), playerService: player)
        let reservation = player.reserveMusicPlaybackIntent()
        let gate = AsyncGate()
        let task = Task { @MainActor in
            await gate.wait()
            return await executor.execute(.control(.skip), reservation: reservation)
        }
        task.cancel()
        await gate.open()

        #expect(await task.value == .ignored)
        #expect(player.nextCallCount == 0)
        #expect(player.claimMusicPlaybackIntent(reservation) != nil)
    }

    @Test("A delayed search cannot resurrect playback after stop")
    func delayedSearchCannotResurrectPlayback() async {
        let player = PlayerService()
        let client = MockYTMusicClient()
        let gates = Self.blockSongSearch(client)
        let reservation = player.reserveMusicPlaybackIntent()

        let task = Task { @MainActor in
            await CommandExecutor(client: client, playerService: player).execute(.play(Self.query("stale", "")), reservation: reservation)
        }
        await gates.started.wait()
        await player.stop()
        await gates.release.open()

        #expect(await task.value == .ignored)
        #expect(player.state == .idle)
        #expect(player.queue.isEmpty)
    }

    @Test("A queue command cannot touch a replacement queue", arguments: [false, true])
    func queueCommandCannotTouchReplacement(replaceDuringSearch: Bool) async throws {
        let suiteName = "CommandExecutorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let player = PlayerService()
        player.queuePersistenceDefaults = defaults
        let client = MockYTMusicClient()
        let replacement = Self.song("Replacement", "replacement")
        await player.playQueue([Self.song("Initial", "initial")], startingAt: 0)
        let reservation = player.reserveMusicPlaybackIntent()
        let gates = Self.blockSongSearch(client)
        if !replaceDuringSearch {
            await player.playQueue([replacement], startingAt: 0)
            await gates.release.open()
        }

        let task = Task { @MainActor in
            await CommandExecutor(client: client, playerService: player).execute(.queue(Self.query("stale", "")), reservation: reservation)
        }
        if replaceDuringSearch {
            await gates.started.wait()
            await player.playQueue([replacement], startingAt: 0)
            await gates.release.open()
        }

        #expect(await task.value == .ignored)
        #expect(player.queue == [replacement])
        #expect(client.searchQueries.count == (replaceDuringSearch ? 1 : 0))
    }

    @Test("Category songs are used directly and deduplicated")
    func categoryDirectSongs() async {
        let client = MockYTMusicClient()
        client.moodsAndGenresResponse = Self.landing(Self.category("Chill", params: "chill-params"), Self.category("Jazz", params: "jazz-params"))
        client.moodCategoryResponse = Self.landing(.song(Self.song("Take Five", "take-five")), .song(Self.song("Take Five", "take-five")))

        let songs = await CuratedSongFinder(client: client).moodsAndGenres(matching: ["jazz"])

        #expect(songs.map(\.videoId) == ["take-five"])
        #expect(client.moodCategoryParams == ["jazz-params"])
        #expect(client.getPlaylistIds.isEmpty)
    }

    @Test("Nested categories resolve playlists without revisiting an endpoint")
    func nestedCategories() async {
        let client = MockYTMusicClient()
        let playlist = Self.playlist(id: "VLRDCLAK5uy_chilled", title: "Chilled")
        let outer = Self.category("Chill", params: "outer")
        client.moodsAndGenresResponse = Self.landing(outer)
        client.moodCategoryResponses["outer"] = Self.landing(outer, .playlist(playlist))
        client.playlistDetails[playlist.id] = TrackCollectionDetail(playlist: playlist, tracks: [Self.song("Soft Focus", "soft-focus")])

        let songs = await CuratedSongFinder(client: client).moodsAndGenres(matching: ["chill"])

        #expect(songs.map(\.videoId) == ["soft-focus"])
        #expect(client.moodCategoryParams == ["outer"])
        #expect(client.getPlaylistIds == [playlist.id])
    }

    @Test("Exact category titles win over partial matches, and punctuation-only terms match nothing")
    func exactMatchesWin() async {
        let client = MockYTMusicClient()
        client.moodsAndGenresResponse = Self.landing(Self.category("K-Pop", params: "kpop-params"), Self.category("Pop", params: "pop-params"))
        client.moodCategoryResponse = Self.landing(.song(Self.song("Pop", "pop")))
        let finder = CuratedSongFinder(client: client)

        let pop = await finder.moodsAndGenres(matching: ["pop"])
        let none = await finder.moodsAndGenres(matching: ["&"])

        #expect(pop.map(\.videoId) == ["pop"])
        #expect(none.isEmpty)
        #expect(client.moodCategoryParams == ["pop-params"])
    }

    @Test("A curated fetch failure stops traversal instead of fanning out")
    func curatedFailureStops() async {
        let client = MockYTMusicClient()
        client.moodsAndGenresResponse = Self.landing(Self.category("Chill", params: "first"), Self.category("Chill", params: "second"))
        client.moodCategoryError = YTMusicError.networkError(underlying: URLError(.notConnectedToInternet))

        let songs = await CuratedSongFinder(client: client).moodsAndGenres(matching: ["chill"])

        #expect(songs.isEmpty)
        #expect(client.moodCategoryParams == ["first"])
    }

    private static let queue = [
        Self.song("Dreams", "song-1", artist: "Fleetwood Mac"),
        Self.song("Pink + White", "song-2", artist: "Frank Ocean"),
        Self.song("Night Drive", "song-3", artist: "Chromatics"),
    ]

    private static func query(_ text: String, _ description: String, source: MusicIntent.Source = .search) -> MusicIntent.Query {
        MusicIntent.Query(text: text, description: description, source: source)
    }

    private static func blockSongSearch(_ client: MockYTMusicClient) -> (started: AsyncGate, release: AsyncGate) {
        let started = AsyncGate()
        let release = AsyncGate()
        client.songsSearchResponse = SearchResponse(items: [.song(Self.song("Stale", "stale"))])
        client.beforeSearchReturn = { _, endpoint in
            guard endpoint == .songs else { return }
            await started.open()
            await release.wait()
        }
        return (started, release)
    }

    private static func landing(_ items: HomeSectionItem...) -> HomeResponse {
        HomeResponse(sections: [HomeSection(id: "section", title: "Moods & Genres", items: items)])
    }

    private static func category(_ title: String, params: String) -> HomeSectionItem {
        .link(BrowseLink(title: title, endpoint: BrowseEndpoint(browseId: "FEmusic_moods_and_genres_category", params: params)))
    }

    private static func playlist(id: PlaylistID, title: String) -> Playlist {
        Playlist(id: id, title: title, description: nil, thumbnailURL: nil, trackCount: nil)
    }

    private static func song(_ title: String, _ videoId: String, artist: String = "Artist") -> Song {
        Song(id: videoId, title: title, artists: [.text(artist)], videoId: videoId)
    }
}
