import Foundation
import Observation

@MainActor
@Observable
final class YouTubeShortsViewModel {
    private(set) var loadingState: LoadingState = .idle

    private(set) var shorts: [YouTubeVideo] = []

    private var loadGeneration = 0

    private var loadTask: Task<Void, Never>?

    let client: any YouTubeClientProtocol
    private let logger = DiagnosticsLogger.api

    init(client: any YouTubeClientProtocol) {
        self.client = client
    }

    func load() async {
        if case .loaded = self.loadingState {
            return
        }
        if let existing = self.loadTask {
            await existing.value
            return
        }
        self.loadGeneration += 1
        let runID = self.loadGeneration
        let task = Task { await self.performLoad(runID: runID) }
        self.loadTask = task
        await task.value
    }

    private func performLoad(runID: Int) async {
        defer {
            if self.loadGeneration == runID {
                self.loadTask = nil
            }
        }
        guard runID == self.loadGeneration, !Task.isCancelled else { return }
        self.loadingState = .loading
        do {
            let shorts = try await self.client.getShorts()
            guard runID == self.loadGeneration else { return }
            self.shorts = shorts
            self.loadingState = .loaded
        } catch {
            guard runID == self.loadGeneration else { return }
            if error is CancellationError {
                self.loadingState = .idle
                return
            }
            self.logger.error("Failed to load Shorts: \(error.localizedDescription)")
            self.loadingState = .error(LoadingError(from: error))
        }
    }

    func short(after videoId: String) -> YouTubeVideo? {
        guard let index = self.shorts.firstIndex(where: { $0.videoId == videoId }) else {
            return nil
        }
        let nextIndex = self.shorts.index(after: index)
        guard self.shorts.indices.contains(nextIndex) else { return nil }
        return self.shorts[nextIndex]
    }

    func refresh() async {
        self.cancelLoad()
        self.loadingState = .idle
        self.shorts = []
        await self.load()
    }

    func cancelLoad() {
        self.loadTask?.cancel()
        self.loadTask = nil
        self.loadGeneration += 1
    }
}
