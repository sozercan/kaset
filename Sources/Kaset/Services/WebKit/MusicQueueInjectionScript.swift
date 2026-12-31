enum MusicQueueInjectionScript {
    static func inject(videoId: String, after sourceVideoId: String) -> String {
        "(\(self.attempt))(\(MusicPageScript.literal(.string(videoId))), \(MusicPageScript.literal(.string(sourceVideoId))));"
    }

    private static let attempt = """
    (function(targetId, sourceId) {
        \(MusicPlayerLookupScript.source)
        window.__kasetQueueInjection?.cancel();
        const startedAt = Date.now();
        const attempt = { cancel: finish };
        window.__kasetQueueInjection = attempt;
        let timer = null;
        let observer = null;
        let menuOpen = false;
        let done = false;
        \(Self.queueReadback)
        \(Self.menuDispatch)
        function finish() {
            done = true;
            clearTimeout(timer);
            observer?.disconnect();
            if (menuOpen) document.body.click();
            menuOpen = false;
            if (window.__kasetQueueInjection === attempt) window.__kasetQueueInjection = null;
        }
        function report(success, reason) {
            if (done) return;
            finish();
            try {
                window.webkit.messageHandlers.singletonPlayer.postMessage({
                    type: 'QUEUE_INJECTION_RESULT', videoId: targetId, success: success, reason: reason
                });
            } catch (_) {}
        }
        function retryOrFail(reason) {
            if (menuOpen) document.body.click();
            menuOpen = false;
            if (Date.now() - startedAt >= 8000) return report(false, reason);
            timer = setTimeout(openMenu, 100);
        }
        function openMenu() {
            if (done) return;
            const bar = __kasetPlayerBar();
            const button = __kasetBarElement('menu', bar) || (bar && Array.from(bar.querySelectorAll('button'))
                .find(item => (item.getAttribute('aria-label') || '').toLowerCase() === 'action menu'));
            if (!button) return retryOrFail('player-bar-menu-not-found');
            let inspected = false;
            function inspect() {
                const items = document.querySelectorAll('ytmusic-menu-popup-renderer ytmusic-menu-service-item-renderer');
                if (done || inspected || items.length === 0) return;
                inspected = true;
                observer?.disconnect();
                clearTimeout(timer);
                dispatch(items);
            }
            observer = new MutationObserver(inspect);
            observer.observe(document.body, { childList: true, subtree: true });
            menuOpen = true;
            timer = setTimeout(() => report(false, 'menu-timeout'), 5000);
            button.click();
            setTimeout(inspect, 0);
        }
        openMenu();
    })
    """

    private static let queueReadback = """
    function collectVideoId(root) {
        const seen = new Set();
        function visit(value, depth) {
            if (!value || typeof value !== 'object' || depth > 7 || seen.has(value)) return '';
            seen.add(value);
            const children = Array.isArray(value) ? value.slice(0, 100) : Object.entries(value);
            for (const child of children) {
                const [key, item] = Array.isArray(value) ? ['', child] : child;
                if ((key === 'videoId' || key === 'video_id') && typeof item === 'string' && item) return item;
                const found = visit(item, depth + 1);
                if (found) return found;
            }
            return '';
        }
        return visit(root, 0);
    }
    function isCurrent(item) {
        const ariaCurrent = item.getAttribute('aria-current');
        return item.__kasetIsCurrent === true || item.hasAttribute('selected')
            || item.hasAttribute('is-playlist-panel-video-renderer-selected')
            || ariaCurrent === 'true' || ariaCurrent === 'page' || item.classList.contains('selected');
    }
    function queueItems() {
        return Array.from(document.querySelectorAll('ytmusic-player-queue-item, ytmusic-player-queue-item-renderer, '
            + 'ytmusic-player-queue ytmusic-responsive-list-item-renderer'))
            .map(item => ({
                videoId: collectVideoId(item.data || item.__data || null),
                isCurrent: isCurrent(item),
                isPlaying: ['playing', 'paused', 'loading'].includes(item.getAttribute('play-button-state'))
            }))
            .filter(item => item.videoId || item.isCurrent);
    }
    function currentIndex(items) {
        const current = items.flatMap((item, index) => item.isCurrent ? [index] : []);
        if (current.length <= 1) return current.length === 1 ? current[0] : -1;
        const playing = current.filter(index => items[index].isPlaying);
        return playing.length === 1 ? playing[0] : -1;
    }
    function hasExpectedNext(items) {
        const index = currentIndex(items);
        return index >= 0 && items[index].videoId === sourceId
            && !!items[index + 1] && items[index + 1].videoId === targetId;
    }
    """

    private static let menuDispatch = """
    function endpointOf(item) {
        const data = item.data || item.__data || null;
        const endpoint = data && (data.serviceEndpoint || data.navigationEndpoint || data.endpoint);
        return endpoint && endpoint.queueAddEndpoint;
    }
    function playNextItem(items) {
        const playNextIcon = 'M6 2.86V5H3a1 1 0 00-1 1v12a1 1 0 102 0V7h2v2.137a.5.5 0 00.748.434L13 5.998 6.748 2.426A.5.5 0 006 2.86ZM21 5h-5a1 1 0 100 2h5a1 1 0 100-2Zm0 6H9a1 1 0 000 2h12a1 1 0 000-2Zm0 6H9a1 1 0 000 2h12a1 1 0 000-2Z';
        const list = Array.from(items);
        return list.find(item => endpointOf(item)?.queueInsertPosition === 'INSERT_AFTER_CURRENT_VIDEO')
            || list.find(item => item.querySelector('path[d="' + playNextIcon + '"]'))
            || list.find(item => {
                const label = ((item.textContent || '') + ' ' + (item.getAttribute('aria-label') || '')).toLowerCase();
                return label.includes('next') || label.includes('riproduci dopo');
            });
    }
    function dispatch(items) {
        const item = playNextItem(items);
        if (!item) return report(false, 'play-next-item-not-found');
        const queueAdd = endpointOf(item);
        const target = queueAdd && queueAdd.queueTarget;
        if (!target || typeof target.videoId !== 'string') return report(false, 'play-next-endpoint-unavailable');
        const activeId = __kasetVideoId();
        if (activeId && activeId !== sourceId) return report(false, 'source-video-changed');
        if (target.videoId !== sourceId) return retryOrFail('menu-source-mismatch');
        const before = queueItems();
        const index = currentIndex(before);
        if (index < 0 || before[index].videoId !== sourceId) return retryOrFail('queue-source-not-ready');
        if (hasExpectedNext(before)) return report(true, 'queue-readback-confirmed');
        if (before[0] && !before[0].isCurrent && before[0].videoId === sourceId
            && before[1] && before[1].videoId === targetId) return report(false, 'queue-readback-ambiguous');
        const emptyEndpoint = target.onEmptyQueue && target.onEmptyQueue.watchEndpoint;
        const originalEmptyId = emptyEndpoint && emptyEndpoint.videoId;
        target.videoId = targetId;
        if (emptyEndpoint) emptyEndpoint.videoId = targetId;
        const restore = () => {
            target.videoId = sourceId;
            if (emptyEndpoint) emptyEndpoint.videoId = originalEmptyId;
        };
        try {
            item.click();
        } catch (_) {
            restore();
            return report(false, 'play-next-click-threw');
        }
        setTimeout(restore, 0);
        if (menuOpen) document.body.click();
        menuOpen = false;
        const beforeIds = before.map(entry => entry.videoId).join(',');
        const verifyStartedAt = Date.now();
        function verify() {
            if (done) return;
            const items = queueItems();
            const activeId = __kasetVideoId();
            if (activeId && activeId !== sourceId) return report(false, 'source-video-changed-before-readback');
            const changed = items.map(entry => entry.videoId).join(',') !== beforeIds;
            if (changed && hasExpectedNext(items)) return report(true, 'queue-readback-confirmed');
            if (Date.now() - verifyStartedAt >= 6000) return report(false, 'queue-readback-timeout');
            timer = setTimeout(verify, 100);
        }
        timer = setTimeout(verify, 0);
    }
    """
}
