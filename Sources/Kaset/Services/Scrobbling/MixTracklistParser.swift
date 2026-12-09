import Foundation

@MainActor
final class MixTracklistParser {
    private let youTubeClient: any YouTubeClientProtocol
    private var cache: [String: MixTracklist?] = [:]
    private var inFlight: [String: Task<MixTracklist?, Never>] = [:]

    init(youTubeClient: any YouTubeClientProtocol) {
        self.youTubeClient = youTubeClient
    }

    func parseTracklist(videoId: String) async -> MixTracklist? {
        guard !Task.isCancelled else { return nil }
        if let cached = self.cache[videoId] {
            return cached
        }
        if let task = self.inFlight[videoId] {
            return await task.value
        }
        let task = Task {
            defer { self.inFlight[videoId] = nil }
            guard let data = try? await self.youTubeClient.getWatchNext(videoId: videoId) else { return nil as MixTracklist? }
            let tracklist = Self.chapterTracklist(data.chapters, videoId: videoId)
                ?? MixDescriptionParser.tracklist(
                    description: data.descriptionText,
                    videoTitle: data.videoTitle,
                    videoId: videoId
                )
            self.cache[videoId] = .some(tracklist)
            return tracklist
        }
        self.inFlight[videoId] = task
        return await task.value
    }

    func hasCachedResult(for videoId: String) -> Bool {
        self.cache[videoId] != nil
    }

    private static func chapterTracklist(_ chapters: [YouTubeChapter], videoId: String) -> MixTracklist? {
        let entries = chapters.enumerated().map { index, chapter in
            let nextStart = chapters.indices.contains(index + 1) ? chapters[index + 1].startTime : nil
            let endTime = nextStart.map { next in chapter.endTime.map { min($0, next) } ?? next } ?? chapter.endTime
            return MixTrackEntry(fromChapterTitle: chapter.title, startTime: chapter.startTime, endTime: endTime)
        }
        let tracklist = MixTracklist(videoId: videoId, entries: entries, source: .chapters)
        return tracklist.isMix ? tracklist : nil
    }
}

extension Task where Success == MixTracklist?, Failure == Never {
    func value(timeout: Duration) async -> MixTracklist? {
        let (stream, continuation) = AsyncStream<MixTracklist?>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let waiter = Task<Void, Never> {
            await continuation.yield(self.value)
        }
        let timer = Task<Void, Never> {
            try? await Task<Never, Never>.sleep(for: timeout)
            continuation.yield(nil)
        }
        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next().flatMap(\.self)
        waiter.cancel()
        timer.cancel()
        continuation.finish()
        return first?.isMix == true ? first : nil
    }
}
