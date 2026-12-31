import Foundation
import Testing
@testable import Kaset

@Suite("YouTube watch document", .tags(.service))
struct YouTubeWatchDocumentTests {
    private let document = YouTubeWatchDocument(videoId: "abc", pendingSeek: nil, token: 7)

    @Test("The watch URL carries the token in its query and fragment")
    func urlCarriesToken() throws {
        let url = try #require(self.document.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.host == "www.youtube.com")
        #expect(components.queryItems?.contains(URLQueryItem(name: "v", value: "abc")) == true)
        #expect(WebPlaybackDocumentGeneration.generation(from: url) == 7)
        #expect(components.fragment == "\(WebPlaybackDocumentGeneration.urlQueryKey)=7")
    }

    @Test("Navigation policy allows its own document and cancels foreign, stale, or finished navigations")
    func navigationPolicy() throws {
        let own = try #require(self.document.url)
        let unbound = try #require(URL(string: "https://www.youtube.com/watch?v=abc"))
        let foreign = try #require(URL(string: "https://example.com/watch?v=abc"))
        let stale = try #require(URL(string: "https://www.youtube.com/watch?v=abc&\(WebPlaybackDocumentGeneration.urlQueryKey)=8"))

        #expect(self.document.policy(for: URLRequest(url: own), currentURL: nil) == .allow)
        #expect(self.document.policy(for: URLRequest(url: foreign), currentURL: nil) == .cancel)
        #expect(self.document.policy(for: URLRequest(url: stale), currentURL: nil) == .cancel)
        #expect(self.document.policy(for: URLRequest(url: unbound), currentURL: own) == .cancel)

        var finished = self.document
        finished.stage = .finished
        #expect(finished.policy(for: URLRequest(url: own), currentURL: nil) == .cancel)
    }

    @Test("Only a validated, committed watch response accepts bridge messages for its token")
    func validationAndCommit() throws {
        var document = self.document
        let own = try #require(document.url)
        let otherVideo = try #require(URL(string: "https://www.youtube.com/watch?v=xyz&\(WebPlaybackDocumentGeneration.urlQueryKey)=7"))

        let rejectsError = document.validate(Self.response(own, status: 404))
        let rejectsOtherVideo = document.validate(Self.response(otherVideo, status: 200))
        #expect(!rejectsError && !rejectsOtherVideo)
        #expect(!document.accepts(messageToken: 7))

        let acceptsOwn = document.validate(Self.response(own, status: 200))
        #expect(acceptsOwn)
        #expect(document.stage == .validated)
        document.commit(url: own)
        #expect(document.isCommitted)
        #expect(document.accepts(messageToken: 7))
        #expect(!document.accepts(messageToken: 8))
        #expect(!document.accepts(messageToken: nil))
    }

    @Test("A consent interstitial commits as an intermediary that rebinds and adopts the follow-up navigation")
    func intermediaryCommit() throws {
        var document = self.document
        let consent = try #require(URL(string: "https://consent.youtube.com/m?continue=watch"))
        let watch = try #require(URL(string: "https://www.youtube.com/watch?v=abc"))

        document.commit(url: consent)

        #expect(document.stage == .intermediary)
        #expect(!document.isCommitted)
        #expect(document.adopts(url: watch))
        #expect(!self.document.adopts(url: watch))
        guard case let .rebind(request) = document.policy(for: URLRequest(url: watch), currentURL: consent) else {
            Issue.record("The follow-up watch request was not rebound to the document token")
            return
        }
        #expect(WebPlaybackDocumentGeneration.generation(from: request.url) == 7)
    }

    @Test("Google sign-in completion hosts stay in the watch navigation and lookalikes do not")
    func signInCompletionHosts() throws {
        var document = self.document
        let challenge = try #require(URL(string: "https://accounts.google.com/CheckCookie"))
        document.commit(url: challenge)
        for host in ["accounts.youtube.com", "accounts.google.com.br"] {
            let completion = try #require(URL(string: "https://\(host)/accounts/SetSID"))
            guard case let .rebind(request) = document.policy(for: URLRequest(url: completion), currentURL: challenge) else {
                Issue.record("\(host) was refused")
                continue
            }
            #expect(request.url?.host == host)
        }
        let lookalike = try #require(URL(string: "https://accounts.youtube.com.example.com/accounts/SetSID"))
        #expect(document.policy(for: URLRequest(url: lookalike), currentURL: challenge) == .cancel)
    }

    private static func response(_ url: URL, status: Int) -> URLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) ?? URLResponse()
    }
}
