import Foundation
import FoundationModels

@available(macOS 26.0, *)
@Generable
struct CommandBarParseResult: Equatable {
    @Generable
    enum Action: String, CaseIterable {
        case play
        case queue
        case search
        case inspectQueue
        case shuffle
        case clearQueue
        case like
        case dislike
        case skip
        case previous
        case pause
        case resume
    }

    @Guide(description: "Action: play, queue, search, inspectQueue, shuffle, clearQueue, like, dislike, skip, previous, pause, or resume.")
    var action: Action

    @Guide(description: "Essential search subject for play, queue, or search actions. Keep only the key content words, not filler or command words. Empty for pure playback controls.")
    var subject: String

    @Guide(description: "Shuffle scope when action is shuffle: queue, likes for the liked songs or library, or empty if unspecified.")
    var shuffleScope: String

    @Guide(description: "Artist or band name only. Empty if not specified.")
    var artist: String

    @Guide(description: "Genre or style such as rock, jazz, pop, hip-hop, electronic, country, or indie. Empty if not specified.")
    var genre: String

    @Guide(description: "Mood or energy such as chill, upbeat, energetic, relaxing, sad, or groovy. Empty if not specified.")
    var mood: String

    @Guide(description: "Era such as 1960s, 1970s, 1980s, 1990s, 2000s, 2010s, 2020s, or classic. Empty if not specified.")
    var era: String

    @Guide(description: "Version such as acoustic, live, remix, instrumental, cover, unplugged, or remastered. Empty if not specified.")
    var version: String

    @Guide(description: "Activity such as workout, study, sleep, party, driving, cooking, focus, running, or yoga. Empty if not specified.")
    var activity: String

    func intent(for command: String) -> MusicIntent {
        switch self.action {
        case .play: self.playIntent(for: command)
        case .queue: .queue(MusicQueryResolver.resolve(self, command: command))
        case .search: .search(self.searchText(for: command))
        case .inspectQueue: .inspectQueue
        case .shuffle: CommandIntentParser.shuffleIntent(for: self.shuffleScope)
        case .clearQueue: .control(.clearQueue)
        case .like: .control(.like)
        case .dislike: .control(.dislike)
        case .skip: .control(.skip)
        case .previous: .control(.previous)
        case .pause: .control(.pause)
        case .resume: .control(.resume)
        }
    }

    private func playIntent(for command: String) -> MusicIntent {
        let query = MusicQueryResolver.resolve(self, command: command)
        return query.text.isEmpty && self.subject.isEmpty ? .control(.resume) : .play(query)
    }

    private func searchText(for command: String) -> String {
        let fallback = self.subject.isEmpty ? MusicQueryResolver.resolve(self, command: command).text : self.subject
        return (CommandIntentParser.explicitSearchQuery(from: command) ?? fallback).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
