import Foundation

struct YouTubeWatchDocument: Equatable {
    enum Stage: Equatable {
        case requested
        case intermediary
        case validated
        case committed
        case finished
    }

    enum Policy: Equatable {
        case allow
        case cancel
        case rebind(URLRequest)
    }

    typealias Helpers = WebPlaybackDocumentGeneration

    static let host = "www.youtube.com"

    let token: UInt64
    let videoId: String
    var stage = Stage.requested
    var pendingSeek: Double?

    init(videoId: String, pendingSeek: Double?, token: UInt64 = .random(in: 1 ... (1 << 53) - 1)) {
        self.token = token
        self.videoId = videoId
        self.pendingSeek = pendingSeek
    }

    var url: URL? {
        var components = URLComponents(string: "https://\(Self.host)/watch")
        components?.queryItems = [
            URLQueryItem(name: "v", value: self.videoId),
            URLQueryItem(name: Helpers.urlQueryKey, value: String(self.token)),
        ]
        components?.fragment = "\(Helpers.urlQueryKey)=\(self.token)"
        return components?.url
    }

    var isLoading: Bool {
        self.stage != .finished
    }

    var isCommitted: Bool {
        self.stage == .committed || self.stage == .finished
    }

    func accepts(messageToken: Double?) -> Bool {
        self.isCommitted && messageToken == Double(self.token)
    }

    func policy(for request: URLRequest, currentURL: URL?) -> Policy {
        let intermediary = self.stage == .intermediary ? self.token : nil
        guard self.isLoading,
              Helpers.requestBelongsToNavigationChain(
                  request,
                  currentURL: currentURL,
                  generation: self.token,
                  playbackHost: Self.host,
                  committedIntermediaryGeneration: intermediary
              )
        else { return .cancel }
        if Helpers.generation(from: request.url) == self.token
            || Helpers.shouldAllowTrustedIntermediaryFormSubmission(
                request,
                currentURL: currentURL,
                generation: self.token,
                playbackHost: Self.host,
                committedIntermediaryGeneration: intermediary
            )
        {
            return .allow
        }
        return Helpers.requestByBindingGeneration(request, generation: self.token).map(Policy.rebind) ?? .cancel
    }

    func adopts(url: URL?) -> Bool {
        guard self.isLoading else { return false }
        return Helpers.generation(from: url) == self.token
            || (self.stage == .intermediary && Helpers.isAllowedPlaybackNavigationURL(url, playbackHost: Self.host))
    }

    mutating func validate(_ response: URLResponse) -> Bool {
        guard self.isLoading,
              Helpers.acceptsMainFrameResponse(
                  response,
                  expectedHost: Self.host,
                  expectedVideoID: self.videoId,
                  allowsInternalBlank: false
              )
        else { return false }
        if self.isOwnWatchURL(response.url) {
            self.stage = .validated
        }
        return true
    }

    mutating func commit(url: URL?) {
        if self.stage == .validated, self.isOwnWatchURL(url) {
            self.stage = .committed
        } else if self.isLoading, Helpers.isTrustedIntermediaryURL(url) {
            self.stage = .intermediary
        }
    }

    private func isOwnWatchURL(_ url: URL?) -> Bool {
        Helpers.generation(from: url) == self.token
            && Helpers.isExpectedPlaybackURL(url, host: Self.host, videoID: self.videoId)
    }
}
