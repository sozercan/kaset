import JavaScriptCore
import Testing
@testable import Kaset

@Suite("Music page scripts", .tags(.service))
@MainActor
struct MusicScriptTests {
    private static let load = MusicWebLoad(videoId: "v'2\"</script>", startAt: 0, wantsPlayback: true, token: "tok")

    @Test("Every injected script parses")
    func scriptsParse() throws {
        let preferences = MusicPageScript.Preferences(volume: 0.5, useNextPrev: true, audioQuality: .auto)
        let scripts = [
            MusicObserverScript.source,
            MusicPageScript.bootstrap(load: Self.load, preferences: preferences),
            MusicPageScript.bootstrap(load: nil, preferences: preferences),
            MusicPageScript.play, MusicPageScript.pause, MusicPageScript.seek(to: .nan),
            MusicPageScript.setVolume(2),
            MusicPageScript.showAirPlayPicker, MusicPageScript.tearDown,
            MusicMediaSessionScript.wrapper, MusicMediaSessionScript.override, MusicMediaSessionScript.audioQuality,
            MusicRouterScript.navigate(to: Self.load),
            MusicQueueInjectionScript.inject(videoId: "next'id", after: "v1"),
            MusicVideoModeScript.enable, MusicVideoModeScript.refresh, MusicVideoModeScript.disable,
        ]
        let context = try #require(JSContext())
        for script in scripts {
            var exception: JSValueRef?
            let source = JSStringCreateWithCFString(script as CFString)
            defer { JSStringRelease(source) }
            #expect(JSCheckScriptSyntax(context.jsGlobalContextRef, source, nil, 0, &exception), "\(script.prefix(80))")
        }
    }

    @Test("Volume changes at the mute boundary override rounding tolerance")
    func muteBoundary() throws {
        let context = try MusicScriptTestContext.make()
        context.evaluateScript("video.volume = 0.01;")
        context.evaluateScript(MusicPageScript.setVolume(0))
        #expect(context.evaluateScript("video.volume").toDouble() == 0)
        context.evaluateScript(MusicPageScript.setVolume(0.01))
        #expect(context.evaluateScript("video.volume").toDouble() == 0.01)
    }

    @Test("State updates carry the load token and the page's current track")
    func stateUpdateCarriesToken() throws {
        let context = try MusicScriptTestContext.make()
        context.evaluateScript("dispatch('playing');")

        let state = try #require(Self.messages(context, type: "STATE_UPDATE").last)
        #expect(state["token"].string == "tok")
        #expect(state["videoId"].string == "v1")
        #expect(state["isPlaying"].bool == true)
        #expect(state["progress"].double == 179)
        #expect(state["duration"].double == 180)
        #expect(state["hasReadyMedia"].bool == true)
    }

    @Test("A pending target on a local video reports AirPlay only once connected")
    func pendingAirPlayTargetRequiresConfirmation() throws {
        let context = try MusicScriptTestContext.make(setup: """
        video.webkitCurrentPlaybackTargetIsWireless = false;
        video.remote = { state: 'connecting', addEventListener: (name, callback) => addListener('remote.' + name, callback) };
        """)
        #expect(Self.messages(context, type: "AIRPLAY_STATUS").map { $0["isConnected"].bool } == [false])

        context.evaluateScript("video.remote.state = 'connected'; dispatch('remote.connect');")
        #expect(context.exception == nil)
        #expect(Self.messages(context, type: "AIRPLAY_STATUS").map { $0["isConnected"].bool } == [false, true])

        context.evaluateScript("""
        video.remote.state = 'disconnected';
        dispatch('remote.disconnect');
        fakeNow += 5000;
        video.remote.state = 'connecting';
        dispatch('remote.connecting');
        """)
        #expect(Self.messages(context, type: "AIRPLAY_STATUS").map { $0["isConnected"].bool } == [false, true, false])
    }

    @Test("Audio-only AirPlay keeps track changes in WebKit across a transient disconnect", arguments: [false, true], [false, true])
    func audioOnlyAirPlay(manual: Bool, advancesBeforeConnecting: Bool) async throws {
        let context = try MusicScriptTestContext.make(setup: """
        video.webkitCurrentPlaybackTargetIsWireless = true;
        video.remote = { state: 'connected', addEventListener: (name, callback) => addListener('remote.' + name, callback) };
        """)
        let harness = PlayerHarness()
        defer {
            harness.player.transport.stop()
            harness.tearDown()
        }
        await harness.player.playQueue(PlayerHarness.songs("v1", "v2", "v3"), startingAt: 0)
        harness.confirm()
        harness.player.transport.nativeQuality = { .high }
        harness.player.transport.resolveAudio = { _, _ in
            try await Task.sleep(for: .seconds(10))
            throw URLError(.cancelled)
        }
        try Self.deliverAirPlayStatus(context, to: harness)

        context.evaluateScript("""
        video.webkitCurrentPlaybackTargetIsWireless = false;
        video.remote.state = 'disconnected';
        dispatch('webkitcurrentplaybacktargetiswirelesschanged');
        """)
        try Self.deliverAirPlayStatus(context, to: harness)
        #expect(!harness.player.isAirPlaying)
        #expect(!harness.player.nativeAirPlay.isConnected)
        if advancesBeforeConnecting {
            try await Self.advanceOnAirPlay(harness, manual: manual)
        }

        context.evaluateScript("fakeNow += 14; video.remote.state = 'connecting'; dispatch('remote.connecting');")
        try Self.deliverAirPlayStatus(context, to: harness)
        #expect(harness.player.isAirPlaying)
        #expect(!harness.player.nativeAirPlay.isConfirmingDisconnect)
        if !advancesBeforeConnecting {
            try await Self.advanceOnAirPlay(harness, manual: manual)
        }
        try await Self.disconnectAirPlay(context, harness: harness)
    }

    @Test("Track end reports the video that actually played, not the advanced player data")
    func trackEndedUsesBoundIdentity() throws {
        let context = try MusicScriptTestContext.make()
        context.evaluateScript("""
        dispatch('playing');
        currentDataVideoId = 'v2';
        video.ended = true; video.paused = true;
        dispatch('ended');
        """)

        let ended = Self.messages(context, type: "TRACK_ENDED")
        #expect(ended.count == 1)
        #expect(ended.first?["videoId"].string == "v1")
        #expect(ended.first?["token"].string == "tok")
    }

    @Test("A spurious ended event from media that is still playing is ignored")
    func spuriousEndedIgnored() throws {
        let context = try MusicScriptTestContext.make()
        context.evaluateScript("dispatch('playing'); dispatch('ended');")
        #expect(Self.messages(context, type: "TRACK_ENDED").isEmpty)
    }

    @Test("Autoplay recovery retries only while playback is wanted", arguments: [true, false])
    func autoplayRecovery(wanted: Bool) throws {
        let context = try MusicScriptTestContext.make(setup: "video.paused = true; window.__kasetLoad.playing = \(wanted);")
        context.evaluateScript("dispatch('canplay'); for (var i = 0; i < 10; i += 1) runTimeout(250);")

        let clicks = context.evaluateScript("playButtonClicks").toInt32()
        #expect(wanted ? clicks > 0 : clicks == 0)
        #expect(context.evaluateScript("video.paused").toBool() == !wanted)
    }

    @Test("The bootstrap pauses page-initiated playback until Kaset wants it")
    func bootstrapBlocksUnwantedPlay() throws {
        let preferences = MusicPageScript.Preferences(volume: 0.4, useNextPrev: false, audioQuality: .auto)
        let deferred = MusicWebLoad(videoId: "v1", startAt: 0, wantsPlayback: false, token: "tok")
        let context = try MusicScriptTestContext.make(script: MusicPageScript.bootstrap(load: deferred, preferences: preferences))
        context.evaluateScript("dispatch('play');")
        #expect(context.evaluateScript("video.paused").toBool())
        #expect(context.evaluateScript("window.__kasetTargetVolume").toDouble() == 0.4)

        context.evaluateScript("\(MusicPageScript.play); video.paused = false; dispatch('play');")
        #expect(!context.evaluateScript("video.paused").toBool())

        context.evaluateScript(MusicPageScript.pause)
        #expect(context.evaluateScript("window.__kasetLoad.playing").toBool() == false)
    }

    @Test("Router navigation switches the load and reports whether the router accepted it")
    func routerNavigation() throws {
        let context = try MusicScriptTestContext.make()
        let script = MusicRouterScript.navigate(to: Self.load)
        #expect(context.evaluateScript(script).toBool() == false)

        context.evaluateScript("var commands = []; app = { resolveCommand: function(command) { commands.push(command); } };")
        #expect(context.evaluateScript(script).toBool())
        #expect(context.evaluateScript("commands[0].watchEndpoint.videoId").toString() == Self.load.videoId)
        #expect(context.evaluateScript("window.__kasetLoad.token").toString() == "tok")
        #expect(context.evaluateScript("video.paused").toBool())
    }

    @Test("State updates report the playback rate and no scraped like or video state")
    func stateUpdateCarriesPlaybackRate() throws {
        let context = try MusicScriptTestContext.make()
        context.evaluateScript("video.playbackRate = 1.5; dispatch('ratechange');")

        let state = try #require(Self.messages(context, type: "STATE_UPDATE").last)
        #expect(state["playbackRate"].double == 1.5)
        #expect(!state["likeStatus"].exists)
        #expect(!state["hasVideo"].exists)
    }

    @Test("Media keys route to Kaset and next/previous follow the control style", arguments: [true, false])
    func mediaSessionOverride(useNextPrev: Bool) throws {
        let context = try MusicScriptTestContext.make(
            setup: """
            var handlers = {};
            var navigator = { mediaSession: { setActionHandler: function(type, handler) { handlers[type] = handler; } } };
            window.__kasetUseNextPrev = \(useNextPrev);
            """,
            script: MusicMediaSessionScript.wrapper + MusicMediaSessionScript.override
        )
        context.evaluateScript("""
        navigator.mediaSession.setActionHandler('play', function() { messages.push({ type: 'PAGE_PLAY' }); });
        handlers.play();
        if (handlers.nexttrack) handlers.nexttrack();
        """)

        #expect(Self.messages(context, type: "PAGE_PLAY").isEmpty)
        #expect(Self.messages(context, type: "REMOTE_PLAY").count == 1)
        #expect(Self.messages(context, type: "REMOTE_NEXT").count == (useNextPrev ? 1 : 0))
        #expect(context.evaluateScript("handlers.seekforward").isNull)
    }

    @Test("Queue injection clicks Play next once even when the menu is inspected again before it closes")
    func queueInjectionDispatchesOnce() throws {
        let context = try #require(JSContext())
        context.evaluateScript(Self.injectionFixture)
        context.evaluateScript(MusicQueueInjectionScript.inject(videoId: "target", after: "src"))
        context.evaluateScript("for (let step = 0; step < 20; step += 1) runNext();")

        #expect(context.evaluateScript("clicks").toInt32() == 1)
        #expect(context.evaluateScript("target.videoId").toString() == "src")
    }

    private static let injectionFixture = """
    var clicks = 0, microtasks = [], timeouts = [], observerCallback = null, menuItems = [], messages = [];
    function setTimeout(callback, delay) { timeouts.push({ callback: callback, delay: delay }); return timeouts.length; }
    function clearTimeout() {}
    function MutationObserver(callback) {
        this.observe = function() { observerCallback = callback; };
        this.disconnect = function() { observerCallback = null; };
    }
    function drain() { while (microtasks.length) microtasks.shift()(); }
    function runNext() {
        drain();
        const index = timeouts.findIndex(timeout => timeout.delay < 1000);
        if (index >= 0) timeouts.splice(index, 1)[0].callback();
        drain();
    }
    var target = { videoId: 'src' };
    var playNext = {
        data: { serviceEndpoint: { queueAddEndpoint: { queueInsertPosition: 'INSERT_AFTER_CURRENT_VIDEO', queueTarget: target } } },
        click: function() { clicks += 1; }
    };
    var menuButton = { click: function() { menuItems = [playNext]; microtasks.push(() => observerCallback && observerCallback()); } };
    var queueItem = {
        data: { videoId: 'src' }, hasAttribute: () => false, classList: { contains: () => false },
        getAttribute: name => name === 'aria-current' ? 'true' : null
    };
    var bar = { querySelector: selector => selector.includes('ytmusic-menu-renderer button') ? menuButton : null };
    var document = {
        body: { click: function() {} },
        getElementById: () => null,
        querySelector: selector => selector === '[slot="player-bar"]' ? bar : null,
        querySelectorAll: selector => selector.includes('ytmusic-menu-popup-renderer') ? menuItems
            : selector.includes('ytmusic-player-queue') ? [queueItem] : []
    };
    var window = { location: { href: '' }, webkit: { messageHandlers: { singletonPlayer: { postMessage: m => messages.push(m) } } } };
    """

    @Test("Only https music.youtube.com URLs belong to the player")
    func musicURLs() throws {
        #expect(SingletonPlayerWebView.isMusicURL(URL(string: "https://music.youtube.com/watch?v=a")))
        #expect(!SingletonPlayerWebView.isMusicURL(URL(string: "http://music.youtube.com/")))
        #expect(!SingletonPlayerWebView.isMusicURL(URL(string: "https://www.youtube.com/watch?v=a")))
        let watch = SingletonPlayerWebView.watchURL(videoId: "a&b=c")
        let components = try #require(URLComponents(url: watch, resolvingAgainstBaseURL: false))
        #expect(components.path == "/watch")
        #expect(components.queryItems == [URLQueryItem(name: "v", value: "a&b=c")])
    }

    private static func messages(_ context: JSContext, type: String) -> [JSON] {
        let all = context.objectForKeyedSubscript("messages").toArray() ?? []
        return all.map { JSON(any: $0) }.filter { $0["type"].string == type }
    }
}

private extension MusicScriptTests {
    static func advanceOnAirPlay(_ harness: PlayerHarness, manual: Bool) async throws {
        if manual {
            await harness.player.next()
        } else {
            harness.end()
            try #require(await eventually { harness.player.currentTrack?.videoId == "v2" })
        }

        #expect(harness.web.loads.last?.videoId == "v2")
        #expect(harness.web.loads.last?.webReason == .airPlay)
        #expect(harness.player.nativeAudio == nil)
        #expect(!harness.web.calls.contains(.tearDown))
    }

    static func disconnectAirPlay(_ context: JSContext, harness: PlayerHarness) async throws {
        let player = harness.player
        harness.confirm()
        player.nativeAirPlay.disconnectGrace = .milliseconds(20)
        context.evaluateScript("fakeNow += 180000; dispatch('remote.connecting'); video.remote.state = 'disconnected'; dispatch('remote.disconnect');")
        #expect(context.exception == nil)
        #expect(Self.messages(context, type: "AIRPLAY_STATUS").map { $0["isConnected"].bool } == [true, false, true, false])
        try Self.deliverAirPlayStatus(context, to: harness)
        #expect(player.nativeAirPlay.isConfirmingDisconnect)
        try #require(await eventually { !player.nativeAirPlay.isConfirmingDisconnect })
        await player.next()
        #expect(player.binding.load?.videoId == "v3")
        #expect(player.nativeAudio != nil)
        #expect(!player.isAirPlaying)
    }

    static func deliverAirPlayStatus(_ context: JSContext, to harness: PlayerHarness) throws {
        let message = try #require(Self.messages(context, type: "AIRPLAY_STATUS").last)
        let event = try #require(MusicBridgeEvent(message))
        harness.player.webSync.handle(event)
    }
}
