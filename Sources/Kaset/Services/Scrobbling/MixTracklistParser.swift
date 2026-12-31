import Foundation

@MainActor
final class MixTracklistParser {
    private let youTubeClient: any YouTubeClientProtocol
    private struct Request {
        let id: UUID
        let task: Task<MixTracklist?, Never>
        var waiters = 0
    }

    private var cache: [String: MixTracklist?] = [:]
    private var inFlight: [String: Request] = [:]

    init(youTubeClient: any YouTubeClientProtocol) {
        self.youTubeClient = youTubeClient
    }

    func parseTracklist(videoId: String) async -> MixTracklist? {
        guard !Task.isCancelled else { return nil }
        if let cached = self.cache[videoId] {
            return cached
        }
        var request = self.inFlight[videoId] ?? self.startRequest(videoId: videoId)
        request.waiters += 1
        self.inFlight[videoId] = request
        let id = request.id
        return await withTaskCancellationHandler {
            let tracklist = await request.task.value
            return Task.isCancelled ? nil : tracklist
        } onCancel: {
            Task { @MainActor in self.leave(videoId: videoId, id: id) }
        }
    }

    func hasCachedResult(for videoId: String) -> Bool {
        self.cache[videoId] != nil
    }

    private func startRequest(videoId: String) -> Request {
        let id = UUID()
        let task = Task { () -> MixTracklist? in
            let data = try? await self.youTubeClient.getWatchNext(videoId: videoId)
            let tracklist = data.flatMap { data in
                Self.chapterTracklist(data.chapters, videoId: videoId)
                    ?? MixDescriptionParser.tracklist(description: data.descriptionText, videoTitle: data.videoTitle, videoId: videoId)
            }
            guard self.inFlight[videoId]?.id == id else { return nil }
            self.inFlight[videoId] = nil
            if data != nil {
                self.cache[videoId] = .some(tracklist)
            }
            return tracklist
        }
        return Request(id: id, task: task)
    }

    private func leave(videoId: String, id: UUID) {
        guard var request = self.inFlight[videoId], request.id == id else { return }
        request.waiters -= 1
        guard request.waiters <= 0 else {
            self.inFlight[videoId] = request
            return
        }
        self.inFlight[videoId] = nil
        request.task.cancel()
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
