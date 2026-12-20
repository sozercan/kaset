import Foundation
import Synchronization

package extension MusicStream {
    final class PlayerScript: Sendable {
        private struct Version {
            let id: String
            let timestamp: Int
            let checked: ContinuousClock.Instant
        }

        private struct State {
            var version: Version?
            var refresh: Task<Version, any Error>?
        }

        private enum Lookup {
            case cached(Int)
            case pending(Task<Version, any Error>)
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
        private let state = Mutex(State())

        package init(session: URLSession) {
            self.session = session
        }

        package func signatureTimestamp() async throws -> Int {
            let lookup = self.state.withLock { state -> Lookup in
                if let version = state.version, ContinuousClock.now - version.checked < .seconds(3600) {
                    return .cached(version.timestamp)
                }
                if let refresh = state.refresh {
                    return .pending(refresh)
                }
                let previous = state.version
                let refresh = Task { try await self.refresh(after: previous) }
                state.refresh = refresh
                return .pending(refresh)
            }
            switch lookup {
            case let .cached(timestamp):
                return timestamp
            case let .pending(refresh):
                return try await refresh.value.timestamp
            }
        }

        private func refresh(after previous: Version?) async throws -> Version {
            do {
                let version = try await self.fetch(after: previous)
                self.state.withLock { $0 = State(version: version) }
                return version
            } catch {
                self.state.withLock { $0.refresh = nil }
                throw error
            }
        }

        private func fetch(after previous: Version?) async throws -> Version {
            guard let id = try await Self.playerID(in: self.text("https://www.youtube.com/iframe_api")) else { throw Failure.unavailable }
            if let previous, previous.id == id {
                return Version(id: id, timestamp: previous.timestamp, checked: .now)
            }
            guard let timestamp = try await Self.timestamp(in: self.text("https://www.youtube.com/s/player/\(id)/player_ias.vflset/en_US/base.js")) else {
                throw Failure.unavailable
            }
            return Version(id: id, timestamp: timestamp, checked: .now)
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
