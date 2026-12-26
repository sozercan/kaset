import Foundation
import JavaScriptCore
import Testing
@testable import Kaset

@Suite("YouTube watch scripts", .tags(.service))
@MainActor
struct YouTubeWatchScriptTests {
    @Test("The observer reports state with the document token and bound identity")
    func observerReportsState() throws {
        let context = try Self.observedContext()

        #expect(context.evaluateScript("last('STATE_UPDATE').documentGeneration").toInt32() == 7)
        #expect(context.evaluateScript("last('STATE_UPDATE').boundVideoId").toString() == "content")
        #expect(context.evaluateScript("last('STATE_UPDATE').hasReadyMedia").toBool())
        #expect(!context.evaluateScript("last('STATE_UPDATE').isLive").toBool())

        try Self.run("video.duration = Infinity; fire('durationchange');", in: context)
        #expect(context.evaluateScript("last('STATE_UPDATE').isLive").toBool())
    }

    @Test("VIDEO_ENDED posts once per playback and re-arms when playback restarts")
    func endedOncePerPlayback() throws {
        let context = try Self.observedContext()

        try Self.run("video.ended = true; fire('ended'); fire('ended');", in: context)
        #expect(context.evaluateScript("count('VIDEO_ENDED')").toInt32() == 1)

        try Self.run("video.ended = false; fire('playing'); video.ended = true; fire('ended');", in: context)
        #expect(context.evaluateScript("count('VIDEO_ENDED')").toInt32() == 2)
        #expect(context.evaluateScript("last('VIDEO_ENDED').videoId").toString() == "content")
    }

    @Test("A pending seek lands once, reports SEEK_RESULT, and guards against snap-back")
    func seekLandsAndGuards() throws {
        let context = try Self.observedContext(seek: 42)

        #expect(context.evaluateScript("video.currentTime").toDouble() == 42)
        try Self.run("fire('seeked');", in: context)
        #expect(context.evaluateScript("last('SEEK_RESULT').applied").toBool())
        #expect(context.evaluateScript("last('SEEK_RESULT').target").toDouble() == 42)

        try Self.run("video.currentTime = 0; fire('timeupdate');", in: context)
        #expect(context.evaluateScript("video.currentTime").toDouble() == 42)
        #expect(context.evaluateScript("count('SEEK_RESULT')").toInt32() == 1)
    }

    @Test("A seek that never lands retries three times, then reports failure")
    func seekRetriesThenFails() throws {
        let context = try Self.context()
        try Self.run("Object.defineProperty(video, 'currentTime', { get: () => 12, set: () => { seekWrites += 1; } });", in: context)
        try Self.install(seek: 42, in: context)

        try Self.run("for (let i = 0; i < 5; i++) { runTimers(); }", in: context)

        #expect(context.evaluateScript("seekWrites").toInt32() == 3)
        #expect(context.evaluateScript("count('SEEK_RESULT')").toInt32() == 1)
        #expect(!context.evaluateScript("last('SEEK_RESULT').applied").toBool())
    }

    @Test("Fullscreen requests become a bridge message only with a user gesture")
    func fullscreenRedirect() throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.fullscreenRedirect, in: context)

        try Self.run("navigator.userActivation.isActive = false; rejected = false; new Element().requestFullscreen().catch(() => { rejected = true; });", in: context)
        #expect(context.evaluateScript("count('TOGGLE_FULLSCREEN')").toInt32() == 0)
        #expect(context.evaluateScript("rejected").toBool())

        try Self.run("navigator.userActivation.isActive = true; new Element().webkitRequestFullscreen();", in: context)
        #expect(context.evaluateScript("count('TOGGLE_FULLSCREEN')").toInt32() == 1)
        #expect(context.evaluateScript("last('TOGGLE_FULLSCREEN').documentGeneration").toInt32() == 7)
    }

    @Test("An already decoded player frame can appear before document end")
    func extractionAtFirstFrame() throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.extraction, in: context)
        try Self.run("documentHandlers.loadeddata({ target: node(root) });", in: context)
        #expect(!context.evaluateScript("video.classList.has('kaset-visible')").toBool())

        try Self.run("documentHandlers.loadeddata({ target: video });", in: context)
        #expect(context.evaluateScript("video.classList.has('kaset-visible')").toBool())
        #expect(context.evaluateScript("documentHandlers.loadeddata === undefined").toBool())
    }

    @Test("Unverified frames keep the blackout until the normal document-end path", arguments: [
        "window.__kasetSeek = { target: 60 };",
        "window.__kasetDocumentGeneration = -1;",
        "window.location.origin = 'https://consent.youtube.com';",
        "window.location.pathname = '/other';",
        "video.readyState = 1;",
        "video.currentSrc = '';",
        "video.error = {};",
        "player.getVideoData = () => null;",
        "player.getVideoData = () => ({video_id: 'other'});",
        "player.classList.contains = key => key === 'ad-showing';",
        "player.getPresentingPlayerType = () => 2;",
    ])
    func extractionWaitsForVerification(setup: String) throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.extraction, in: context)
        try Self.run(setup + "documentHandlers.loadeddata({ target: video });", in: context)
        #expect(!context.evaluateScript("video.classList.has('kaset-visible')").toBool())

        try Self.run(YouTubeWatchScripts.refreshExtraction, in: context)
        #expect(context.evaluateScript("video.classList.has('kaset-visible')").toBool())
        #expect(context.evaluateScript("documentHandlers.loadeddata === undefined").toBool())
    }

    @Test("Extraction isolates the video chain, and revealing an interstitial undoes it")
    func extractionAndReveal() throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.blackout, in: context)
        try Self.run(YouTubeWatchScripts.extraction + YouTubeWatchScripts.refreshExtraction, in: context)

        #expect(context.evaluateScript("styles['kaset-yt-video-style'] !== undefined").toBool())
        #expect(context.evaluateScript("video.classList.has('kaset-visible') && container.classList.has('kaset-visible')").toBool())

        try Self.run(YouTubeWatchScripts.refreshExtraction, in: context)
        #expect(context.evaluateScript("video.classList.has('kaset-visible')").toBool())

        try Self.run("treeChanged();", in: context)
        try Self.run(YouTubeWatchScripts.revealInterstitial + "runFrames();", in: context)

        #expect(context.evaluateScript("Object.keys(styles).length").toInt32() == 0)
        #expect(!context.evaluateScript("video.classList.has('kaset-visible')").toBool())
    }

    @Test("An unchanged video stays visible without repeated frame work or class writes")
    func extractionCoalescesUpdates() throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.extraction + YouTubeWatchScripts.refreshExtraction, in: context)
        try Self.run(
            """
            var writes = 0, framesRun = 0;
            video.classList.add = video.classList.remove = function() { writes++; };
            window.__kasetExtractVideo();
            for (let i = 0; i < 20; i++) { treeChanged(); }
            while (frames.length && framesRun < 20) { framesRun++; frames.shift()(); }
            """, in: context
        )
        #expect(context.evaluateScript("framesRun").toInt32() == 1)
        #expect(context.evaluateScript("writes").toInt32() == 0)
    }

    @Test("Extraction follows replacement video, reparenting and lost visibility markers")
    func extractionTracksChanges() throws {
        let context = try Self.context()
        try Self.run(YouTubeWatchScripts.extraction + YouTubeWatchScripts.refreshExtraction, in: context)
        try Self.run("var previous = video; video = node(container); treeChanged(); runFrames();", in: context)
        #expect(context.evaluateScript("!previous.classList.has('kaset-visible') && video.classList.has('kaset-visible')").toBool())

        try Self.run("var moved = node(root); video.parentElement = moved; treeChanged(); runFrames();", in: context)
        #expect(context.evaluateScript("!container.classList.has('kaset-visible') && moved.classList.has('kaset-visible')").toBool())

        try Self.run("video.classList.remove('kaset-visible'); classChanged([{target: video}]); runFrames();", in: context)
        #expect(context.evaluateScript("video.classList.has('kaset-visible')").toBool())

        try Self.run("video = null; treeChanged(); runFrames();", in: context)
        #expect(!context.evaluateScript("moved.classList.has('kaset-visible')").toBool())
    }

    private static func observedContext(seek: Double? = nil) throws -> JSContext {
        let context = try self.context()
        try self.install(seek: seek, in: context)
        return context
    }

    private static func install(seek: Double?, in context: JSContext) throws {
        if let seek {
            try self.run("window.__kasetSeek = { target: \(seek), videoId: 'content' };", in: context)
        }
        try self.run(YouTubeWatchObserverScript.source, in: context)
    }

    private static func context() throws -> JSContext {
        let context = try #require(JSContext())
        try self.run(self.harness, in: context)
        return context
    }

    private static func run(_ script: String, in context: JSContext) throws {
        context.exception = nil
        context.evaluateScript(script)
        try #require(context.exception == nil, "JavaScript exception: \(context.exception?.toString() ?? "")")
    }

    private static let harness = """
    var window = globalThis;
    var messages = [], listeners = {}, timers = [], frames = [], styles = {}, seekWrites = 0, rejected = false;
    window.__kasetDocumentGeneration = 7;
    window.location = { origin: 'https://www.youtube.com', pathname: '/watch', search: '?v=content' };
    function URLSearchParams(search) { this.get = key => search.match(new RegExp('[?&]' + key + '=([^&]*)'))?.[1]; }
    window.webkit = { messageHandlers: { youtubePlayer: { postMessage: m => messages.push(m) } } };
    var navigator = { userActivation: { isActive: true } };
    function Element() {}
    Element.prototype.requestFullscreen = function() {};
    Element.prototype.webkitRequestFullscreen = function() {};
    function setTimeout(callback) { timers.push(callback); return timers.length; }
    function clearTimeout() {}
    function runTimers() { const pending = timers; timers = []; pending.forEach(f => f()); }
    function requestAnimationFrame(callback) { frames.push(callback); return frames.length; }
    function cancelAnimationFrame() {}
    function runFrames() { while (frames.length) { frames.shift()(); } }
    function last(type) { return messages.filter(m => m.type === type).pop() || {}; }
    function count(type) { return messages.filter(m => m.type === type).length; }
    function fire(name) { (listeners[name] || []).forEach(h => h({ type: name, currentTarget: video })); }
    function node(parent) { return { parentElement: parent, classList: new Set() }; }
    Set.prototype.contains = Set.prototype.has;
    Set.prototype.remove = Set.prototype.delete;
    var root = node(null), container = node(root);
    var player = { getPresentingPlayerType: () => 1, getVideoData: () => ({ video_id: 'content', title: 'Clip' }),
        classList: { contains: () => false }, addEventListener() {}, removeEventListener() {} };
    var video = Object.assign(node(container), {
        currentTime: 12, duration: 180, currentSrc: 'https://media.example/content', paused: false, ended: false,
        seeking: false, readyState: 4, error: null,
        seekable: { length: 1, start: () => 0, end: () => 180 },
        addEventListener(name, handler) { (listeners[name] = listeners[name] || []).push(handler); }
    });
    function styleElement() {
        return { set id(value) { this._id = value; styles[value] = this; }, get id() { return this._id; },
            parentNode: { removeChild: s => { delete styles[s.id]; } } };
    }
    var documentHandlers = {};
    var document = {
        title: 'Clip - YouTube', readyState: 'complete', documentElement: root, body: root,
        head: { appendChild() {} },
        createElement: styleElement,
        getElementById: id => id === 'movie_player' ? player : styles[id] || null,
        querySelector: s => s === 'video' || s === '#movie_player video' ? video : null,
        querySelectorAll: s => s === '.kaset-visible' ? [video, container].filter(n => n.classList.has('kaset-visible')) : [],
        addEventListener(name, handler) { documentHandlers[name] = handler; },
        removeEventListener(name) { delete documentHandlers[name]; }
    };
    root.appendChild = function() {};
    var treeChanged, classChanged;
    function MutationObserver(callback) { this.callback = callback; }
    MutationObserver.prototype.observe = function(target, options) {
        if (options.childList) treeChanged = this.callback;
        if (options.attributes) classChanged = this.callback;
    };
    MutationObserver.prototype.disconnect = function() {};
    """
}
