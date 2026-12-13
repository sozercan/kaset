import Foundation

enum SmartShuffle {
    struct Config: Equatable {
        var isEnabled: Bool
        var suggestEveryN: Int
        var burst: Int
        var suggestionsAhead: Int

        @MainActor static var current: Config {
            let settings = SettingsManager.shared
            return Config(
                isEnabled: settings.smartShuffleEnabled,
                suggestEveryN: settings.smartShuffleSuggestEveryN,
                burst: settings.smartShuffleBurst,
                suggestionsAhead: settings.smartShuffleSuggestionsAhead
            )
        }
    }

    static func resolvedMode(_ mode: MusicShuffleMode, smartShuffleEnabled: Bool) -> MusicShuffleMode {
        mode == .smart && !smartShuffleEnabled ? .on : mode
    }

    static func dedupeSuggestions(_ candidates: [Song], against existingIds: Set<String>) -> [Song] {
        var seen = existingIds
        return candidates.filter { $0.isPlayable && seen.insert($0.videoId).inserted }
    }

    static func nextSuggestionSlot(
        in entries: [QueueEntry],
        afterIndex currentIndex: Int,
        everyN: Int,
        exhaustedSeeds: Set<String>
    ) -> Int? {
        guard everyN > 0 else { return nil }
        var originalsSinceSuggestion = 0
        for index in max(currentIndex, 0) ..< entries.count {
            guard entries[index].source != .suggested else {
                originalsSinceSuggestion = 0
                continue
            }
            originalsSinceSuggestion += 1
            guard originalsSinceSuggestion >= everyN else { continue }
            let followedBySuggestion = entries[safe: index + 1]?.source == .suggested
            if index + 1 > currentIndex, !followedBySuggestion, !exhaustedSeeds.contains(entries[index].song.videoId) {
                return index
            }
            originalsSinceSuggestion = 0
        }
        return nil
    }
}
