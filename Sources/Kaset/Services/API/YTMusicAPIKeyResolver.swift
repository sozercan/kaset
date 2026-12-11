import Foundation

@MainActor
final class YTMusicAPIKeyResolver {
    nonisolated static let environmentVariable = "KASET_YTMUSIC_API_KEY"
    nonisolated static let defaultWebClientURL = URL(string: "https://music.youtube.com") ?? URL(fileURLWithPath: "/")

    private let session: URLSession
    private let environment: @Sendable (String) -> String?
    private let webClientURL: URL
    private var resolved: Task<String, any Error>?

    init(
        session: URLSession = .shared,
        webClientURL: URL = defaultWebClientURL,
        environment: @escaping @Sendable (String) -> String? = { ProcessInfo.processInfo.environment[$0] }
    ) {
        self.session = session
        self.webClientURL = webClientURL
        self.environment = environment
    }

    func resolve() async throws -> String {
        if let override = self.environment(Self.environmentVariable)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty
        {
            return override
        }
        let task = self.resolved ?? self.fetchTask()
        self.resolved = task
        do {
            return try await task.value
        } catch {
            if self.resolved == task {
                self.resolved = nil
            }
            throw error
        }
    }

    private func fetchTask() -> Task<String, any Error> {
        Task { [session, webClientURL] in
            try await Self.fetchAPIKey(session: session, webClientURL: webClientURL)
        }
    }

    private static func fetchAPIKey(session: URLSession, webClientURL: URL) async throws -> String {
        var request = URLRequest(url: webClientURL)
        request.setValue(APISessionConfiguration.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        request.setValue("SOCS=CAI", forHTTPHeaderField: "Cookie")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw YTMusicError.networkError(underlying: error)
        }
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200 ... 399).contains(status) {
            throw YTMusicError.apiError(message: "Could not load YouTube Music web client configuration", code: status)
        }
        guard let apiKey = Self.extractInnertubeAPIKey(from: String(bytes: data, encoding: .utf8) ?? "") else {
            throw YTMusicError.parseError(message: "Could not resolve YouTube Music API configuration")
        }
        return apiKey
    }

    static func extractInnertubeAPIKey(from html: String) -> String? {
        html.firstMatch(of: /"INNERTUBE_API_KEY"\s*:\s*"([^"]+)"/).map { String($0.1) }
    }
}
