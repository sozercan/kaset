import Foundation
import Testing
@testable import Kaset

@Suite("Web playback navigation chain")
struct WebPlaybackNavigationChainTests {
    @Test("Conflicting request and main-document generations are rejected")
    func conflictingRequestGenerationsAreRejected() throws {
        let current = try #require(URL(
            string: "https://music.youtube.com/watch?v=current&kasetDocumentGeneration=42"
        ))
        let stale = try #require(URL(
            string: "https://consent.youtube.com/m?kasetDocumentGeneration=41"
        ))
        var request = URLRequest(url: stale)
        request.mainDocumentURL = current

        #expect(!WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            request,
            currentURL: current,
            generation: 42,
            playbackHost: "music.youtube.com"
        ))
    }

    @Test("Tokenless allowed-host continuation cannot borrow a newer generation")
    func tokenlessContinuationCannotBorrowNewerGeneration() throws {
        let staleCurrent = try #require(URL(
            string: "https://music.youtube.com/watch?v=old&kasetDocumentGeneration=41"
        ))
        let tokenlessConsent = try URLRequest(url: #require(URL(
            string: "https://consent.youtube.com/m"
        )))

        #expect(!WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            tokenlessConsent,
            currentURL: staleCurrent,
            generation: 42,
            playbackHost: "music.youtube.com"
        ))
    }

    @Test("Tokenless continuation requires a committed same-generation intermediary")
    func tokenlessContinuationRequiresCommittedIntermediary() throws {
        let consent = try #require(URL(string: "https://consent.youtube.com/m"))
        let returnRequest = try URLRequest(url: #require(URL(
            string: "https://music.youtube.com/watch?v=video"
        )))
        let belongs = { (generation: UInt64, intermediary: UInt64?) in
            WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
                returnRequest,
                currentURL: consent,
                generation: generation,
                playbackHost: "music.youtube.com",
                committedIntermediaryGeneration: intermediary
            )
        }

        #expect(!belongs(42, nil))
        #expect(belongs(42, 42))
        #expect(!belongs(43, 42))
    }

    @Test("Trusted consent continuations remain in the same navigation generation")
    func trustedRedirectContinuation() throws {
        let original = try #require(URL(
            string: "https://music.youtube.com/watch?v=x&kasetDocumentGeneration=42"
        ))
        let consent = try #require(URL(string: "https://consent.youtube.com/m"))
        var redirectRequest = URLRequest(url: consent)
        redirectRequest.mainDocumentURL = original
        #expect(WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            redirectRequest,
            currentURL: original,
            generation: 42,
            playbackHost: "music.youtube.com"
        ))

        let returnRequest = try URLRequest(url: #require(URL(string: "https://music.youtube.com/watch?v=x")))
        #expect(WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            returnRequest,
            currentURL: consent,
            generation: 42,
            playbackHost: "music.youtube.com",
            committedIntermediaryGeneration: 42
        ))

        let untrusted = try URLRequest(url: #require(URL(string: "https://example.test/")))
        #expect(!WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            untrusted,
            currentURL: consent,
            generation: 42,
            playbackHost: "music.youtube.com"
        ))

        let rebound = try #require(WebPlaybackDocumentGeneration.requestByBindingGeneration(
            returnRequest,
            generation: 42
        ))
        #expect(WebPlaybackDocumentGeneration.generation(from: rebound.url) == 42)
    }

    @Test("Trusted intermediary form POSTs stay intact in their committed generation")
    func trustedIntermediaryPostPassesThrough() throws {
        let consent = try #require(URL(string: "https://consent.youtube.com/m"))
        var request = try URLRequest(url: #require(URL(string: "https://consent.youtube.com/s")))
        request.httpMethod = "POST"

        #expect(WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            request,
            currentURL: consent,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))

        var getRequest = request
        getRequest.httpMethod = "GET"
        #expect(!WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            getRequest,
            currentURL: consent,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))

        #expect(!WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            request,
            currentURL: consent,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 41
        ))

        let untrusted = try #require(URL(string: "https://example.test/form"))
        #expect(!WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            request,
            currentURL: untrusted,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))
    }

    @Test("A trusted intermediary POST redirect rebinds its tokenless playback GET")
    func trustedIntermediaryPostRedirectRebindsTokenlessGet() throws {
        let consentURL = try #require(URL(string: "https://consent.youtube.com/m"))
        var postRequest = try URLRequest(url: #require(URL(string: "https://consent.youtube.com/s")))
        postRequest.httpMethod = "POST"
        #expect(WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            postRequest,
            currentURL: consentURL,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))

        let redirectedGet = try URLRequest(url: #require(URL(
            string: "https://www.youtube.com/watch?v=video"
        )))
        #expect(WebPlaybackDocumentGeneration.requestBelongsToNavigationChain(
            redirectedGet,
            currentURL: consentURL,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))
        #expect(!WebPlaybackDocumentGeneration.shouldAllowTrustedIntermediaryFormSubmission(
            redirectedGet,
            currentURL: consentURL,
            generation: 42,
            playbackHost: "www.youtube.com",
            committedIntermediaryGeneration: 42
        ))

        let rebound = try #require(WebPlaybackDocumentGeneration.requestByBindingGeneration(
            redirectedGet,
            generation: 42
        ))
        #expect(WebPlaybackDocumentGeneration.generation(from: rebound.url) == 42)
        #expect(WebPlaybackDocumentGeneration.generation(from: rebound.mainDocumentURL) == 42)
    }
}
