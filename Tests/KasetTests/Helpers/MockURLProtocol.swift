import Foundation
import Synchronization

final class MockURLProtocol: URLProtocol {
    typealias RequestHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    struct NoResponse: Error {}

    private static let sessionIDHeader = "X-Kaset-MockURLProtocol-Session-ID"
    private static let handlersBySessionID = Mutex<[String: RequestHandler]>([:])
    private static let awaitedRequestsBySessionID = Mutex<[String: Int]>([:])

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        if let sessionID = request.value(forHTTPHeaderField: Self.sessionIDHeader) {
            Self.awaitedRequestsBySessionID.withLock { $0[sessionID]? -= 1 }
        }
        self.respondWhenReleased()
    }

    @objc private func respondWhenReleased() {
        let sessionID = request.value(forHTTPHeaderField: Self.sessionIDHeader) ?? ""
        if Self.awaitedRequestsBySessionID.withLock({ $0[sessionID] ?? 0 }) > 0 {
            perform(#selector(self.respondWhenReleased), with: nil, afterDelay: 0.01)
            return
        }
        self.respond()
    }

    private func respond() {
        guard let handler = Self.handler(for: request) else {
            let error = NSError(
                domain: "MockURLProtocol",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No request handler set"]
            )
            client?.urlProtocol(self, didFailWithError: error)
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch is NoResponse {
            return
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
    }

    static func makeMockSession(handler: RequestHandler? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]

        let sessionID = UUID().uuidString
        configuration.httpAdditionalHeaders = [Self.sessionIDHeader: sessionID]
        if let handler {
            Self.handlersBySessionID.withLock { $0[sessionID] = handler }
        }

        return URLSession(configuration: configuration)
    }

    static func setRequestHandler(for session: URLSession, _ handler: @escaping RequestHandler) {
        guard let sessionID = session.configuration.httpAdditionalHeaders?[sessionIDHeader] as? String else { return }
        Self.handlersBySessionID.withLock { $0[sessionID] = handler }
    }

    static func holdResponses(for session: URLSession, untilRequests count: Int) {
        guard let sessionID = session.configuration.httpAdditionalHeaders?[sessionIDHeader] as? String else { return }
        Self.awaitedRequestsBySessionID.withLock { $0[sessionID] = count }
    }

    static func reset(session: URLSession) {
        guard let sessionID = session.configuration.httpAdditionalHeaders?[sessionIDHeader] as? String else { return }
        _ = Self.handlersBySessionID.withLock { $0.removeValue(forKey: sessionID) }
        _ = Self.awaitedRequestsBySessionID.withLock { $0.removeValue(forKey: sessionID) }
    }

    private static func handler(for request: URLRequest) -> RequestHandler? {
        guard let sessionID = request.value(forHTTPHeaderField: sessionIDHeader) else {
            return nil
        }
        return Self.handlersBySessionID.withLock { $0[sessionID] }
    }
}
