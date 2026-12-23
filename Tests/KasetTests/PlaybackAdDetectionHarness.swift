import Foundation
import JavaScriptCore
import Testing
@testable import Kaset

@MainActor
enum PlaybackAdDetectionHarness {
    static func installObserver(isMusic: Bool, in context: JSContext) throws {
        try self.evaluate(
            isMusic ? MusicObserverScript.source : YouTubeWatchObserverScript.source,
            in: context
        )
    }

    static func makeContext(isMusic: Bool) throws -> JSContext {
        let context = try #require(JSContext())
        try Self.evaluate("var isMusicPage = \(isMusic);", in: context)
        try Self.evaluate(Self.harnessScript, in: context)
        return context
    }

    static func evaluate(_ script: String, in context: JSContext) throws {
        context.exception = nil
        context.evaluateScript(script)
        try #require(context.exception == nil, "JavaScript exception: \(context.exception?.toString() ?? "")")
    }

    static func expectYouTubePlayerKeepsContent(context: JSContext, isAd: Bool, hasReadyMedia: Bool) {
        let controller = MockYouTubeWatchPlaybackController()
        let player = YouTubePlayerService(playbackController: controller)
        defer { player.stop() }
        player.play(video: .init(MockYouTubeClient.makeVideo(videoId: "content")))
        player.playback.update(.init(
            isPlaying: true,
            progress: 12,
            duration: 180,
            hasReadyMedia: true,
            videoId: "content",
            boundVideoId: "content"
        ))
        player.playback.update(.init(
            isPlaying: context.evaluateScript("lastState().isPlaying").toBool(),
            progress: context.evaluateScript("lastState().progress").toDouble(),
            duration: context.evaluateScript("lastState().duration").toDouble(),
            hasReadyMedia: hasReadyMedia,
            videoId: context.evaluateScript("lastState().videoId").toString(),
            boundVideoId: context.evaluateScript("lastState().boundVideoId").toString(),
            title: context.evaluateScript("lastState().title").toString(),
            isAd: isAd
        ))
        let currentVideoId = player.currentVideo?.videoId
        let isShowingAd = player.isShowingAd
        #expect(currentVideoId == "content")
        #expect(isShowingAd)
        player.seek(to: 20)
        let adSeeks = controller.log.filter { $0.hasPrefix("seek(") || $0.hasPrefix("recoverySeek(") }
        #expect(adSeeks.isEmpty)
        player.reloadCurrentVideoForIdentitySwitch()
        let recoveryPositions = controller.loads.dropFirst().map(\.resumeAt)
        #expect(recoveryPositions == [12])
    }

    static let standaloneDetection = """
    (function() {
        \(PlaybackAdDetectionScript.detection)
        return isAdShowing();
    })();
    """

    static let contentReturnsScript = """
    currentData = contentData;
    video.currentSrc = 'https://media.example/content';
    video.currentTime = 12;
    video.duration = 180;
    fireVideoEvent('waiting');
    """

    private static let harnessScript = """
    var window = globalThis;
    var postedMessages = [];
    var videoListeners = {};
    var observers = [];
    var timers = [];
    var currentData = { video_id: 'content', title: 'Song', author: 'Artist' };
    var console = { log: function() {} };
    window.__kasetDocumentGeneration = 7;
    window.location = { href: 'https://' + (isMusicPage ? 'music' : 'www') + '.youtube.com/watch?v=content' };
    var URL = function(value) { this.searchParams = { get: key => value.match(new RegExp('[?&]' + key + '=([^&]*)'))?.[1] || null }; };
    var bridge = { postMessage: function(message) { postedMessages.push(message); } };
    window.webkit = { messageHandlers: { singletonPlayer: bridge, youtubePlayer: bridge } };
    function setTimeout(callback) { timers.push(callback); return timers.length; }
    function clearTimeout() {}
    function setInterval() { return 1; }
    function clearInterval() {}
    function lastState() {
        return postedMessages.filter(function(message) { return message.type === 'STATE_UPDATE'; }).pop() || {};
    }
    function stateCount() {
        return postedMessages.filter(function(message) { return message.type === 'STATE_UPDATE'; }).length;
    }
    function fireVideoEvent(name) {
        (videoListeners[name] || []).forEach(function(handler) { handler({ type: name, currentTarget: video }); });
    }
    function makePlayer() {
        var player = {
            classes: {},
            listeners: {},
            presentingType: 1,
            getPresentingPlayerType: function() { return this.presentingType; },
            getVideoData: function() { return currentData; },
            addEventListener: function(name, handler) {
                if (!this.listeners[name]) this.listeners[name] = [];
                this.listeners[name].push(handler);
            },
            removeEventListener: function(name, handler) {
                this.listeners[name] = (this.listeners[name] || []).filter(function(item) { return item !== handler; });
            },
            fire: function(name) { (this.listeners[name] || []).slice().forEach(function(handler) { handler(); }); }
        };
        player.classList = { contains: function(name) { return player.classes[name] === true; } };
        return player;
    }
    var moviePlayer = makePlayer();
    var musicApi = makePlayer();
    var musicPlayer = { playerApi: musicApi };
    var playerBar = { querySelector: function() { return null; } };
    var video = {
        currentTime: 12, duration: 180, currentSrc: 'https://media.example/content',
        paused: true, ended: false, readyState: 4, volume: 1, muted: false,
        seekable: { length: 1, start: function() { return 0; }, end: function() { return 180; } },
        addEventListener: function(name, handler) {
            if (!videoListeners[name]) videoListeners[name] = [];
            videoListeners[name].push(handler);
        }
    };
    var document = {
        title: 'Song - YouTube', readyState: 'complete', body: {}, documentElement: {},
        getElementById: function(id) { return id === 'movie_player' ? moviePlayer : null; },
        querySelector: function(selector) {
            if (selector === 'video' || selector === '#movie_player video') return video;
            if (selector === 'ytmusic-player' && isMusicPage) return musicPlayer;
            if (selector === '[slot="player-bar"]' && isMusicPage) return playerBar;
            return null;
        },
        querySelectorAll: function() { return []; },
        addEventListener: function() {}
    };
    function MutationObserver(callback) {
        this.callback = callback;
        observers.push(this);
    }
    MutationObserver.prototype.observe = function(target, options) { this.target = target; this.options = options; };
    MutationObserver.prototype.disconnect = function() { this.target = null; };
    function notifyClassChange(target) {
        observers.slice().forEach(function(observer) {
            if (observer.target === target && observer.options.attributes
                && observer.options.attributeFilter.indexOf('class') !== -1) {
                observer.callback([{ type: 'attributes', target: target, attributeName: 'class' }]);
            }
        });
    }
    function notifyChildrenChanged() {
        observers.slice().forEach(function(observer) {
            if ((observer.target === document.body || observer.target === document.documentElement)
                && observer.options.childList) {
                observer.callback([{ type: 'childList', target: observer.target }]);
            }
        });
    }
    """
}
