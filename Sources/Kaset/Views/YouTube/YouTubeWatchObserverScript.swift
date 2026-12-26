import Foundation

enum YouTubeWatchObserverScript {
    static let source = """
    (function() {
        'use strict';
        const bridge = window.webkit.messageHandlers.youtubePlayer;
        const REARM_EVENTS = ['play', 'playing', 'seeked', 'loadedmetadata', 'canplay'];
        const EVENTS = REARM_EVENTS.concat(['pause', 'durationchange', 'waiting', 'error', 'timeupdate']);
        let lastUpdate = 0;
        let trailing = null;
        let attachTimer = null;
        let retries = 0;
        \(PlaybackAdDetectionScript.detection)
        \(PlaybackAdDetectionScript.observation)
        const refreshAdObserver = observeAdStateChanges(function() { sendUpdate(true); });

        function videoEl() {
            return document.querySelector('#movie_player video') || document.querySelector('video');
        }
        function videoData() {
            const player = document.getElementById('movie_player');
            try { return player && typeof player.getVideoData === 'function' ? player.getVideoData() : null; } catch (e) { return null; }
        }
        function currentVideoId() {
            const data = videoData();
            return (data && (data.video_id || data.videoId)) || '';
        }
        function now() {
            return typeof performance !== 'undefined' && Number.isFinite(performance.timeOrigin)
                && typeof performance.now === 'function' ? performance.timeOrigin + performance.now() : Date.now();
        }
        function post(message) {
            message.documentGeneration = window.__kasetDocumentGeneration;
            message.eventIssuedAtMilliseconds = now();
            bridge.postMessage(message);
        }
        function bindIdentity(video, reload) {
            const source = video.currentSrc || video.src || '';
            const pending = window.__kasetSeek;
            const videoId = currentVideoId() || (pending && pending.videoId) || '';
            if (reload || video.__kasetBoundSource !== source) {
                video.__kasetBoundSource = source;
                video.__kasetBoundVideoId = videoId;
            } else if (!video.__kasetBoundVideoId) {
                video.__kasetBoundVideoId = videoId;
            }
        }
        function sendUpdate(force) {
            const video = videoEl();
            if (!video) { return; }
            bindIdentity(video, false);
            applySeek(video);
            const elapsed = Date.now() - lastUpdate;
            if (!force && elapsed < 1000) {
                if (!trailing && !video.paused && !video.ended) {
                    trailing = setTimeout(function() { trailing = null; sendUpdate(true); }, 1000 - elapsed);
                }
                return;
            }
            if (trailing) { clearTimeout(trailing); trailing = null; }
            lastUpdate = Date.now();
            const ready = !!(video.currentSrc && video.readyState >= 1);
            const data = videoData();
            post({
                type: 'STATE_UPDATE',
                isPlaying: !video.paused && !video.ended,
                progress: video.currentTime || 0,
                duration: video.duration && isFinite(video.duration) ? video.duration : null,
                hasReadyMedia: ready,
                hasMediaError: !!video.error,
                videoId: currentVideoId(),
                boundVideoId: video.__kasetBoundVideoId || '',
                title: (data && data.title) || document.title.replace(/ - YouTube$/, ''),
                isAd: isAdShowing(),
                isLive: !!((data && data.isLive === true) || (ready && !isFinite(video.duration))),
                nativePausePending: window.__kasetNativePausePending === true
            });
        }
        function sameMedia(seek) {
            return seek.video === videoEl() && seek.video.currentSrc === seek.source;
        }
        function landed(seek) {
            return sameMedia(seek) && !seek.video.seeking && Math.abs(seek.video.currentTime - seek.resolved) <= 1.5;
        }
        function attemptSeek(seek) {
            seek.attempts += 1;
            const attempt = seek.attempts;
            try { seek.video.currentTime = seek.resolved; } catch (e) {}
            setTimeout(function() { if (seek.attempts === attempt) { settleSeek(seek, false); } }, 1500);
        }
        function settleSeek(seek, fromEvent) {
            if (window.__kasetSeek !== seek) { return; }
            const ok = landed(seek);
            if (!ok && fromEvent) { return; }
            if (!ok && seek.attempts < 3 && sameMedia(seek)) { attemptSeek(seek); return; }
            window.__kasetSeek = null;
            if (ok) {
                window.__kasetSeekGuard = seek;
                setTimeout(function() { if (window.__kasetSeekGuard === seek) { window.__kasetSeekGuard = null; } }, 1500);
            }
            post({ type: 'SEEK_RESULT', videoId: seek.videoId || '', target: seek.target, applied: ok });
            sendUpdate(true);
        }
        function applySeek(video) {
            const seek = window.__kasetSeek;
            if (!seek || seek.video || isAdShowing() || !video.currentSrc || video.readyState < 1) { return; }
            if (seek.videoId && (video.__kasetBoundVideoId || '') !== seek.videoId) { return; }
            if (!video.seekable || video.seekable.length === 0) { return; }
            const last = video.seekable.length - 1;
            seek.video = video;
            seek.source = video.currentSrc;
            seek.attempts = 0;
            seek.resolved = video.duration && isFinite(video.duration)
                ? Math.min(Math.max(seek.target, 0), video.duration)
                : Math.min(Math.max(seek.target, video.seekable.start(0)), video.seekable.end(last));
            attemptSeek(seek);
        }
        window.__kasetApplySeek = applySeek;
        function checkSeek(video) {
            const seek = window.__kasetSeek;
            if (seek && seek.video === video) { settleSeek(seek, true); }
            const guard = window.__kasetSeekGuard;
            if (guard && sameMedia(guard) && !video.seeking && video.currentTime < guard.resolved - 1.5) {
                window.__kasetSeekGuard = null;
                try { video.currentTime = guard.resolved; } catch (e) {}
            }
        }
        function onEvent(event) {
            const video = event.currentTarget || videoEl();
            if (!video) { return; }
            if (event.type === 'pause') { window.__kasetNativePausePending = false; }
            bindIdentity(video, event.type === 'loadedmetadata');
            if (!video.ended && REARM_EVENTS.indexOf(event.type) !== -1) { video.__kasetEndedReported = false; }
            if ((event.type === 'play' || event.type === 'playing') && typeof window.__kasetApplyTargetVolume === 'function') {
                window.__kasetApplyTargetVolume(video);
            }
            checkSeek(video);
            sendUpdate(event.type !== 'timeupdate');
        }
        function onEnded(event) {
            const video = event.currentTarget;
            sendUpdate(true);
            if (video !== videoEl() || !video.ended || video.__kasetEndedReported === true) { return; }
            video.__kasetEndedReported = true;
            post({ type: 'VIDEO_ENDED', videoId: video.__kasetBoundVideoId || currentVideoId(), isAd: isAdShowing() });
        }
        function disableAutonav() {
            try {
                const toggle = document.querySelector('.ytp-autonav-toggle-button');
                if (toggle && toggle.getAttribute('aria-checked') === 'true') { toggle.click(); }
            } catch (e) {}
        }
        function attach() {
            refreshAdObserver();
            disableAutonav();
            const video = videoEl();
            if (!video) { return false; }
            const videoId = currentVideoId();
            if (video.__kasetAttached) {
                applySeek(video);
                if (videoId && video.__kasetAttachedVideoId !== videoId) {
                    video.__kasetAttachedVideoId = videoId;
                    sendUpdate(true);
                }
                return true;
            }
            video.__kasetAttached = true;
            video.__kasetAttachedVideoId = videoId;
            video.__kasetEndedReported = false;
            EVENTS.forEach(function(name) { video.addEventListener(name, onEvent); });
            video.addEventListener('ended', onEnded);
            video.addEventListener('volumechange', function() {
                if (typeof window.__kasetApplyTargetVolume === 'function') { window.__kasetApplyTargetVolume(video); }
            });
            bindIdentity(video, video.readyState >= 1);
            sendUpdate(true);
            return true;
        }
        const root = document.documentElement || document.body;
        const observing = typeof MutationObserver === 'function' && !!root;
        function attachWithRetry() {
            if (attach() || observing || retries >= 20) { return; }
            retries += 1;
            setTimeout(attachWithRetry, 500);
        }
        if (observing) {
            new MutationObserver(function() {
                if (attachTimer) { return; }
                attachTimer = setTimeout(function() { attachTimer = null; attach(); }, 100);
            }).observe(root, { childList: true, subtree: true });
        }
        if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', attachWithRetry);
        } else {
            attachWithRetry();
        }
    })();
    """
}
