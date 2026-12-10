enum MusicVideoModeScript {
    static let enable = """
    (function() {
        let style = document.getElementById('kaset-video-mode-style');
        if (!style) {
            style = document.createElement('style');
            style.id = 'kaset-video-mode-style';
            document.head.appendChild(style);
        }
        style.textContent = `
            html, body, * { visibility: hidden !important; }
            html, body { visibility: visible !important; background: #000 !important; overflow: hidden !important; }
            .kaset-visible {
                visibility: visible !important; display: block !important; opacity: 1 !important;
                padding: 0 !important; margin: 0 !important; background: #000 !important;
                width: 100vw !important; height: 100vh !important; position: fixed !important;
                top: 0 !important; left: 0 !important; overflow: visible !important; z-index: 2147483640 !important;
            }
            video.kaset-visible { z-index: 2147483647 !important; object-fit: contain !important; }
        `;
        window.__kasetVideoMode?.stop();
        const playerPage = document.querySelector('ytmusic-player-page');
        if (!playerPage || typeof playerPage.videoMode === 'undefined') {
            const toggle = document.querySelector('ytmusic-av-switcher #video-button')
                || Array.from(document.querySelectorAll('tp-yt-paper-button, button, [role="button"]'))
                    .find(button => (button.textContent || '').trim().toLowerCase() === 'video');
            const isActive = toggle && (toggle.hasAttribute('active') || toggle.classList.contains('active')
                || toggle.getAttribute('aria-pressed') === 'true');
            if (toggle && !isActive) toggle.click();
        }
        let frame = null;
        let warmup = 30;
        const chainObserver = new MutationObserver(() => schedule());
        function enforce() {
            const page = document.querySelector('ytmusic-player-page');
            if (page && page.videoMode !== true) {
                page.videoMode = true;
                if (typeof page.onVideoModeChanged === 'function') page.onVideoModeChanged();
            }
            const chain = [];
            for (let node = document.querySelector('video'); node && node !== document.documentElement; node = node.parentElement) {
                chain.push(node);
            }
            document.querySelectorAll('.kaset-visible').forEach(node => {
                if (!chain.includes(node)) node.classList.remove('kaset-visible');
            });
            chainObserver.disconnect();
            chain.forEach(node => {
                if (!node.classList.contains('kaset-visible')) node.classList.add('kaset-visible');
                chainObserver.observe(node, { attributes: true, attributeFilter: ['class', 'style', 'hidden'] });
            });
        }
        function schedule() {
            if (frame !== null) return;
            frame = requestAnimationFrame(() => {
                frame = null;
                enforce();
                if (warmup > 0) {
                    warmup -= 1;
                    schedule();
                }
            });
        }
        const observer = new MutationObserver(schedule);
        observer.observe(document.documentElement, { childList: true, subtree: true });
        window.addEventListener('resize', schedule, { passive: true });
        window.__kasetVideoMode = {
            refresh() { warmup = 3; enforce(); schedule(); },
            stop() {
                observer.disconnect();
                chainObserver.disconnect();
                window.removeEventListener('resize', schedule);
                if (frame !== null) cancelAnimationFrame(frame);
                document.querySelectorAll('.kaset-visible').forEach(node => node.classList.remove('kaset-visible'));
            }
        };
        enforce();
        schedule();
    })();
    """

    static let refresh = "window.__kasetVideoMode?.refresh();"

    static let disable = """
    (function() {
        window.__kasetVideoMode?.stop();
        window.__kasetVideoMode = null;
        document.getElementById('kaset-video-mode-style')?.remove();
    })();
    """
}
