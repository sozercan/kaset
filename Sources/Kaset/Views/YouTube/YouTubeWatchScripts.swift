import Foundation

enum YouTubeWatchScripts {
    static func clampedVolume(_ volume: Double) -> Double {
        volume.isFinite ? min(max(volume, 0), 1) : 1
    }

    static func clampedPlaybackRate(_ rate: Double) -> Double {
        rate.isFinite ? min(max(rate, 0.25), 2) : 1
    }

    static func bootstrap(volume: Double, seek: Double?, seekVideoId: String?) -> String {
        var script = """
        (function() {
            try {
                const key = '\(WebPlaybackDocumentGeneration.urlQueryKey)';
                const raw = new URLSearchParams(window.location.search).get(key)
                    || new URLSearchParams(window.location.hash.replace(/^#/, '')).get(key);
                const value = raw ? Number(raw) : Number.NaN;
                window.__kasetDocumentGeneration = Number.isSafeInteger(value) && value >= 0 ? value : -1;
            } catch (e) {
                window.__kasetDocumentGeneration = -1;
            }
        })();
        window.__kasetNativePausePending = false;
        window.__kasetTargetVolume = \(Self.clampedVolume(volume));
        \(YouTubeAudioGuardScript.source)
        """
        if let seek, seek.isFinite, seek >= 0 {
            let videoId = WebPlaybackDocumentGeneration.javaScriptStringLiteral(seekVideoId)
            script += "\nwindow.__kasetSeek = { target: \(seek), videoId: \(videoId) };"
        }
        return script
    }

    static func playbackRate(_ rate: Double) -> String {
        """
        (function() {
            'use strict';
            window.__kasetTargetPlaybackRate = \(self.clampedPlaybackRate(rate));
            function rate() {
                const value = window.__kasetTargetPlaybackRate;
                return typeof value === 'number' && Number.isFinite(value) ? value : 1;
            }
            function apply(media) {
                if (!media || typeof media.playbackRate !== 'number') { return; }
                try { if (Math.abs(media.playbackRate - rate()) > 0.001) { media.playbackRate = rate(); } } catch (e) {}
            }
            if (typeof window.__kasetApplyPlaybackRateToAllMedia !== 'function') {
                window.__kasetApplyPlaybackRateToAllMedia = function() {
                    const player = document.getElementById('movie_player');
                    try {
                        if (player && typeof player.setPlaybackRate === 'function'
                            && (typeof player.getPlaybackRate !== 'function'
                                || Math.abs(Number(player.getPlaybackRate()) - rate()) > 0.001)) {
                            player.setPlaybackRate(rate());
                        }
                    } catch (e) {}
                    if (typeof document.querySelectorAll === 'function') { document.querySelectorAll('video, audio').forEach(apply); }
                };
                if (typeof document.addEventListener === 'function') {
                    ['loadedmetadata', 'play', 'playing', 'ratechange'].forEach(function(name) {
                        document.addEventListener(name, function(event) { apply(event.target); }, true);
                    });
                }
            }
            window.__kasetApplyPlaybackRateToAllMedia();
        })();
        """
    }

    static let blackout = """
    (function() {
        const style = document.createElement('style');
        style.id = 'kaset-yt-blackout';
        style.textContent = 'html, body { background: #000 !important; } html *, body * { visibility: hidden !important; }';
        document.documentElement.appendChild(style);
    })();
    """

    static let revealInterstitial = """
    (function() {
        try { if (typeof window.__kasetStopYTExtraction === 'function') { window.__kasetStopYTExtraction(); } } catch (e) {}
        ['kaset-yt-blackout', 'kaset-yt-video-style'].forEach(function(id) {
            const style = document.getElementById(id);
            if (style && style.parentNode) { style.parentNode.removeChild(style); }
        });
    })();
    """

    static let fullscreenRedirect = """
    (function() {
        'use strict';
        const bridge = window.webkit.messageHandlers.youtubePlayer;
        function redirect() {
            const activation = window.navigator && window.navigator.userActivation;
            if (activation && !activation.isActive) {
                return Promise.reject(new TypeError('Full screen requires a user gesture'));
            }
            bridge.postMessage({ type: 'TOGGLE_FULLSCREEN', documentGeneration: window.__kasetDocumentGeneration });
            return Promise.resolve();
        }
        ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen'].forEach(function(name) {
            if (typeof Element.prototype[name] === 'function') { Element.prototype[name] = redirect; }
        });
    })();
    """

    static let refreshExtraction = "window.__kasetExtractVideo?.();"

    static let extraction = """
    (function() {
        'use strict';
        const css = `
            html, body, * { visibility: hidden !important; }
            .kaset-visible {
                visibility: visible !important; opacity: 1 !important; padding: 0 !important; margin: 0 !important;
                background: #000 !important; width: 100vw !important; height: 100vh !important;
                position: fixed !important; top: 0 !important; left: 0 !important; overflow: visible !important;
            }
            video.kaset-visible { z-index: 2147483647 !important; object-fit: contain !important; }
            .ytp-caption-window-container, .ytp-caption-window-container *, .caption-window, .caption-window * {
                visibility: visible !important; z-index: 2147483647 !important;
            }
            .caption-window.ytp-caption-window-bottom { bottom: 4% !important; top: auto !important; margin-bottom: 0 !important; }
            .ytp-chrome-bottom, .ytp-chrome-top, .ytp-gradient-bottom, .ytp-gradient-top, .ytp-ce-element,
            .ytp-cards-teaser, .ytp-pause-overlay, .ytp-endscreen-content { display: none !important; }
            html, body, #movie_player, #movie_player *, video { cursor: auto !important; }
            html, body { background: #000 !important; overflow: hidden !important; visibility: visible !important; }
        `;
        const state = { active: false, observer: null, markedObserver: null, marked: [], frame: null };
        function markAncestors() {
            const video = document.querySelector('#movie_player video') || document.querySelector('video');
            const chain = [];
            for (let node = video; node && node !== document.documentElement; node = node.parentElement) { chain.push(node); }
            if (chain.length === state.marked.length
                && chain.every((el, index) => el === state.marked[index] && el.classList.contains('kaset-visible'))) {
                return;
            }
            state.markedObserver?.disconnect();
            state.marked.forEach(function(el) {
                if (!chain.includes(el)) { el.classList.remove('kaset-visible'); }
            });
            chain.forEach(function(el) {
                if (!el.classList.contains('kaset-visible')) { el.classList.add('kaset-visible'); }
                state.markedObserver?.observe(el, { attributes: true, attributeFilter: ['class'] });
            });
            state.marked = chain;
        }
        function schedule() {
            if (!state.active || state.frame !== null) { return; }
            state.frame = requestAnimationFrame(function() {
                state.frame = null;
                if (state.active) { markAncestors(); }
            });
        }
        \(PlaybackAdDetectionScript.playerSignals)
        function onFirstFrame(event) {
            const video = event.target;
            if (window.__kasetSeek || !(window.__kasetDocumentGeneration > 0)
                || window.location.origin !== 'https://\(YouTubeWatchDocument.host)' || window.location.pathname !== '/watch'
                || video !== document.querySelector('#movie_player video') || !video.currentSrc
                || video.readyState < 2 || video.error || hasAdPlayerSignal()) { return; }
            const requested = new URLSearchParams(window.location.search).get('v');
            try {
                const data = document.getElementById('movie_player').getVideoData();
                if (requested && data && (data.video_id || data.videoId) === requested) {
                    window.__kasetExtractVideo();
                }
            } catch (e) {}
        }
        function stop() {
            document.removeEventListener('loadeddata', onFirstFrame, true);
            state.active = false;
            [state.observer, state.markedObserver].forEach(function(observer) { if (observer) { observer.disconnect(); } });
            state.observer = null;
            state.markedObserver = null;
            state.marked.forEach(function(el) { el.classList.remove('kaset-visible'); });
            state.marked = [];
            if (state.frame !== null && typeof cancelAnimationFrame === 'function') { cancelAnimationFrame(state.frame); }
            state.frame = null;
        }
        window.__kasetStopYTExtraction = stop;
        window.__kasetExtractVideo = function() {
            document.removeEventListener('loadeddata', onFirstFrame, true);
            let style = document.getElementById('kaset-yt-video-style');
            if (!style) {
                style = document.createElement('style');
                style.id = 'kaset-yt-video-style';
                document.head.appendChild(style);
            }
            if (style.textContent !== css) { style.textContent = css; }
            state.active = true;
            if (!state.observer && typeof MutationObserver === 'function' && (document.documentElement || document.body)) {
                state.observer = new MutationObserver(schedule);
                state.observer.observe(document.documentElement || document.body, { childList: true, subtree: true });
                state.markedObserver = new MutationObserver(function(records) {
                    if (records.some(record => !record.target.classList.contains('kaset-visible'))) { schedule(); }
                });
            }
            markAncestors();
            return { success: true };
        };
        document.addEventListener('loadeddata', onFirstFrame, true);
    })();
    """
}
