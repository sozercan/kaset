import Foundation

@MainActor
@Observable
final class NowPlayingTracklistProvider {
    private static let minMixDuration: TimeInterval = 600

    private(set) var tracklist: MixTracklist?

    @ObservationIgnored private let parser: MixTracklistParser?
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let maxTransientRetryAttempts: Int
    @ObservationIgnored private var currentVideoId: String?
    @ObservationIgnored private var hasAttempted = false
    @ObservationIgnored private var task: Task<Void, Never>?

    var isParsing: Bool {
        self.task != nil
    }

    init(parser: MixTracklistParser?, retryDelay: Duration = .seconds(1), maxTransientRetryAttempts: Int = 1) {
        self.parser = parser
        self.retryDelay = retryDelay
        self.maxTransientRetryAttempts = max(0, maxTransientRetryAttempts)
    }

    func update(track: Song?, duration: TimeInterval) {
        let videoId = track?.videoId ?? ""
        let normalized = videoId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized != "unknown" else {
            self.reset(to: nil)
            return
        }
        if videoId != self.currentVideoId {
            self.reset(to: videoId)
        }
        guard self.tracklist == nil, !self.hasAttempted, duration > Self.minMixDuration, let parser else { return }
        self.hasAttempted = true
        self.task = Task { [weak self] in
            await self?.parse(videoId, with: parser)
        }
    }

    func currentEntry(at progress: TimeInterval) -> MixTrackEntry? {
        self.tracklist?.entry(at: progress)
    }

    private func parse(_ videoId: String, with parser: MixTracklistParser) async {
        var retries = 0
        while true {
            let parsed = await parser.parseTracklist(videoId: videoId)
            guard !Task.isCancelled, self.currentVideoId == videoId else { return }
            if let parsed, parsed.isMix {
                self.tracklist = parsed
                break
            }
            guard !parser.hasCachedResult(for: videoId), retries < self.maxTransientRetryAttempts else { break }
            retries += 1
            do {
                try await Task.sleep(for: self.retryDelay)
            } catch {
                return
            }
        }
        self.task = nil
    }

    private func reset(to videoId: String?) {
        self.task?.cancel()
        self.task = nil
        self.currentVideoId = videoId
        self.hasAttempted = false
        self.tracklist = nil
    }
}
