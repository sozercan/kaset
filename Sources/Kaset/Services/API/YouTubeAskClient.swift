import Foundation
import YouTubeAskCore

@MainActor
final class YouTubeAskClient {
    private enum Step: Hashable {
        case bootstrap(UUID)
        case revision(UUID, Int)
    }

    private let api: YouTubeAPISession
    private let isEnabled: Bool
    private let transport: URLSession
    private let now: () -> Int64
    private let logger = DiagnosticsLogger.api
    private var session = UUID()
    private var consumed: Set<Step> = []
    private var lastMessageMilliseconds: Int64 = 0
    var accountBindingProvider: (() -> YouTubeAskAccountBinding?)?

    init(api: YouTubeAPISession, isEnabled: Bool, now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.api = api
        self.isEnabled = isEnabled
        self.now = now
        let configuration = api.session.configuration
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        self.transport = URLSession(configuration: configuration, delegate: YouTubeAskRedirectGuard(), delegateQueue: nil)
    }

    func reset() {
        self.session = UUID()
        self.consumed = []
    }

    func nextMessageID() -> String {
        self.lastMessageMilliseconds = max(self.now(), self.lastMessageMilliseconds + 1)
        return "youchat-\(self.lastMessageMilliseconds)"
    }

    func bootstrap(videoID: String, data: Data, generation: UInt64?) async throws -> YouTubeAskBootstrap? {
        guard let binding = self.binding(videoID: videoID), binding.authenticationGeneration == generation else { return nil }
        let parsed: YouTubeAskParsedBootstrap?
        do {
            parsed = try await Task.detached(priority: .userInitiated) {
                try YouTubeAskParser.parseBootstrap(from: YouTubeAskWireDecoder.decode(data))
            }.value
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            self.logger.warning("Ask bootstrap rejected by strict parser")
            return nil
        }
        try self.validate(binding)
        return parsed.map { YouTubeAskBootstrap(parsed: $0, binding: binding) }
    }

    func load(_ bootstrap: YouTubeAskBootstrap) async throws -> YouTubeAskConversation {
        let conversation = bootstrap.conversation
        let auth = try await self.authorize(conversation.binding)
        guard conversation.revision == 0, let binding = conversation.binding else { throw CancellationError() }
        guard bootstrap.requiresPanelMaterialization, let command = bootstrap.panelCommand else { return conversation }
        let request = try self.request(YouTubeAskRequestBuilder.makePanelBootstrapBody(command: command), auth: auth)
        guard self.consumed.insert(.bootstrap(conversation.id)).inserted else { throw CancellationError() }
        let parsed = try await self.send(request, binding: binding)
        guard !parsed.suggestions.isEmpty || !conversation.suggestions.isEmpty
            || parsed.freeTextCommand != nil || conversation.hasFreeTextCommand,
            let materialized = conversation.materialized(with: parsed)
        else { throw YouTubeAskClientError.invalidResponse }
        return materialized
    }

    func select(_ suggestionID: UUID, in conversation: YouTubeAskConversation) async throws -> YouTubeAskConversation {
        let auth = try await self.authorize(conversation.binding)
        guard let command = conversation.command(for: suggestionID) else { throw CancellationError() }
        let request = try self.request(auth: auth) {
            try YouTubeAskRequestBuilder.makeDirectChipBody(command: command, clientMessageID: self.nextMessageID())
        }
        return try await self.advance(conversation, with: request)
    }

    func submit(
        _ text: String, in conversation: YouTubeAskConversation, playerOffsetMilliseconds: Int64
    ) async throws -> YouTubeAskConversation {
        let auth = try await self.authorize(conversation.binding)
        guard let submission = conversation.freeTextSubmission(matching: text) else { throw CancellationError() }
        let request = try self.request(auth: auth, clickTracking: {
            try YouTubeAskRequestBuilder.makeFreeTextClickTrackingContext(command: submission.command)
        }, body: {
            try YouTubeAskRequestBuilder.makeFreeTextBody(
                command: submission.command, clientMessageID: self.nextMessageID(),
                userInputText: submission.text, playerOffsetMilliseconds: playerOffsetMilliseconds
            )
        })
        return try await self.advance(conversation, with: request)
    }

    private func advance(_ conversation: YouTubeAskConversation, with request: URLRequest) async throws -> YouTubeAskConversation {
        guard let binding = conversation.binding,
              self.consumed.insert(.revision(conversation.id, conversation.revision)).inserted
        else { throw CancellationError() }
        let parsed = try await self.send(request, binding: binding)
        guard !parsed.messages.isEmpty, let next = conversation.continued(with: parsed) else {
            throw YouTubeAskClientError.invalidResponse
        }
        return next
    }

    private func binding(videoID: String) -> YouTubeAskBinding? {
        guard self.isEnabled, self.api.authService.hasPersonalAccount, let account = self.accountBindingProvider?() else { return nil }
        return YouTubeAskBinding(
            videoID: videoID, authenticationGeneration: self.api.authService.accountIdentityGeneration,
            account: account, session: self.session
        )
    }

    private func validate(_ binding: YouTubeAskBinding) throws {
        guard self.binding(videoID: binding.videoID) == binding else { throw CancellationError() }
    }

    private func authorize(_ binding: YouTubeAskBinding?) async throws -> YouTubeAPISession.Auth {
        guard let binding else { throw CancellationError() }
        guard self.binding(videoID: binding.videoID) != nil else { throw YouTubeAskClientError.authenticationRequired }
        let auth: YouTubeAPISession.Auth
        do {
            auth = try await self.api.auth(.required)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YouTubeAskClientError.authenticationRequired
        }
        guard auth.generation == binding.authenticationGeneration else { throw CancellationError() }
        try self.validate(binding)
        return auth
    }

    private func request(
        auth: YouTubeAPISession.Auth, clickTracking: () throws -> Data? = { nil }, body: () throws -> Data
    ) throws -> URLRequest {
        do {
            return try self.request(body(), clickTracking: clickTracking(), auth: auth)
        } catch {
            throw YouTubeAskClientError.invalidResponse
        }
    }

    private func request(_ bodyData: Data, clickTracking: Data? = nil, auth: YouTubeAPISession.Auth) throws -> URLRequest {
        var body = try JSON(data: bodyData).object
        var context = self.api.context(authenticated: true).object
        if let clickTracking {
            let tracking = try JSON(data: clickTracking)["clickTracking"]
            guard tracking.exists else { throw YouTubeAskClientError.invalidResponse }
            context["clickTracking"] = tracking
        }
        body["context"] = .object(context)
        var request = try self.api.request("get_panel", body: .object(body), auth: auth)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30
        request.httpShouldHandleCookies = false
        try YouTubeAskRequestBuilder.validateRequestBodySize(request.httpBody ?? Data())
        return request
    }

    private func send(_ request: URLRequest, binding: YouTubeAskBinding) async throws -> YouTubeAskParsedConversation {
        try self.validate(binding)
        let (data, status) = try await Self.load(request, session: self.transport)
        try self.validate(binding)
        switch status {
        case 200 ... 299:
            break
        case 401, 403:
            self.api.authService.sessionExpired(ifIdentityGenerationMatches: binding.authenticationGeneration)
            throw YTMusicError.authExpired
        case 429:
            throw YouTubeAskClientError.rateLimited
        case 300 ... 399:
            throw YouTubeAskClientError.invalidResponse
        default:
            throw YouTubeAskClientError.unavailable
        }
        let parsed = try await Self.parse(data)
        try self.validate(binding)
        return parsed
    }

    private nonisolated static func parse(_ data: Data) async throws -> YouTubeAskParsedConversation {
        do {
            return try await Task.detached(priority: .userInitiated) {
                try YouTubeAskParser.parseConversation(from: YouTubeAskWireDecoder.decode(data))
            }.value
        } catch is CancellationError {
            throw CancellationError()
        } catch YouTubeAskCoreError.responseTooLarge {
            throw YouTubeAskClientError.responseTooLarge
        } catch {
            throw YouTubeAskClientError.invalidResponse
        }
    }

    private nonisolated static func load(_ request: URLRequest, session: URLSession) async throws -> (Data, Int) {
        let limit = YouTubeAskLimits.maximumResponseBytes
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw YouTubeAskClientError.invalidResponse }
            guard http.expectedContentLength <= Int64(limit) else {
                bytes.task.cancel()
                throw YouTubeAskClientError.responseTooLarge
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else {
                    bytes.task.cancel()
                    throw YouTubeAskClientError.responseTooLarge
                }
                data.append(byte)
            }
            return (data, http.statusCode)
        } catch let error as YouTubeAskClientError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YouTubeAskClientError.unavailable
        }
    }
}

private final class YouTubeAskRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _: URLSession, task: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let origin = task.originalRequest?.url, let target = request.url, Self.origin(origin) == Self.origin(target) else {
            return nil
        }
        return request
    }

    private static func origin(_ url: URL) -> [String] {
        let scheme = url.scheme?.lowercased() ?? ""
        let port = url.port ?? (scheme == "https" ? 443 : scheme == "http" ? 80 : -1)
        return [scheme, url.host?.lowercased() ?? "", String(port)]
    }
}
