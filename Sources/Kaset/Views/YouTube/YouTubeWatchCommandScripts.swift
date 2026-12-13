import Foundation

enum YouTubeWatchCommandScripts {
    private static let video = "(document.querySelector('#movie_player video') || document.querySelector('video'))"

    private static func literal(_ value: String?) -> String {
        WebPlaybackDocumentGeneration.javaScriptStringLiteral(value)
    }

    static let play = """
    (function() {
        window.__kasetNativePausePending = false;
        const video = \(video);
        if (video && video.paused) { video.play(); }
    })();
    """

    static let pause = """
    (function() {
        window.__kasetNativePausePending = true;
        const video = \(video);
        if (video && !video.paused) { video.pause(); }
    })();
    """

    static let cancelSeek = "window.__kasetSeek = null; window.__kasetSeekGuard = null;"

    static let stop = "window.__kasetStopYTExtraction?.(); document.querySelector('video')?.pause()"

    static let showAirPlayPicker = """
    (function() {
        const video = \(video);
        if (video && typeof video.webkitShowPlaybackTargetPicker === 'function') { video.webkitShowPlaybackTargetPicker(); }
    })();
    """

    static func seek(to time: Double) -> String {
        "(function() { const video = \(self.video); if (video) { video.currentTime = \(time); } })();"
    }

    static func recoverySeek(token: UInt64, target: Double, videoId: String?) -> String {
        """
        (function() {
            if (window.__kasetDocumentGeneration !== \(token)) { return false; }
            window.__kasetSeekGuard = null;
            window.__kasetSeek = { target: \(target), videoId: \(self.literal(videoId)) };
            const video = \(self.video);
            if (video && typeof window.__kasetApplySeek === 'function') { window.__kasetApplySeek(video); }
            return true;
        })();
        """
    }

    static func volume(_ volume: Double) -> String {
        """
        window.__kasetTargetVolume = \(YouTubeWatchScripts.clampedVolume(volume));
        if (typeof window.__kasetApplyTargetVolumeToAllMedia === 'function') { window.__kasetApplyTargetVolumeToAllMedia(); }
        """
    }

    static let mediaOptions = """
    (function() {
        const player = document.getElementById('movie_player');
        if (!player) { return '{}'; }
        function attempt(read, fallback) { try { return read(); } catch (e) { return fallback; } }
        function text(value) {
            if (!value) { return ''; }
            if (typeof value === 'string') { return value; }
            if (value.simpleText) { return value.simpleText; }
            return Array.isArray(value.runs) ? value.runs.map(function(run) { return run.text || ''; }).join('') : '';
        }
        function unique(items, key) {
            const seen = new Set();
            return items.filter(function(item) {
                if (!item[key] || !item.name || seen.has(item[key])) { return false; }
                seen.add(item[key]);
                return true;
            });
        }
        attempt(function() { player.loadModule('captions'); });
        const response = attempt(function() { return player.getPlayerResponse(); }) || window.ytInitialPlayerResponse;
        const renderer = response && response.captions && response.captions.playerCaptionsTracklistRenderer;
        let captions = attempt(function() { return player.getOption('captions', 'tracklist'); }) || [];
        if (!captions.length) { captions = (renderer && renderer.captionTracks) || []; }
        const caption = attempt(function() { return player.getOption('captions', 'track'); });
        function audioInfo(track) { return attempt(function() { return track.getLanguageInfo(); }) || {}; }
        const audio = attempt(function() { return player.getAvailableAudioTracks(); }) || [];
        return JSON.stringify({
            captions: unique(captions.map(function(track) {
                const code = track.vssId || track.languageCode || '';
                return { code: code, name: text(track.displayName) || text(track.name) || track.languageName || code };
            }), 'code'),
            caption: (caption && (caption.vssId || caption.languageCode)) || '',
            qualities: attempt(function() { return player.getAvailableQualityLevels(); }) || [],
            quality: attempt(function() { return player.getPlaybackQuality(); }) || '',
            audioTracks: unique(audio.map(function(track) {
                const info = audioInfo(track);
                return { id: info.id || '', name: info.name || info.id || '', isDefault: !!info.isDefault, isAutoDubbed: !!info.isAutoDubbed };
            }), 'id'),
            audioTrack: audioInfo(attempt(function() { return player.getAudioTrack(); })).id || ''
        });
    })();
    """

    static func captionTrack(_ languageCode: String?) -> String {
        guard let languageCode else {
            return """
            (function() {
                const player = document.getElementById('movie_player');
                if (!player) { return; }
                try { player.setOption('captions', 'track', {}); } catch (e) {}
                try { player.unloadModule('captions'); } catch (e) {}
            })();
            """
        }
        return """
        (function() {
            const player = document.getElementById('movie_player');
            if (!player) { return; }
            const requested = \(Self.literal(languageCode));
            let tracks = [];
            try { tracks = player.getOption('captions', 'tracklist') || []; } catch (e) {}
            if (!tracks.length) {
                let response = null;
                try { response = player.getPlayerResponse(); } catch (e) {}
                response = response || window.ytInitialPlayerResponse;
                const renderer = response && response.captions && response.captions.playerCaptionsTracklistRenderer;
                tracks = (renderer && renderer.captionTracks) || [];
            }
            const selected = tracks.find(function(track) {
                return track && (track.vssId === requested || track.languageCode === requested);
            }) || (requested.indexOf('.') !== -1 ? { vssId: requested } : { languageCode: requested });
            try { player.loadModule('captions'); } catch (e) {}
            try { player.setOption('captions', 'track', selected); } catch (e) {
                try { player.setOption('captions', 'track', { languageCode: requested }); } catch (e2) {}
            }
        })();
        """
    }

    static func quality(_ level: String) -> String {
        let level = Self.literal(level)
        return """
        (function() {
            const player = document.getElementById('movie_player');
            if (!player) { return; }
            try { player.setPlaybackQualityRange(\(level), \(level)); } catch (e) {
                try { player.setPlaybackQuality(\(level)); } catch (e2) {}
            }
        })();
        """
    }

    static func audioTrack(_ id: String) -> String {
        """
        (function() {
            try {
                const player = document.getElementById('movie_player');
                const requested = \(self.literal(id));
                const match = (player.getAvailableAudioTracks() || []).find(function(track) {
                    try { return track.getLanguageInfo().id === requested; } catch (e) { return false; }
                });
                if (match) { player.setAudioTrack(match); }
            } catch (e) {}
        })();
        """
    }

    static func storyboardSpec(expectedVideoId: String?) -> String {
        """
        (function() {
            try {
                const expected = \(self.literal(expectedVideoId ?? ""));
                const player = document.getElementById('movie_player');
                let response = player && typeof player.getPlayerResponse === 'function' ? player.getPlayerResponse() : null;
                if (!response || !response.storyboards) { response = window.ytInitialPlayerResponse; }
                if (!response || !response.storyboards) { return ''; }
                const responseId = response.videoDetails && response.videoDetails.videoId;
                if (expected && responseId && responseId !== expected) { return ''; }
                const renderer = response.storyboards.playerStoryboardSpecRenderer
                    || response.storyboards.playerLiveStoryboardSpecRenderer;
                return (renderer && renderer.spec) || '';
            } catch (e) { return ''; }
        })();
        """
    }
}
