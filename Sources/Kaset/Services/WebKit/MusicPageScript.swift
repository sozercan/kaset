import Foundation

enum MusicPageScript {
    struct Preferences: Equatable {
        var volume: Double
        var useNextPrev: Bool
        var audioQuality: SettingsManager.PlaybackAudioQuality
    }

    static func literal(_ json: JSON) -> String {
        (try? json.data()).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    static func loadLiteral(_ load: MusicWebLoad?) -> String {
        self.literal(.object([
            "token": .string(load?.token ?? ""),
            "playing": .bool(load?.wantsPlayback ?? false),
        ]))
    }

    static func clampedVolume(_ volume: Double) -> Double {
        volume.isFinite ? min(max(volume, 0), 1) : 1
    }

    static func bootstrap(load: MusicWebLoad?, preferences: Preferences) -> String {
        """
        window.__kasetLoad = \(self.loadLiteral(load));
        window.__kasetTargetVolume = \(self.clampedVolume(preferences.volume));
        \(self.preferences(preferences))
        document.addEventListener('play', function(event) {
            if (window.__kasetLoad && window.__kasetLoad.playing) return;
            try { event.target.pause(); } catch (_) {}
        }, true);
        """
    }

    static func preferences(_ preferences: Preferences) -> String {
        """
        window.__kasetUseNextPrev = \(preferences.useNextPrev);
        window.__kasetPlaybackAudioQuality = '\(preferences.audioQuality.rawValue)';
        window.__kasetRefreshMediaControlStyle?.();
        window.__kasetApplyPlaybackAudioQuality?.();
        """
    }

    static let play = """
    if (window.__kasetLoad) window.__kasetLoad.playing = true;
    window.__kaset?.play();
    """

    static let pause = """
    if (window.__kasetLoad) window.__kasetLoad.playing = false;
    window.__kasetAudioOutput?.stop();
    document.querySelectorAll('video, audio').forEach(function(media) {
        try { media.pause(); } catch (_) {}
    });
    """

    static func seek(to time: TimeInterval) -> String {
        let safeTime = time.isFinite ? max(time, 0) : 0
        return "(function() { const video = document.querySelector('video'); if (video) video.currentTime = \(safeTime); })();"
    }

    static func setVolume(_ volume: Double) -> String {
        "window.__kasetTargetVolume = \(self.clampedVolume(volume)); window.__kaset?.enforceVolume();"
    }

    static func click(_ control: String) -> String {
        """
        (function() {
            \(MusicPlayerLookupScript.source)
            const button = __kasetBarElement('\(control)');
            if (button) button.click();
        })();
        """
    }

    static let showAirPlayPicker = """
    (function() {
        const video = document.querySelector('video');
        if (video && typeof video.webkitShowPlaybackTargetPicker === 'function') video.webkitShowPlaybackTargetPicker();
    })();
    """

    static let tearDown = """
    window.__kasetAirPlayNavigationRetry?.cancel();
    \(pause)
    """
}
