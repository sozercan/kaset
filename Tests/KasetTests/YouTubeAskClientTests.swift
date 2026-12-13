import Foundation
import Testing
@testable import Kaset

@Suite("YouTube Ask client", .serialized, .tags(.api))
@MainActor
struct YouTubeAskClientTests {
    @Test("Watch page reuses one authenticated next request and exposes strict direct chips")
    func watchPageReusesNextRequest() async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.eligibleNext)])
        let client = harness.client
        let requests = harness.requests
        let page = try await client.getWatchPage(videoId: "fixture-video")
        let bootstrap = try #require(page.askBootstrap)
        let conversation = try await client.loadAskConversation(from: bootstrap)

        let request = try #require(requests.values.first)
        let body = try YouTubeAskFixtures.body(requests, at: 0)
        #expect(requests.values.count == 1)
        #expect(request.url?.path == "/youtubei/v1/next")
        #expect(request.url?.query?.contains("key=") != true)
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("SAPISIDHASH ") == true)
        #expect(body["videoId"].string == "fixture-video")
        #expect(body["context", "client", "visitorData"].exists == false)
        #expect(conversation.messages.isEmpty)
        #expect(conversation.suggestions.map(\.text) == ["Explain the main idea", "Résumer les points clés"])
    }

    @Test("Ask domain state is redacted from descriptions and reflection")
    func askStateIsRedacted() async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.eligibleNext)])
        let client = harness.client
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)
        let conversation = try await client.loadAskConversation(from: bootstrap)
        let binding = YouTubeAskAccountBinding(scopeID: "fixture-primary-scope")

        for value in [bootstrap as Any, conversation, binding] {
            #expect(String(describing: value).hasPrefix("<redacted"))
            #expect(String(reflecting: value).hasPrefix("<redacted"))
            #expect(Mirror(reflecting: value).children.isEmpty)
        }
    }

    @Test("Panel materialization posts only continuation and context, once per bootstrap")
    func materializationRequestShape() async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.panelOnlyNext), .data(YouTubeAskFixtures.initialPanel)])
        let client = harness.client
        let requests = harness.requests
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)
        let conversation = try await client.loadAskConversation(from: bootstrap)

        let request = try #require(requests.values.last)
        let body = try YouTubeAskFixtures.body(requests, at: 1)
        #expect(request.url?.path == "/youtubei/v1/get_panel")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(Set(body.object.keys) == ["context", "continuation"])
        #expect(body["continuation"].string == "fixture-panel-continuation")
        #expect(conversation.suggestions.map(\.text) == ["Ask a follow-up"])
        await #expect(throws: CancellationError.self) { try await client.loadAskConversation(from: bootstrap) }
        #expect(requests.values.count == 2)
    }

    @Test("A chip consumes its revision: siblings and mismatched turns are rejected")
    func chipsConsumeRevisionOnce() async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.eligibleNext), .data(YouTubeAskFixtures.conversation)])
        let client = harness.client
        let requests = harness.requests
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)
        let conversation = try await client.loadAskConversation(from: bootstrap)
        let first = try #require(conversation.suggestions.first?.id)
        let second = try #require(conversation.suggestions.last?.id)
        let firstTurn = try #require(conversation.appendingUserTurn(for: first))
        let secondTurn = try #require(conversation.appendingUserTurn(for: second))

        await #expect(throws: CancellationError.self) { try await client.continueAskConversation(firstTurn, selecting: second) }
        let continued = try await client.continueAskConversation(firstTurn, selecting: first)
        await #expect(throws: CancellationError.self) { try await client.continueAskConversation(secondTurn, selecting: second) }

        let body = try YouTubeAskFixtures.body(requests, at: 1)
        #expect(requests.values.count == 2)
        #expect(Set(body.object.keys) == ["context", "continuation", "formData"])
        #expect(body["formData", "inputComposerFormData", "clientMessageId"].string?.hasPrefix("youchat-") == true)
        #expect(continued.revision == conversation.revision + 1)
        #expect(continued.messages.map(\.role) == [.user, .assistant])
        #expect(continued.suggestions.map(\.text) == ["Continue"])
    }

    @Test("Message IDs are monotonic even when the clock stalls")
    func messageIDsAreMonotonic() {
        let webKitManager = WebKitManager.makeTestInstance()
        let api = YouTubeAPISession(
            authService: AuthService(webKitManager: webKitManager), webKitManager: webKitManager, session: .shared, cache: APICache()
        )
        let ask = YouTubeAskClient(api: api, isEnabled: true, now: { 1000 })
        #expect([ask.nextMessageID(), ask.nextMessageID(), ask.nextMessageID()] == ["youchat-1000", "youchat-1001", "youchat-1002"])
    }

    @Test("Truncated answers keep their truncation flag")
    func truncationIsPreserved() async throws {
        let payload: JSON = ["onResponseReceivedCommands": [["appendContinuationItemsAction": ["continuationItems": [
            ["youChatTextMessageViewModel": ["text": ["content": .string(String(repeating: "A", count: 16001))]]],
            ["youChatItemViewModel": ["chipsData": ["chipData": [["text": ["simpleText": "Continue"], "continuation": "fixture-next-chip"]]]]],
        ]]]]]
        let long = try payload.data()
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.panelOnlyNext), .data(long)])
        let client = harness.client
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)
        let message = try #require(try await client.loadAskConversation(from: bootstrap).messages.first)

        #expect(message.text.count == 16000)
        #expect(message.wasTruncated)
        #expect(YouTubeAskMarkdown.plainText(from: "**Bounded**", wasTruncated: true) == "Bounded…")
    }

    @Test("Panel failures map to typed errors without retry", arguments: [
        (YouTubeAskFixtures.Reply.status(429), YouTubeAskClientError.rateLimited),
        (YouTubeAskFixtures.Reply.data(Data("{}".utf8)), YouTubeAskClientError.invalidResponse),
        (YouTubeAskFixtures.Reply.failure, YouTubeAskClientError.unavailable),
        (YouTubeAskFixtures.Reply.oversized, YouTubeAskClientError.responseTooLarge),
    ])
    func panelFailureMapping(reply: YouTubeAskFixtures.Reply, expected: YouTubeAskClientError) async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.panelOnlyNext), reply])
        let client = harness.client
        let requests = harness.requests
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)

        await #expect(throws: expected) { try await client.loadAskConversation(from: bootstrap) }
        #expect(requests.values.count == 2)
    }

    @Test("Panel 401 and 403 expire the session and throw authExpired", arguments: [401, 403])
    func authenticationFailure(statusCode: Int) async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.panelOnlyNext), .status(statusCode)])
        let client = harness.client
        let authService = harness.authService
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)

        let error = await #expect(throws: YTMusicError.self) { try await client.loadAskConversation(from: bootstrap) }
        #expect(error?.errorDescription == YTMusicError.authExpired.errorDescription)
        #expect(!authService.hasPersonalAccount)
    }

    @Test("Reset and signed-out sessions reject old Ask state before sending")
    func staleSessionStateIsRejected() async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.eligibleNext)])
        let client = harness.client
        let authService = harness.authService
        let requests = harness.requests
        let bootstrap = try #require(try await client.getWatchPage(videoId: "fixture-video").askBootstrap)
        let conversation = try await client.loadAskConversation(from: bootstrap)
        let id = try #require(conversation.suggestions.first?.id)
        let pending = try #require(conversation.appendingUserTurn(for: id))

        client.resetSessionStateForAccountSwitch()
        await #expect(throws: CancellationError.self) { try await client.loadAskConversation(from: bootstrap) }
        await #expect(throws: CancellationError.self) { try await client.continueAskConversation(pending, selecting: id) }
        authService.sessionExpired()
        await #expect(throws: YouTubeAskClientError.authenticationRequired) { try await client.loadAskConversation(from: bootstrap) }
        #expect(requests.values.count == 1)
    }

    @Test("Ask is omitted when disabled or when the account scope is unresolved", arguments: [false, true])
    func omittedWithoutOptInOrScope(enabled: Bool) async throws {
        let harness = try await YouTubeAskFixtures.client([.data(YouTubeAskFixtures.eligibleNext)], enabled: enabled)
        let client = harness.client
        client.askAccountBindingProvider = enabled ? nil : client.askAccountBindingProvider
        #expect(try await client.getWatchPage(videoId: "fixture-video").askBootstrap == nil)
    }

    @Test("Redirects are only followed within the original origin")
    func redirectGuard() async throws {
        let guardian = YouTubeAskRedirectGuard()
        let origin = try #require(URL(string: "https://www.youtube.com/youtubei/v1/get_panel"))
        let task = URLSession.shared.dataTask(with: origin)
        let response = try #require(HTTPURLResponse(url: origin, statusCode: 302, httpVersion: nil, headerFields: nil))
        for (target, allowed) in [("https://www.youtube.com/other", true), ("https://example.invalid/x", false), ("http://www.youtube.com/x", false)] {
            let request = try URLRequest(url: #require(URL(string: target)))
            let result = await guardian.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: request)
            #expect((result != nil) == allowed)
        }
        task.cancel()
    }

    @Test("Production app explicitly enables Ask")
    nonisolated func productionAppEnablesAsk() throws {
        let path = #filePath.replacingOccurrences(of: "Tests/KasetTests/YouTubeAskClientTests.swift", with: "Sources/Kaset/AppServices.swift")
        #expect(try String(contentsOfFile: path, encoding: .utf8).contains("askFeatureEnabled: true"))
    }
}
