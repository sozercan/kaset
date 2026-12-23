import Foundation

@MainActor
struct CommandExecutor {
    enum Outcome: Equatable {
        case done(String)
        case info(String)
        case failed(String)
        case openSearch(String)
        case ignored
    }

    private enum Ownership {
        case playback(MusicPlaybackIntent)
        case queue(UUID)
        case unowned
    }

    private struct Found {
        let songs: [Song]
        let label: String?
    }

    let client: any YTMusicClientProtocol
    let playerService: any PlayerServiceProtocol

    func execute(_ intent: MusicIntent, reservation: MusicPlaybackReservation) async -> Outcome {
        guard !Task.isCancelled, let ownership = self.ownership(for: intent, reservation: reservation) else { return .ignored }
        switch (intent, ownership) {
        case let (.control(control), _):
            return await .done(self.perform(control))
        case (.inspectQueue, _):
            return .info(self.queueSummary())
        case let (.search(query), _):
            return .openSearch(query)
        case let (.play(query), .playback(playbackIntent)):
            HapticService.playback()
            return await self.add(query, limit: 20, ownership: ownership) { songs, label in
                await self.playerService.playQueue(songs, startingAt: 0, deferringSmartShuffleFill: false, intent: playbackIntent)
                return self.isCurrent(ownership) ? .done("Playing \(label ?? "\"\(songs[0].displayTitle)\"")") : .ignored
            }
        case let (.queue(query), _):
            HapticService.success()
            guard !query.text.isEmpty else { return .failed(String(localized: "Couldn't search for music")) }
            return await self.add(query, limit: 10, ownership: ownership) { songs, label in
                await self.enqueue(songs, label: label, ownership: ownership)
            }
        case let (.shuffleLikedSongs, .playback(playbackIntent)):
            HapticService.playback()
            return await self.shuffleLikedSongs(intent: playbackIntent, ownership: ownership)
        case (.play, _), (.shuffleLikedSongs, _):
            return .ignored
        }
    }

    func queueSummary() -> String {
        let queue = self.playerService.queue
        guard !queue.isEmpty else { return "Your queue is empty." }
        guard let activeIndex = self.playerService.activePlaybackQueueIndex else {
            return "Your queue has \(queue.count) tracks: \(Self.preview(queue))"
        }
        let index = min(max(activeIndex, 0), queue.count - 1)
        let current = queue[index]
        let intro = self.playerService.isPlaying ? "Now playing" : "Currently on"
        let summary = "\(intro) \"\(current.displayTitle)\" by \(Self.artist(of: current))."
        let upcoming = Array(queue[(index + 1)...])
        if !upcoming.isEmpty {
            return "\(summary) Up next: \(Self.preview(upcoming))"
        }
        return queue.count == 1 ? "\(summary) That's the only song in your queue." : "\(summary) That's the end of your queue."
    }

    private func ownership(for intent: MusicIntent, reservation: MusicPlaybackReservation) -> Ownership? {
        switch intent {
        case .queue where !self.playerService.queue.isEmpty:
            let mutation = reservation.queueMutation
            return self.playerService.acceptsQueueMutation(mutation) ? .queue(mutation) : nil
        case .control(.like), .control(.dislike):
            return self.playerService.acceptsMusicPlaybackReservation(reservation) ? .unowned : nil
        case .search, .inspectQueue:
            return .unowned
        case .control, .play, .queue, .shuffleLikedSongs:
            return self.playerService.claimMusicPlaybackIntent(reservation).map(Ownership.playback)
        }
    }

    private func isCurrent(_ ownership: Ownership) -> Bool {
        guard !Task.isCancelled else { return false }
        return switch ownership {
        case let .playback(intent): self.playerService.acceptsMusicPlaybackIntent(intent)
        case let .queue(mutation): self.playerService.acceptsQueueMutation(mutation)
        case .unowned: false
        }
    }

    private func perform(_ control: MusicIntent.Control) async -> String {
        switch control {
        case .pause, .resume, .skip, .previous:
            HapticService.playback()
        case .like, .dislike, .clearQueue, .shuffleQueue, .toggleShuffle:
            HapticService.toggle()
        }
        switch control {
        case .pause: await self.playerService.pause()
        case .resume: await self.playerService.resume()
        case .skip: await self.playerService.next()
        case .previous: await self.playerService.previous()
        case .like: self.playerService.likeCurrentTrack()
        case .dislike: self.playerService.dislikeCurrentTrack()
        case .clearQueue: self.playerService.clearQueue()
        case .shuffleQueue: self.playerService.shuffleQueue()
        case .toggleShuffle: self.playerService.toggleShuffle()
        }
        return switch control {
        case .pause: "Paused"
        case .resume: "Playing"
        case .skip: "Skipped"
        case .previous: "Playing previous track"
        case .like: "Liked!"
        case .dislike: "Disliked"
        case .clearQueue: "Queue cleared"
        case .shuffleQueue: "Queue shuffled"
        case .toggleShuffle: "Shuffle is now \(self.playerService.shuffleEnabled ? "on" : "off")"
        }
    }

    private func add(
        _ query: MusicIntent.Query,
        limit: Int,
        ownership: Ownership,
        apply: ([Song], String?) async -> Outcome
    ) async -> Outcome {
        do {
            let found = try await self.find(query, limit: limit)
            guard self.isCurrent(ownership) else { return .ignored }
            guard !found.songs.isEmpty else { return .failed("No songs found for \"\(query.text)\"") }
            return await apply(found.songs, found.label)
        } catch {
            guard self.isCurrent(ownership) else { return .ignored }
            DiagnosticsLogger.ai.error("Search failed: \(error.localizedDescription)")
            return .failed(String(localized: "Couldn't search for music"))
        }
    }

    private func shuffleLikedSongs(intent: MusicPlaybackIntent, ownership: Ownership) async -> Outcome {
        let songs = await self.likedSongs()
        guard self.isCurrent(ownership) else { return .ignored }
        guard !songs.isEmpty else { return .failed(String(localized: "Couldn't load your liked songs")) }
        await self.playerService.playQueue(songs.shuffled(), startingAt: 0, deferringSmartShuffleFill: false, intent: intent)
        return self.isCurrent(ownership) ? .done(String(localized: "Shuffling your liked songs")) : .ignored
    }

    private func likedSongs() async -> [Song] {
        guard let response = try? await self.client.getCollection(.playlist(.likedMusic)) else { return [] }
        let requiresAuth = response.detail.collection.requiresPersonalAccountForContinuations
        var songs = response.detail.tracks
        var token = response.continuationToken
        var seenTokens: Set<String> = []
        while let current = token, seenTokens.insert(current).inserted, !Task.isCancelled,
              let page = try? await self.client.getPlaylistContinuation(token: current, requiresAuth: requiresAuth)
        {
            songs += page.entries.map(\.song)
            token = page.continuationToken
        }
        var seenVideos: Set<String> = []
        return songs.filter { $0.isPlayable && seenVideos.insert($0.videoId).inserted }
    }

    private func enqueue(_ songs: [Song], label: String?, ownership: Ownership) async -> Outcome {
        guard self.playerService.queue.isEmpty else {
            self.playerService.appendToQueue(songs)
            return .done("Added \(label ?? "\(songs.count) songs") to queue")
        }
        guard case let .playback(intent) = ownership else { return .ignored }
        await self.playerService.playQueue(songs, startingAt: 0, deferringSmartShuffleFill: false, intent: intent)
        guard self.isCurrent(ownership) else { return .ignored }
        return .done("Playing \(label ?? "\"\(songs[0].displayTitle)\" and \(songs.count - 1) more")")
    }

    private func find(_ query: MusicIntent.Query, limit: Int) async throws -> Found {
        let finder = CuratedSongFinder(client: self.client)
        switch query.source {
        case let .moodsAndGenres(terms):
            let songs = await finder.moodsAndGenres(matching: terms)
            if !songs.isEmpty {
                return Found(songs: songs, label: query.description.isEmpty ? "curated playlist" : query.description)
            }
        case .charts:
            let songs = await finder.charts()
            if !songs.isEmpty {
                return Found(songs: songs, label: "top songs")
            }
        case .search:
            break
        }
        let songs = try await self.client.search(query.text, filter: .songs).songs
        return Found(songs: Array(songs.prefix(limit)), label: query.description.isEmpty ? nil : query.description)
    }

    private static func artist(of song: Song) -> String {
        song.displayArtists
    }

    private static func preview(_ songs: [Song]) -> String {
        let shown = songs.prefix(3).map { "\"\($0.displayTitle)\" by \(self.artist(of: $0))" }.joined(separator: ", ")
        return songs.count > 3 ? "\(shown), and \(songs.count - 3) more." : "\(shown)."
    }
}
