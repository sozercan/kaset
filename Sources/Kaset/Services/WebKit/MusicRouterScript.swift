enum MusicRouterScript {
    static func navigate(to load: MusicWebLoad) -> String {
        """
        (function(videoId, load) {
            const app = document.querySelector('ytmusic-app');
            const controller = app && (app.polymerController || app.inst);
            const resolveCommand = app && typeof app.resolveCommand === 'function'
                ? command => app.resolveCommand(command)
                : controller && typeof controller.handleNavigationEndpoint === 'function'
                    ? command => controller.handleNavigationEndpoint(command)
                    : null;
            if (!resolveCommand) return false;
            const previousRetry = window.__kasetAirPlayNavigationRetry;
            previousRetry?.cancel();
            window.__kasetCleanStart?.finish();
            window.__kasetLoad = load;
            const video = document.querySelector('video');
            if (video && !video.paused) video.pause();
            if (load.playing) window.__kasetAudioOutput?.prepare();
            const player = document.querySelector('ytmusic-player');
            const api = (player && player.playerApi) || document.getElementById('movie_player');
            const navigate = () => resolveCommand({ watchEndpoint: { videoId: videoId } });
            \(PlaybackAdDetectionScript.detection)
            \(self.airPlayRetry)
            \(self.cleanStart)
            try {
                navigate();
                return true;
            } catch (_) {
                window.__kasetCleanStart?.finish();
                window.__kasetAirPlayNavigationRetry?.cancel();
                return false;
            }
        })(\(MusicPageScript.literal(.string(load.videoId))), \(MusicPageScript.loadLiteral(load)));
        """
    }

    private static let airPlayRetry = """
    (function() {
        const supported = api && ['getVideoData', 'getPlayerState', 'addEventListener', 'removeEventListener']
            .every(name => typeof api[name] === 'function');
        if (!video || !supported || !(video.webkitCurrentPlaybackTargetIsWireless || previousRetry)) return;
        let timer = null;
        let unstartedAt = null;
        let failedAt = null;
        const retry = { cancel: cancel };
        function cancel() {
            clearTimeout(timer);
            api.removeEventListener('onStateChange', onState);
            api.removeEventListener('onError', onError);
            if (window.__kasetAirPlayNavigationRetry === retry) window.__kasetAirPlayNavigationRetry = null;
        }
        function isUnstarted() {
            if (video !== document.querySelector('video') || video.readyState !== 0 || isAdShowing()) return false;
            try {
                const data = api.getVideoData();
                return !!data && (data.video_id || data.videoId) === videoId && api.getPlayerState() === -1;
            } catch (_) {
                return false;
            }
        }
        function observe() {
            clearTimeout(timer);
            if (window.__kasetLoad !== load) return cancel();
            let delay = 250;
            if (isUnstarted()) {
                const now = performance.now();
                if (unstartedAt === null) unstartedAt = now;
                const retryAt = Math.min(unstartedAt + 1000, failedAt === null ? Infinity : failedAt + 250);
                if (now >= retryAt) {
                    cancel();
                    try { navigate(); } catch (_) {}
                    return;
                }
                delay = Math.min(delay, retryAt - now);
            } else {
                unstartedAt = null;
                failedAt = null;
            }
            timer = setTimeout(observe, delay);
        }
        function onState(event) {
            const state = typeof event === 'number' ? event : event && event.data;
            if (state === 1) return cancel();
            if (state === -1) observe();
        }
        function onError(event) {
            const code = typeof event === 'number' ? event : event && event.data;
            if (code !== 150 || !isUnstarted()) return;
            if (failedAt === null) failedAt = performance.now();
            observe();
        }
        window.__kasetAirPlayNavigationRetry = retry;
        api.addEventListener('onStateChange', onState);
        api.addEventListener('onError', onError);
        window.addEventListener('pagehide', cancel, { once: true });
        timer = setTimeout(observe, 250);
    })();
    """

    private static let cleanStart = """
    (function() {
        const descriptor = typeof HTMLMediaElement === 'function'
            && Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'muted');
        if (!video || !descriptor || video.muted) return;
        const state = { finish: finish };
        window.__kasetCleanStart = state;
        const deadline = setTimeout(finish, 4000);
        let requestedMuted = false;
        Object.defineProperty(video, 'muted', {
            configurable: true,
            get: () => requestedMuted,
            set: value => { requestedMuted = !!value; }
        });
        descriptor.set.call(video, true);
        function rewindOnceAudible() {
            if (window.__kasetCleanStart !== state) return;
            let currentId = null;
            try {
                const data = api && api.getVideoData();
                currentId = data && (data.video_id || data.videoId);
            } catch (_) {}
            if (currentId !== videoId || isAdShowing() || video.currentTime < 0.25) return;
            if (video.currentTime > 1.5) return finish();
            video.removeEventListener('timeupdate', rewindOnceAudible);
            video.addEventListener('seeked', finish, { once: true });
            video.currentTime = 0;
        }
        function finish() {
            clearTimeout(deadline);
            video.removeEventListener('timeupdate', rewindOnceAudible);
            video.removeEventListener('seeked', finish);
            if (window.__kasetCleanStart !== state) return;
            window.__kasetCleanStart = null;
            delete video.muted;
            descriptor.set.call(video, requestedMuted);
        }
        video.addEventListener('timeupdate', rewindOnceAudible);
    })();
    """
}
