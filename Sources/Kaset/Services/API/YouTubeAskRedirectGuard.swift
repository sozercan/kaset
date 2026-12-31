import Foundation

final class YouTubeAskRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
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
