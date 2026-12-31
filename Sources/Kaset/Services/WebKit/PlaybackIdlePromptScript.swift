enum PlaybackIdlePromptScript {
    nonisolated static let activityRefreshIntervalMs = 30000
    nonisolated static let promptWatchDurationMs = 3000
    nonisolated static let promptPollIntervalMs = 100

    nonisolated static var script: String {
        """
        (function() {
            'use strict';
            if (window.__kasetIdlePromptInstalled) return;
            window.__kasetIdlePromptInstalled = true;

            const activityRefreshIntervalMs = \(activityRefreshIntervalMs);
            const promptWatchDurationMs = \(promptWatchDurationMs);
            const promptPollIntervalMs = \(promptPollIntervalMs);
            let lastActivityRefresh = 0;
            let promptWatchDeadline = 0;
            let promptWatchScheduled = false;

            function isMedia(target) {
                const tagName = target && typeof target.tagName === 'string'
                    ? target.tagName.toUpperCase()
                    : '';
                return tagName === 'VIDEO' || tagName === 'AUDIO';
            }

            function refreshActivity(force) {
                if (typeof window._lact !== 'number') return;
                const now = Date.now();
                if (!force && now - lastActivityRefresh < activityRefreshIntervalMs) return;
                lastActivityRefresh = now;
                window._lact = now;
            }

            function isRendered(element) {
                try {
                    return element.getClientRects().length > 0;
                } catch (e) {
                    return false;
                }
            }

            function visiblePromptConfirmButton() {
                const prompts = document.querySelectorAll('ytmusic-you-there-renderer');
                for (const prompt of prompts) {
                    if (!isRendered(prompt)) continue;
                    const confirm = prompt.querySelector('yt-button-renderer[dialog-confirm]')
                        || prompt.querySelector('yt-button-renderer');
                    if (!confirm) continue;
                    return confirm.querySelector('button') || confirm;
                }
                return null;
            }

            function confirmVisiblePrompt() {
                const button = visiblePromptConfirmButton();
                if (!button) return false;
                refreshActivity(true);
                try {
                    button.click();
                } catch (e) {
                    return false;
                }
                return true;
            }

            function checkForPrompt() {
                promptWatchScheduled = false;
                if (confirmVisiblePrompt()) {
                    promptWatchDeadline = 0;
                    return;
                }
                if (Date.now() < promptWatchDeadline) {
                    promptWatchScheduled = true;
                    setTimeout(checkForPrompt, promptPollIntervalMs);
                }
            }

            function watchForPrompt() {
                promptWatchDeadline = Date.now() + promptWatchDurationMs;
                if (promptWatchScheduled) return;
                checkForPrompt();
            }

            ['loadstart', 'emptied', 'play', 'playing'].forEach(function(eventName) {
                document.addEventListener(eventName, function(event) {
                    if (isMedia(event.target)) refreshActivity(true);
                }, true);
            });

            document.addEventListener('timeupdate', function(event) {
                if (isMedia(event.target) && !event.target.paused) refreshActivity(false);
            }, true);

            document.addEventListener('pause', function(event) {
                if (isMedia(event.target)) watchForPrompt();
            }, true);
        })();
        """
    }
}
