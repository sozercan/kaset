import Foundation

@MainActor
enum YouTubeHomeRails {
    static let topicCap = 8
    static let batchSize = 2
    private static let guestDestinations: [YouTubeDestination] = [.news, .sports, .gaming, .learning]

    static func continueWatching(_ client: any YouTubeClientProtocol, forceRefresh: Bool) async throws -> YouTubeHomeSection? {
        let history = try await client.getFeed(.history, forceRefresh: forceRefresh).items
        let resumable = YouTubeFeedParser.unique(history.filter { video in
            video.watchedPercent.map((1 ... 95).contains) == true && !video.isShort && !video.isLive
        }).prefix(20)
        guard !resumable.isEmpty else { return nil }
        return YouTubeHomeSection(
            id: "continue-watching",
            title: String(localized: "Continue Watching", comment: "YouTube home rail of partially-watched videos"),
            videos: Array(resumable),
            kind: .continueWatching
        )
    }

    static func topics(
        _ client: any YouTubeClientProtocol, _ chips: [YouTubeHomeChip], forceRefresh: Bool
    ) async -> (sections: [YouTubeHomeSection], failed: [YouTubeHomeChip]) {
        let outcomes = await self.concurrently(chips) { chip in
            do {
                let videos = try await client.getHomeTopicFeed(continuation: chip.continuation, forceRefresh: forceRefresh).items
                return Result<YouTubeHomeSection?, Error>.success(
                    videos.isEmpty ? nil : YouTubeHomeSection(id: "topic-\(chip.title)", title: chip.title, videos: videos, kind: .topic)
                )
            } catch {
                return .failure(error)
            }
        }
        var result: (sections: [YouTubeHomeSection], failed: [YouTubeHomeChip]) = ([], [])
        for (chip, outcome) in zip(chips, outcomes) {
            switch outcome {
            case let .success(section): result.sections += [section].compactMap(\.self)
            case .failure: result.failed.append(chip)
            }
        }
        return result
    }

    static func guestFallback(_ client: any YouTubeClientProtocol) async -> [YouTubeHomeSection] {
        let sections = await self.concurrently(self.guestDestinations) { destination -> YouTubeHomeSection? in
            let videos = await (try? client.getFeed(.destination(destination), forceRefresh: false).items.prefix(20)) ?? []
            guard !videos.isEmpty else { return nil }
            return YouTubeHomeSection(id: "guest-\(destination.rawValue)", title: destination.displayName, videos: Array(videos), kind: .shelf)
        }
        return sections.compactMap(\.self)
    }

    private static func concurrently<Input: Sendable, Output: Sendable>(
        _ inputs: [Input], _ transform: @escaping @Sendable @MainActor (Input) async -> Output
    ) async -> [Output] {
        await withTaskGroup(of: (Int, Output).self, returning: [Output].self) { group in
            for (index, input) in inputs.enumerated() {
                group.addTask { await (index, transform(input)) }
            }
            var outputs: [(Int, Output)] = []
            for await output in group {
                outputs.append(output)
            }
            return outputs.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}
