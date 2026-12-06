import Foundation
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.service))
@MainActor
struct NowPlayingTextExportTests {
    private struct TestSettings {
        let settings: SettingsManager
        let defaults: UserDefaults
        let suiteName: String
    }

    private func makeSettings() throws -> TestSettings {
        let suiteName = "NowPlayingTextExportTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        return TestSettings(settings: SettingsManager(defaults: defaults), defaults: defaults, suiteName: suiteName)
    }

    private func makeSnapshot(
        title: String = "Test Song",
        artist: String = "Test Artist",
        album: String = "Test Album",
        duration: TimeInterval? = 215,
        state: String = "Playing",
        source: String = "Music",
        url: String = "https://music.youtube.com/watch?v=test-video-id"
    ) -> NowPlayingTrackSnapshot {
        NowPlayingTrackSnapshot(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            state: state,
            source: source,
            url: url
        )
    }

    @Test("Default template renders artist and title")
    func defaultTemplate() {
        let output = NowPlayingTextTemplate.render("", snapshot: self.makeSnapshot())
        #expect(output == " Test Artist - Test Song ")
    }

    @Test("All placeholders are substituted")
    func allPlaceholders() {
        let template = "{title}|{artist}|{album}|{duration}|{state}|{source}|{url}"
        let output = NowPlayingTextTemplate.render(template, snapshot: self.makeSnapshot())
        #expect(output == " Test Song|Test Artist|Test Album|3:35|Playing|Music|https://music.youtube.com/watch?v=test-video-id ")
    }

    @Test("Unknown placeholders are left untouched")
    func unknownPlaceholder() {
        let output = NowPlayingTextTemplate.render("{title} {unknown}", snapshot: self.makeSnapshot())
        #expect(output == " Test Song {unknown} ")
    }

    @Test("Literal backslash-n becomes a newline")
    func newlineEscape() {
        let output = NowPlayingTextTemplate.render("{artist}\\n{title}", snapshot: self.makeSnapshot())
        #expect(output == " Test Artist\nTest Song ")
    }

    @Test("Missing album and artist render as empty strings")
    func emptyFields() {
        let snapshot = self.makeSnapshot(artist: "", album: "")
        let output = NowPlayingTextTemplate.render("{artist}|{album}", snapshot: snapshot)
        #expect(output == " | ")
    }

    @Test("Duration formatting")
    func durations() {
        #expect(NowPlayingTextTemplate.formatDuration(nil).isEmpty)
        #expect(NowPlayingTextTemplate.formatDuration(0).isEmpty)
        #expect(NowPlayingTextTemplate.formatDuration(65) == "1:05")
        #expect(NowPlayingTextTemplate.formatDuration(3725) == "1:02:05")
    }

    @Test("Duration falls back to the song duration when playback has none")
    func snapshotUsesPlaybackDuration() throws {
        let service = try NowPlayingTextExportService(settings: self.makeSettings().settings)
        let player = PlayerService()
        player.currentTrack = TestFixtures.makeSong(duration: 180)
        player.state = .playing
        service.configure(playerService: player)

        let snapshot = service.currentSnapshot()
        #expect(snapshot?.duration == 180)
        #expect(snapshot?.artist == "Test Artist")
        #expect(snapshot?.url.contains("test-video-id") == true)
    }

    @Test("Nothing is rendered before a track is playing")
    func idleSnapshotIsNil() throws {
        let service = try NowPlayingTextExportService(settings: self.makeSettings().settings)
        let player = PlayerService()
        service.configure(playerService: player)
        #expect(service.currentSnapshot() == nil)
    }

    @Test("Contents respect the enabled switch and the clear-on-stop setting")
    func contentsRespectSettings() throws {
        let testSettings = try self.makeSettings()
        defer { UserDefaults().removePersistentDomain(forName: testSettings.suiteName) }
        let settings = testSettings.settings
        let service = NowPlayingTextExportService(settings: settings)

        settings.nowPlayingTextExportTemplate = "{title}"

        settings.nowPlayingTextExportEnabled = false
        #expect(service.contents(for: self.makeSnapshot()).isEmpty)

        settings.nowPlayingTextExportEnabled = true
        settings.nowPlayingTextExportClearOnStop = true
        #expect(service.contents(for: nil).isEmpty)

        settings.nowPlayingTextExportClearOnStop = false
        #expect(service.contents(for: nil).isEmpty)
        #expect(service.contents(for: self.makeSnapshot()) == " Test Song ")
    }

    @Test("Playback state maps to readable text")
    func stateText() {
        #expect(NowPlayingTextExportService.stateText(for: .playing) == "Playing")
        #expect(NowPlayingTextExportService.stateText(for: .paused) == "Paused")
        #expect(NowPlayingTextExportService.stateText(for: .idle) == "Stopped")
        #expect(NowPlayingTextExportService.stateText(for: .ended) == "Stopped")
    }

    @Test("Writing a selected file updates its contents on disk")
    func writesFileToDisk() throws {
        let testSettings = try self.makeSettings()
        let settings = testSettings.settings
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NowPlayingTextExportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("now-playing.txt")
        try "".write(to: fileURL, atomically: true, encoding: .utf8)
        let bookmark = try fileURL.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )

        settings.nowPlayingTextExportEnabled = true
        settings.nowPlayingTextExportTemplate = "{artist} - {title}"
        settings.nowPlayingTextExportBookmark = bookmark

        let service = NowPlayingTextExportService(settings: settings)
        let player = PlayerService()
        player.currentTrack = TestFixtures.makeSong(title: "Song A", artistName: "Artist A")
        player.state = .playing
        service.configure(playerService: player)
        service.refresh()

        #expect(FileManager.default.fileExists(atPath: fileURL.path))
        #expect(try String(contentsOf: fileURL, encoding: .utf8) == " Artist A - Song A ")

        player.currentTrack = TestFixtures.makeSong(id: "second", title: "Song B", artistName: "Artist B")
        service.writeNowPlayingFile()
        #expect(try String(contentsOf: fileURL, encoding: .utf8) == " Artist B - Song B ")
    }

    @Test("Rendered text is padded so scrolling overlays do not run words together")
    func paddedForScrolling() {
        #expect(NowPlayingTextTemplate.paddedForScrolling("Artist - Title") == " Artist - Title ")
        #expect(NowPlayingTextTemplate.paddedForScrolling("").isEmpty)
        #expect(NowPlayingTextTemplate.paddedForScrolling("\n").isEmpty)
        #expect(NowPlayingTextTemplate.paddedForScrolling(" \n ").isEmpty)
    }

    @Test("Selecting a file that does not exist yet creates it")
    func createsMissingFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NowPlayingTextExportTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("now-playing.txt")
        #expect(!NowPlayingTextExportService.fileExists(at: fileURL))

        try NowPlayingTextExportService.createFileIfNeeded(at: fileURL)

        #expect(NowPlayingTextExportService.fileExists(at: fileURL))
        #expect(try String(contentsOf: fileURL, encoding: .utf8).isEmpty)
    }

    @Test("Settings default to disabled with the default template")
    func settingsDefaults() throws {
        let settings = try self.makeSettings().settings
        #expect(settings.nowPlayingTextExportEnabled == false)
        #expect(settings.nowPlayingTextExportClearOnStop == true)
        #expect(settings.nowPlayingTextExportTemplate == NowPlayingTextTemplate.defaultTemplate)
        #expect(settings.nowPlayingTextExportBookmark == nil)
    }

    @Test("Settings persist to user defaults")
    func settingsPersistence() throws {
        let testSettings = try self.makeSettings()
        let settings = testSettings.settings
        let defaults = testSettings.defaults
        settings.nowPlayingTextExportEnabled = true
        settings.nowPlayingTextExportTemplate = "{artist}"
        settings.nowPlayingTextExportClearOnStop = false

        let restored = SettingsManager(defaults: defaults)
        #expect(restored.nowPlayingTextExportEnabled == true)
        #expect(restored.nowPlayingTextExportTemplate == "{artist}")
        #expect(restored.nowPlayingTextExportClearOnStop == false)
    }
}
