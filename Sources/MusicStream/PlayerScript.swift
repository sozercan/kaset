import Foundation
import Synchronization

package extension MusicStream {
    final class PlayerScript: Sendable {
        private struct Version {
            let id: String
            let timestamp: Int
            let checked: ContinuousClock.Instant
        }

        package static let shared: PlayerScript = {
            let config = URLSessionConfiguration.ephemeral
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.timeoutIntervalForResource = 30
            return PlayerScript(session: URLSession(configuration: config))
        }()

        private let session: URLSession
        private let version = Mutex<Version?>(nil)

        package init(session: URLSession) {
            self.session = session
        }

        package func signatureTimestamp() async throws -> Int {
            let cached = self.version.withLock { $0 }
            if let cached, ContinuousClock.now - cached.checked < .seconds(3600) {
                return cached.timestamp
            }
            guard let id = try await Self.playerID(in: self.text("https://www.youtube.com/iframe_api")) else { throw Failure.unavailable }
            var timestamp = cached?.id == id ? cached?.timestamp : nil
            if timestamp == nil {
                timestamp = try await Self.timestamp(in: self.text("https://www.youtube.com/s/player/\(id)/player_ias.vflset/en_US/base.js"))
            }
            guard let timestamp else { throw Failure.unavailable }
            self.version.withLock { $0 = Version(id: id, timestamp: timestamp, checked: .now) }
            return timestamp
        }

        private func text(_ address: String) async throws -> String {
            guard let url = URL(string: address) else { throw URLError(.badURL) }
            var request = URLRequest(url: url)
            request.setValue(MusicStream.agent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await self.session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let text = String(bytes: data, encoding: .utf8) else {
                throw Failure.unavailable
            }
            return text
        }

        static func playerID(in frame: String) -> String? {
            frame.firstMatch(of: /player\\?\/([0-9a-f]{8})\\?\//).map { String($0.1) }
        }

        static func timestamp(in script: String) -> Int? {
            script.firstMatch(of: /signatureTimestamp:(\d{5})\b/).flatMap { Int($0.1) }
        }
    }
}
