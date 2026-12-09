import JavaScriptCore
import Testing
@testable import Kaset

enum MusicScriptTestContext {
    static func make(setup: String = "", script: String = MusicObserverScript.source) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(Self.fixture)
        context.evaluateScript(setup + "\n" + script)
        return context
    }

    private static let fixture = """
    var messages = [];
    var listeners = {};
    function addListener(name, callback) {
        if (!listeners[name]) listeners[name] = [];
        listeners[name].push(callback);
    }
    var documentListeners = {};
    function dispatch(name) {
        (listeners[name] || []).forEach(function(callback) { callback({ currentTarget: video }); });
        (documentListeners[name] || []).forEach(function(callback) { callback({ target: video }); });
    }
    var fakeNow = 0;
    Date.now = function() { return fakeNow; };
    var scheduledTimeouts = [];
    function setTimeout(callback, delay) { scheduledTimeouts.push({ callback: callback, delay: delay, dueAt: fakeNow + delay }); return scheduledTimeouts.length; }
    function runTimeout(delay) {
        for (var index = 0; index < scheduledTimeouts.length; index += 1) {
            if (scheduledTimeouts[index].delay !== delay) continue;
            var timeout = scheduledTimeouts.splice(index, 1)[0]; fakeNow = timeout.dueAt; timeout.callback(); return true;
        }
        return false;
    }
    function clearTimeout() {}
    function setInterval() { return 1; }
    function clearInterval() {}
    function MutationObserver() { this.observe = function() {}; }

    var currentDataVideoId = 'v1';
    var currentDataArtist = 'Artist';
    var video = {
        paused: false,
        ended: false,
        currentSrc: 'https://media.example/v1',
        src: '',
        currentTime: 179,
        duration: 180,
        readyState: 4,
        volume: 1,
        webkitCurrentPlaybackTargetIsWireless: false,
        addEventListener: addListener,
        pause: function() { this.paused = true; },
        play: function() { this.paused = false; }
    };
    var player = {
        playerApi: {
            getVideoData: function() {
                return {
                    video_id: currentDataVideoId,
                    title: currentDataVideoId,
                    author: currentDataArtist
                };
            },
            setVolume: function() {}
        }
    };
    var moviePlayer = {
        classList: { contains: function() { return false; } },
        getVideoData: function() { return { video_id: currentDataVideoId }; },
        setVolume: function() {}
    };
    var progressBar = {
        getAttribute: function(name) { return name === 'value' ? '179' : '180'; }
    };
    var titleElement = { textContent: 'v1' };
    var artistElement = { textContent: 'Artist' };
    var likeRenderer = null;
    var app = null;
    var playButtonClicks = 0;
    var playButton = { click: function() { playButtonClicks += 1; } };
    var playerBar = {
        querySelector: function(selector) {
            if (selector.indexOf('.ytmusic-player-bar.title') >= 0) return titleElement;
            if (selector.indexOf('.ytmusic-player-bar.byline') >= 0) return artistElement;
            if (selector === 'ytmusic-like-button-renderer') return likeRenderer;
            if (selector.indexOf('play-pause-button') >= 0) return playButton;
            return null;
        }
    };
    var document = {
        readyState: 'complete',
        body: {},
        addEventListener: function(name, callback) {
            if (!documentListeners[name]) documentListeners[name] = [];
            documentListeners[name].push(callback);
        },
        getElementById: function(id) { return id === 'movie_player' ? moviePlayer : null; },
        querySelectorAll: function() { return []; },
        querySelector: function(selector) {
            if (selector === 'video') return video;
            if (selector === 'ytmusic-player') return player;
            if (selector === '[slot="player-bar"]') return playerBar;
            if (selector === '#progress-bar') return progressBar;
            if (selector === 'ytmusic-app') return app;
            return null;
        }
    };
    var window = globalThis;
    window.location = { href: 'https://music.youtube.com/watch?v=v1' };
    window.__kasetTargetVolume = 1;
    window.__kasetLoad = { token: 'tok', playing: true };
    window.webkit = {
        messageHandlers: {
            singletonPlayer: {
                postMessage: function(message) { messages.push(message); }
            }
        }
    };
    """
}
