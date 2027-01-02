import Foundation
import Observation

@MainActor
@Observable
final class YouTubeLoader<Value: Sendable> {
    typealias Fetch = @MainActor (_ continuation: String?) async throws -> (Value, String?)

    private(set) var state: LoadingState = .idle
    private(set) var value: Value?
    private(set) var next: String?
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let merge: (Value, Value) -> Value
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var seenTokens: Set<String> = []

    init(fetch: @escaping Fetch, merge: @escaping (Value, Value) -> Value = { $1 }) {
        self.fetch = fetch
        self.merge = merge
    }

    convenience init(load: @escaping @MainActor () async throws -> Value) {
        self.init { _ in try await (load(), nil) }
    }

    func load() async {
        if let task {
            await task.value
            return
        }
        guard self.state != .loaded, self.state != .loadingMore else { return }
        await self.run(nil)
    }

    func loadMore() async {
        guard self.task == nil, self.state == .loaded, let next else { return }
        await self.run(next)
    }

    func refresh() async {
        self.reset()
        await self.load()
    }

    func reset() {
        self.task?.cancel()
        self.task = nil
        self.state = .idle
        self.value = nil
        self.next = nil
        self.seenTokens = []
    }

    private func run(_ continuation: String?) async {
        self.state = continuation == nil ? .loading : .loadingMore
        let task = Task {
            do {
                let (value, next) = try await self.fetch(continuation)
                guard !Task.isCancelled else { return }
                self.value = continuation.flatMap { _ in self.value.map { self.merge($0, value) } } ?? value
                self.next = next.flatMap { self.seenTokens.insert($0).inserted ? $0 : nil }
                self.state = .loaded
            } catch {
                guard !Task.isCancelled else { return }
                self.fail(error, paging: continuation != nil)
            }
            self.task = nil
        }
        self.task = task
        await task.value
    }

    private func fail(_ error: any Error, paging: Bool) {
        if paging {
            self.next = error is CancellationError ? self.next : nil
            self.state = .loaded
        } else {
            self.state = error is CancellationError ? .idle : .error(LoadingError(from: error))
        }
        guard !(error is CancellationError) else { return }
        DiagnosticsLogger.api.error("YouTube load failed: \(error.localizedDescription)")
    }
}

extension YouTubeLoader where Value == [YouTubeVideo] {
    convenience init(pages: @escaping @MainActor (_ continuation: String?) async throws -> Page<YouTubeVideo>) {
        self.init(fetch: { token in
            let page = try await pages(token)
            return (page.items, page.next)
        }, merge: { YouTubeFeedParser.unique($0 + $1) })
    }
}

extension YouTubeLoader where Value == YouTubePlaylistDetail {
    convenience init(playlistId: String, client: any YouTubeClientProtocol) {
        self.init(fetch: { token in
            if let token {
                let page = try await client.getFeedContinuation(continuation: token)
                return (YouTubePlaylistDetail(playlist: YouTubePlaylist(playlistId: playlistId, title: playlistId), videos: page.items), page.next)
            }
            let detail = try await client.getPlaylist(playlistId: playlistId)
            return (detail, detail.next)
        }, merge: { YouTubePlaylistDetail(playlist: $0.playlist, videos: YouTubeFeedParser.unique($0.videos + $1.videos)) })
    }
}
