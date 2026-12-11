enum MusicPlayerLookupScript {
    nonisolated static let source = """
    const __kasetSelectors = {
        title: '.ytmusic-player-bar.title, .ytmusicTrackInfoTitle',
        byline: '.ytmusic-player-bar.byline, .ytmusicTrackInfoByline',
        thumbnail: '.ytmusic-player-bar .thumbnail img, ytmusic-player-bar .image, img.ytmusicTrackInfoThumbnail',
        playPause: '.play-pause-button.ytmusic-player-bar, .ytmusicPlayerControlsPlayPauseButton button',
        next: '.next-button.ytmusic-player-bar, .ytmusicPlayerControlsNextButton button',
        previous: '.previous-button.ytmusic-player-bar, .ytmusicPlayerControlsPreviousButton button',
        menu: '.middle-controls-buttons.ytmusic-player-bar ytmusic-menu-renderer button, .ytMusicMiniPlayerMenuButton button',
        likeRenderer: 'ytmusic-like-button-renderer',
        likeButton: 'like-button-view-model button',
        dislikeButton: 'dislike-button-view-model button'
    };
    function __kasetPlayerBar() {
        return document.querySelector('[slot="player-bar"]');
    }
    function __kasetBarElement(name, bar = __kasetPlayerBar()) {
        return bar ? bar.querySelector(__kasetSelectors[name]) : null;
    }
    function __kasetPlayerData() {
        const player = document.querySelector('ytmusic-player');
        const apis = [player && player.playerApi, document.getElementById('movie_player')];
        for (const api of apis) {
            try {
                const data = api && typeof api.getVideoData === 'function' ? api.getVideoData() : null;
                if (data && typeof data === 'object') return data;
            } catch (_) {}
        }
        return null;
    }
    function __kasetVideoId() {
        const data = __kasetPlayerData();
        const id = data && (data.video_id || data.videoId);
        if (id) return id;
        try {
            return new URL(window.location.href).searchParams.get('v') || '';
        } catch (_) {
            return '';
        }
    }
    function __kasetText(element) {
        return element ? element.textContent.trim() : '';
    }
    function __kasetLikeStatus(bar) {
        const renderer = __kasetBarElement('likeRenderer', bar);
        if (renderer) {
            const status = renderer.getAttribute('like-status');
            return status === 'LIKE' || status === 'DISLIKE' ? status : 'INDIFFERENT';
        }
        const like = __kasetBarElement('likeButton', bar);
        const dislike = __kasetBarElement('dislikeButton', bar);
        if (!like && !dislike) return '';
        if (like && like.getAttribute('aria-pressed') === 'true') return 'LIKE';
        return dislike && dislike.getAttribute('aria-pressed') === 'true' ? 'DISLIKE' : 'INDIFFERENT';
    }

    function __kasetHasVideoToggle() {
        return Array.from(document.querySelectorAll('tp-yt-paper-button, button, [role="button"]'))
            .some(button => ['video', 'song'].includes(__kasetText(button).toLowerCase()));
    }
    """
}
