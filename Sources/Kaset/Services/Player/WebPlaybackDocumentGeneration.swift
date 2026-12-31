import Foundation

enum WebPlaybackNavigationFailure {
    private static let webKitErrorDomain = "WebKitErrorDomain"
    private static let frameLoadInterruptedByPolicyChange = 102

    static func isRetryableCancellation(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSURLErrorDomain, error.code == URLError.cancelled.rawValue {
            return true
        }
        return error.domain == Self.webKitErrorDomain
            && error.code == Self.frameLoadInterruptedByPolicyChange
    }
}

enum WebPlaybackDocumentGeneration {
    static let urlQueryKey = "kasetDocumentGeneration"
    private static let trustedRedirectHosts: Set<String> = [
        "accounts.google.com",
        "accounts.google.com.br",
        "accounts.youtube.com",
        "consent.google.com",
        "consent.youtube.com",
    ]

    static let mediaSuppressionScript = """
    (function() {
        window.__kasetAirPlayNavigationRetry?.cancel();
        window.__kasetPlaybackSuppressed = true;
        window.__kasetAudioOutput?.stop();
        if (!window.__kasetPlaybackSuppressionInstalled) {
            window.__kasetPlaybackSuppressionInstalled = true;
            document.addEventListener('play', function(event) {
                if (!window.__kasetPlaybackSuppressed) return;
                const media = event.target;
                if (media && typeof media.pause === 'function') media.pause();
            }, true);
        }
        document.querySelectorAll('video, audio').forEach(function(media) {
            try { media.pause(); } catch (e) {}
        });
    })();
    """

    static func generation(from url: URL?) -> UInt64? {
        let components = url.flatMap {
            URLComponents(url: $0, resolvingAgainstBaseURL: false)
        }
        let queryGeneration = components?.queryItems?
            .first { $0.name == Self.urlQueryKey }?.value
        let fragmentGeneration = components?.fragment.flatMap {
            URLComponents(string: "?\($0)")?.queryItems?
                .first { $0.name == Self.urlQueryKey }?.value
        }
        let rawGeneration = queryGeneration ?? fragmentGeneration
        guard let rawGeneration else { return nil }
        return UInt64(rawGeneration)
    }

    static func isExpectedPlaybackURL(_ url: URL?, host expectedHost: String) -> Bool {
        guard let components = url.flatMap({
            URLComponents(url: $0, resolvingAgainstBaseURL: false)
        }) else { return false }
        return components.scheme?.lowercased() == "https"
            && components.host?.lowercased() == expectedHost.lowercased()
    }

    static func isExpectedPlaybackURL(
        _ url: URL?,
        host expectedHost: String,
        videoID: String
    ) -> Bool {
        guard self.isExpectedPlaybackURL(url, host: expectedHost),
              let components = url.flatMap({
                  URLComponents(url: $0, resolvingAgainstBaseURL: false)
              }),
              components.path == "/watch"
        else { return false }
        return components.queryItems?.first { $0.name == "v" }?.value == videoID
    }

    static func isAllowedPlaybackNavigationURL(_ url: URL?, playbackHost: String) -> Bool {
        guard let url,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        return host == playbackHost.lowercased() || Self.trustedRedirectHosts.contains(host)
    }

    static func isTrustedIntermediaryURL(_ url: URL?) -> Bool {
        guard let url,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else { return false }
        return Self.trustedRedirectHosts.contains(host)
    }

    static func isSignInURL(_ url: URL?) -> Bool {
        self.isInteractiveInterstitial(url) && url?.host?.lowercased().hasPrefix("accounts.") == true
    }

    static func isInteractiveInterstitial(_ url: URL?) -> Bool {
        guard let url, isTrustedIntermediaryURL(url) else { return false }
        if url.host?.lowercased().hasPrefix("consent.") == true { return true }
        return url.pathComponents.contains { ["signin", "servicelogin", "interactivelogin", "accountchooser"].contains($0.lowercased()) }
    }

    static func requestBelongsToNavigationChain(
        _ request: URLRequest,
        currentURL: URL?,
        generation: UInt64,
        playbackHost: String,
        committedIntermediaryGeneration: UInt64? = nil
    ) -> Bool {
        let requestGeneration = Self.generation(from: request.url)
        let mainDocumentGeneration = Self.generation(from: request.mainDocumentURL)
        guard requestGeneration == nil
            || mainDocumentGeneration == nil
            || requestGeneration == mainDocumentGeneration,
            Self.isAllowedPlaybackNavigationURL(
                request.url,
                playbackHost: playbackHost
            ) else { return false }
        if let explicitGeneration = requestGeneration ?? mainDocumentGeneration {
            return explicitGeneration == generation
        }
        return committedIntermediaryGeneration == generation
            && Self.isAllowedPlaybackNavigationURL(currentURL, playbackHost: playbackHost)
    }

    static func shouldAllowTrustedIntermediaryFormSubmission(
        _ request: URLRequest,
        currentURL: URL?,
        generation: UInt64,
        playbackHost: String,
        committedIntermediaryGeneration: UInt64?
    ) -> Bool {
        guard request.httpMethod?.uppercased() == "POST",
              committedIntermediaryGeneration == generation,
              self.isTrustedIntermediaryURL(currentURL),
              self.isTrustedIntermediaryURL(request.url),
              Self.generation(from: request.url) == nil
        else { return false }

        let mainDocumentGeneration = Self.generation(from: request.mainDocumentURL)
        guard mainDocumentGeneration == nil || mainDocumentGeneration == generation else {
            return false
        }
        return Self.isAllowedPlaybackNavigationURL(request.url, playbackHost: playbackHost)
    }

    static func requestByBindingGeneration(
        _ request: URLRequest,
        generation: UInt64
    ) -> URLRequest? {
        guard let url = request.url,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }
        var queryItems = components.queryItems ?? []
        queryItems.removeAll { $0.name == Self.urlQueryKey }
        queryItems.append(URLQueryItem(name: Self.urlQueryKey, value: String(generation)))
        components.queryItems = queryItems
        components.fragment = "\(Self.urlQueryKey)=\(generation)"
        guard let boundURL = components.url else { return nil }
        var boundRequest = request
        boundRequest.url = boundURL
        boundRequest.mainDocumentURL = boundURL
        return boundRequest
    }

    static func javaScriptStringLiteral(_ value: String?) -> String {
        guard let value,
              let data = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
              let literal = String(data: data, encoding: .utf8)
        else { return "null" }
        return literal
    }

    static func isFragmentOnlyNavigation(from currentURL: URL?, to proposedURL: URL?) -> Bool {
        guard var current = currentURL.flatMap({
                  URLComponents(url: $0, resolvingAgainstBaseURL: false)
              }),
              var proposed = proposedURL.flatMap({
                  URLComponents(url: $0, resolvingAgainstBaseURL: false)
              })
        else { return false }
        let currentFragment = current.fragment
        let proposedFragment = proposed.fragment
        current.fragment = nil
        proposed.fragment = nil
        return current == proposed && currentFragment != proposedFragment
    }

    static func isInternalBlankNavigation(_ url: URL?) -> Bool {
        guard let components = url.flatMap({
            URLComponents(url: $0, resolvingAgainstBaseURL: false)
        }) else { return true }
        if components.scheme?.lowercased() == "data" {
            return true
        }
        guard components.scheme?.lowercased() == "about",
              let decodedURL = url?.absoluteString.removingPercentEncoding?.lowercased()
        else { return false }
        return decodedURL == "about:blank" || decodedURL.hasPrefix("about:blank#")
    }

    static func acceptsMainFrameResponse(
        _ response: URLResponse,
        expectedHost: String,
        expectedVideoID: String?,
        allowsInternalBlank: Bool
    ) -> Bool {
        if self.isInternalBlankNavigation(response.url) {
            return allowsInternalBlank
        }
        guard self.isAllowedPlaybackNavigationURL(
                  response.url,
                  playbackHost: expectedHost
              ),
              let httpResponse = response as? HTTPURLResponse,
              (200 ..< 300).contains(httpResponse.statusCode),
              let responseHost = response.url?.host?.lowercased()
        else { return false }
        if responseHost == expectedHost.lowercased() {
            guard let expectedVideoID else { return false }
            return Self.isExpectedPlaybackURL(
                response.url,
                host: expectedHost,
                videoID: expectedVideoID
            )
        }
        return true
    }
}
