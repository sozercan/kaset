import Foundation
import Testing
@testable import Kaset

@MainActor
final class ScrobbleHarness {
    @MainActor
    final class Clock {
        var now = Date()
    }

    let player = PlayerService()
    let service = MockScrobbleService()
    let youTube = MockYouTubeClient()
    let settings: SettingsManager
    let clock = Clock()
    let coordinator: ScrobblingCoordinator
    private let suiteName = "ScrobbleHarness-\(UUID().uuidString)"
    private let directory = FileManager.default.temporaryDirectory.appending(path: "ScrobbleHarness-\(UUID().uuidString)")

    init(usesParser: Bool = false, configure: ((inout ScrobblingCoordinator.Options) -> Void)? = nil) throws {
        let defaults = try #require(UserDefaults(suiteName: self.suiteName))
        self.settings = SettingsManager(defaults: defaults)
        self.settings.setServiceEnabled("Mock", true)
        var options = ScrobblingCoordinator.Options(
            queue: ScrobbleQueue(directory: self.directory),
            unknownDurationParseDelay: .milliseconds(20),
            mixParseTimeout: .seconds(5),
            flushDelay: .seconds(3600)
        )
        options.now = { [clock] in clock.now }
        configure?(&options)
        self.coordinator = ScrobblingCoordinator(
            playerService: self.player,
            services: [self.service],
            mixTracklistParser: usesParser ? MixTracklistParser(youTubeClient: self.youTube) : nil,
            settingsManager: self.settings,
            options: options
        )
        self.coordinator.startMonitoring()
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: self.suiteName)
        try? FileManager.default.removeItem(at: self.directory)
    }

    var queuedTitles: [String] {
        self.coordinator.queue.pendingTracks.map(\.title)
    }

    func start(_ song: Song, playerDuration: TimeInterval = 0, observe: Bool = true) {
        self.player.currentTrack = song
        if observe {
            self.player.recordPlaybackStateObservation(videoId: song.videoId)
        }
        self.player.duration = playerDuration
        self.player.progress = 0
        self.player.state = .playing
        self.coordinator.pollPlayerState()
    }

    func play(seconds: Int, isPlaying: Bool = true) {
        self.player.state = isPlaying ? .playing : .paused
        for _ in 0 ..< seconds {
            self.clock.now += 1
            self.player.progress += 1
            self.coordinator.pollPlayerState()
        }
    }

    func seek(to progress: TimeInterval) {
        self.clock.now += 1
        self.player.progress = progress
        self.coordinator.pollPlayerState()
    }

    func waitUntil(_ condition: @MainActor () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    static func song(_ id: String, title: String? = nil, duration: TimeInterval?) -> Song {
        TestFixtures.makeSong(id: id, title: title ?? id, artistName: "Artist", duration: duration)
    }

    static func chapters(_ count: Int, length: TimeInterval) -> WatchNextData {
        WatchNextData(
            videoTitle: "Mix",
            viewCountText: nil,
            publishedText: nil,
            channel: nil,
            related: [],
            chapters: (0 ..< count).map { index in
                YouTubeChapter(
                    videoId: "mix",
                    title: "DJ \(index) - Track \(index)",
                    startTime: TimeInterval(index) * length,
                    endTime: TimeInterval(index + 1) * length,
                    timeText: nil,
                    thumbnailURL: nil
                )
            }
        )
    }
}
