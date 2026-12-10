import Foundation
import Synchronization

final class MockURLProtocol: URLProtocol {
    typealias RequestHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let sessionIDHeader = "X-Kaset-MockURLProtocol-Session-ID"
    private static let handlersBySessionID = Mutex<[String: RequestHandler]>([:])

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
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
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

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

    static func reset(session: URLSession) {
        guard let sessionID = session.configuration.httpAdditionalHeaders?[sessionIDHeader] as? String else { return }
        _ = Self.handlersBySessionID.withLock { $0.removeValue(forKey: sessionID) }
    }

    private static func handler(for request: URLRequest) -> RequestHandler? {
        guard let sessionID = request.value(forHTTPHeaderField: sessionIDHeader) else {
            return nil
        }
        return Self.handlersBySessionID.withLock { $0[sessionID] }
    }
}
