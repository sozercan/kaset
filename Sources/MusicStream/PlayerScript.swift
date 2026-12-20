import Foundation
import Synchronization

package extension MusicStream {
    final class PlayerScript: Sendable {
        private struct Version {
            let id: String
            let timestamp: Int
            let checked: ContinuousClock.Instant
        }

        private struct Refresh {
            let id: UUID
            let task: Task<Version, any Error>
            var waiters: Int
        }

        private struct State {
            var version: Version?
            var refresh: Refresh?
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
                var refresh = state.refresh ?? self.startRefresh(after: state.version)
                refresh.waiters += 1
                state.refresh = refresh
                return .pending(refresh.task)
            }
            switch lookup {
            case let .cached(timestamp):
                return timestamp
            case let .pending(task):
                return try await withTaskCancellationHandler {
                    try await task.value.timestamp
                } onCancel: {
                    self.abandon(task)
                }
            }
        }

        private func startRefresh(after previous: Version?) -> Refresh {
            let id = UUID()
            let task = Task { try await self.refresh(id: id, after: previous) }
            return Refresh(id: id, task: task, waiters: 0)
        }

        private func refresh(id: UUID, after previous: Version?) async throws -> Version {
            let version: Version
            do {
                version = try await self.fetch(after: previous)
            } catch {
                self.state.withLock { state in
                    if state.refresh?.id == id {
                        state.refresh = nil
                    }
                }
                throw error
            }
            self.state.withLock { state in
                if state.refresh?.id == id {
                    state = State(version: version)
                }
            }
            return version
        }

        private func abandon(_ task: Task<Version, any Error>) {
            let cancel = self.state.withLock { state -> Bool in
                guard var refresh = state.refresh, refresh.task == task else { return false }
                refresh.waiters -= 1
                state.refresh = refresh.waiters > 0 ? refresh : nil
                return refresh.waiters == 0
            }
            if cancel {
                task.cancel()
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
