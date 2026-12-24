import Foundation
import Synchronization
import Testing
@testable import Kaset

private let unselected = [ChannelSelection.unresolved, .failed]

@Suite("Writes need a selected channel", .serialized, .tags(.service))
@MainActor
struct PrincipalWriteTests {
    private static let musicWrites: [(any YTMusicClientProtocol) async throws -> Void] = [
        { try await $0.rateSong(videoId: "song", rating: .like) },
        { try await $0.editSongLibraryStatus(feedbackTokens: ["mock-add"]) },
        { try await $0.subscribeToPlaylist(playlistId: "VLPL") },
        { try await $0.unsubscribeFromPlaylist(playlistId: "VLPL") },
        { try await $0.deletePlaylist(playlistId: "VLPL") },
        { try await $0.addSongToPlaylist(videoId: "song", playlistId: "VLPL") },
        { try await $0.removeSongFromPlaylist(videoId: "song", setVideoId: "entry", playlistId: "VLPL") },
        { _ = try await $0.createPlaylist(title: "New", description: nil, privacyStatus: .private, videoIds: []) },
        { try await $0.subscribeToArtist(channelId: "UCartist") },
        { try await $0.unsubscribeFromArtist(channelId: "UCartist") },
        { try await $0.subscribeToPodcast(showId: "MPSPPLshow") },
        { try await $0.unsubscribeFromPodcast(showId: "MPSPPLshow") },
    ]

    private static let videoWrites: [(any YouTubeClientProtocol) async throws -> Void] = [
        { try await $0.rateVideo(videoId: "video", rating: .like) },
        { try await $0.setSubscribed(true, channelId: "UCchannel") },
        { try await $0.setWatchLater(true, videoId: "video") },
        { try await $0.sendFeedback(token: "mock-token") },
        { try await $0.postComment(text: "Text", createCommentParams: "mock-params") },
        { try await $0.postCommentReply(text: "Text", createReplyParams: "mock-params") },
        { try await $0.performCommentAction("mock-action") },
        { try await $0.removeSearchHistoryEntry(query: "query") },
    ]

    private static func videoClient(_ session: URLSession) async throws -> (YouTubeClient, AuthService) {
        let webKitManager = WebKitManager.makeTestInstance()
        let cookie = try #require(HTTPCookie(properties: [.name: "SAPISID", .value: "test-cookie", .domain: ".youtube.com", .path: "/"]))
        await webKitManager.dataStore.httpCookieStore.setCookie(cookie)
        let auth = AuthService(webKitManager: webKitManager)
        auth.signIn(sapisid: "test-cookie")
        return (YouTubeClient(authService: auth, webKitManager: webKitManager, session: session, cache: APICache()), auth)
    }

    @Test("YouTube Music sends no write until the channel is known", arguments: unselected)
    func musicWritesAreRefused(selection: ChannelSelection) async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        client.transport.authService.publish(selection)
        for write in Self.musicWrites {
            let error = await #expect(throws: YTMusicError.self) { try await write(client) }
            guard case .accountUnresolved = error else {
                Issue.record("Unexpected error")
                continue
            }
        }
        #expect(server.requests.isEmpty)
        #expect(client.transport.authService.hasPersonalAccount)

        client.transport.authService.publish(.selected(.brand("111"), .reported))
        try await client.rateSong(videoId: "song", rating: .like)
        #expect(server.requests.map(\.endpoint) == ["like/like"])
        #expect(server.requests.first?.body["context", "user", "onBehalfOfUser"].string == "111")
    }

    @Test("YouTube sends no write until the channel is known", arguments: unselected)
    func videoWritesAreRefused(selection: ChannelSelection) async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let (client, auth) = try await Self.videoClient(server.session)
        auth.publish(selection)
        for write in Self.videoWrites {
            await #expect(throws: (any Error).self) { try await write(client) }
        }
        #expect(server.requests.isEmpty)
        #expect(auth.hasPersonalAccount)

        auth.publish(.selected(.brand("111"), .reported))
        try await client.rateVideo(videoId: "video", rating: .like)
        #expect(server.requests.map(\.endpoint) == ["like/like"])
        #expect(server.requests.first?.body["context", "user", "onBehalfOfUser"].string == "111")
    }

    @Test("A write that outlives its channel reports cancellation instead of success")
    func writeAcrossChannels() async throws {
        let onRequest = Mutex<(@Sendable () -> Void)?>(nil)
        let server = InnerTubeServer { _ in
            onRequest.withLock { $0?() }
            return (200, [:])
        }
        let music = try await server.client(authenticated: true)
        let (video, videoAuth) = try await Self.videoClient(server.session)
        for auth in [music.transport.authService, videoAuth] {
            onRequest.withLock { $0 = { Task { @MainActor in auth.publish(.selected(.brand("222"), .verified)) } } }
            await #expect(throws: CancellationError.self) {
                if auth === videoAuth {
                    try await video.rateVideo(videoId: "video", rating: .like)
                } else {
                    try await music.rateSong(videoId: "song", rating: .like)
                }
            }
        }
        #expect(server.requests.count == 2)
    }

    @Test("Reads made before the channel is known are not served to the primary channel", arguments: unselected)
    func readsStayApart(selection: ChannelSelection) async throws {
        let server = InnerTubeServer { _ in (200, [:]) }
        let client = try await server.client(authenticated: true)
        let auth = client.transport.authService
        auth.publish(selection)
        for _ in 0 ..< 2 {
            _ = try await client.transport.request("browse", ["browseId": "FEmusic_home"], ttl: 60)
        }
        #expect(server.requests.count == 1)
        auth.publish(.selected(.primary, .reported))
        _ = try await client.transport.request("browse", ["browseId": "FEmusic_home"], ttl: 60)
        #expect(server.requests.count == 2)
    }

    @Test("The current track cannot be changed until the channel is known", arguments: unselected)
    func currentTrackIsReadOnly(selection: ChannelSelection) async {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let auth = AuthService(webKitManager: MockWebKitManager())
        auth.signIn()
        harness.player.setAuthService(auth)
        await harness.player.playQueue(PlayerHarness.songs("a"), startingAt: 0)
        #expect(auth.canWrite && harness.player.library.canPerformAccountMutation)
        auth.publish(selection)
        #expect(!auth.canWrite && !harness.player.library.canPerformAccountMutation)
        #expect(auth.principal != .nobody)
    }

    @Test("Removing a search is not sent once the channel has changed")
    func searchRemovalAcrossChannels() async throws {
        let server = InnerTubeServer { _ in (200, ["PSUGGEST_TOKEN": "mock-token"]) }
        let (client, auth) = try await Self.videoClient(server.session)
        auth.publish(.selected(.primary, .reported))
        try await client.removeSearchHistoryEntry(query: "first")
        let sent = server.requests.count
        let removal = Task { try await client.removeSearchHistoryEntry(query: "second") }
        await Task.yield()
        auth.publish(.selected(.brand("222"), .verified))
        await #expect(throws: CancellationError.self) { try await removal.value }
        #expect(server.requests.count == sent)
        #expect(server.requests.last?.query["delq"] == "first")
    }
}
