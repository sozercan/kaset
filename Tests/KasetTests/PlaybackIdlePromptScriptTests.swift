import Foundation
import JavaScriptCore
import Testing
import WebKit
@testable import Kaset

@Suite("Playback idle prompt", .tags(.service))
@MainActor
struct PlaybackIdlePromptScriptTests {
    @Test("Media start refreshes YouTube Music's idle clock", arguments: ["loadstart", "emptied", "play", "playing"])
    func mediaStartRefreshesIdleClock(eventName: String) throws {
        let context = try self.makeContext()
        try self.evaluate("window._lact = 1000; nowMs = 5000000;", in: context)

        try self.evaluate("fire('\(eventName)', video);", in: context)

        #expect(context.evaluateScript("window._lact").toInt32() == 5_000_000)
    }

    @Test("The idle clock is left for YouTube Music to initialize")
    func idleClockIsNotCreated() throws {
        let context = try self.makeContext()

        try self.evaluate("fire('playing', video);", in: context)

        #expect(context.evaluateScript("typeof window._lact").toString() == "undefined")
    }

    @Test("Events from other elements leave the idle clock alone")
    func nonMediaEventsAreIgnored() throws {
        let context = try self.makeContext()
        try self.evaluate("window._lact = 1000; nowMs = 5000000;", in: context)

        try self.evaluate("fire('play', { tagName: 'DIV' });", in: context)

        #expect(context.evaluateScript("window._lact").toInt32() == 1000)
    }

    @Test("Playing progress keeps the idle clock fresh without writing on every tick")
    func progressRefreshIsThrottled() throws {
        let context = try self.makeContext()
        try self.evaluate(
            """
            window._lact = 1000;
            nowMs = 5000000;
            fire('timeupdate', video);
            nowMs += 10000;
            fire('timeupdate', video);
            """,
            in: context
        )
        #expect(context.evaluateScript("window._lact").toInt32() == 5_000_000)

        try self.evaluate(
            "nowMs += \(PlaybackIdlePromptScript.activityRefreshIntervalMs); fire('timeupdate', video);",
            in: context
        )
        #expect(context.evaluateScript("window._lact").toInt32() == Int32(5_010_000 + PlaybackIdlePromptScript.activityRefreshIntervalMs))
    }

    @Test("Progress from paused media does not count as activity")
    func pausedProgressIsIgnored() throws {
        let context = try self.makeContext()
        try self.evaluate(
            "window._lact = 1000; nowMs = 5000000; video.paused = true; fire('timeupdate', video);",
            in: context
        )

        #expect(context.evaluateScript("window._lact").toInt32() == 1000)
    }

    @Test("An open idle prompt is confirmed when it pauses playback")
    func openPromptIsConfirmed() throws {
        let context = try self.makeContext()
        try self.evaluate("prompt.visible = true; fire('pause', video);", in: context)

        #expect(context.evaluateScript("button.clicks").toInt32() == 1)
        #expect(context.evaluateScript("timers.length").toInt32() == 0)
    }

    @Test("A prompt that opens just after the pause is still confirmed")
    func latePromptIsConfirmed() throws {
        let context = try self.makeContext()
        try self.evaluate(
            """
            fire('pause', video);
            advance(\(PlaybackIdlePromptScript.promptPollIntervalMs));
            advance(\(PlaybackIdlePromptScript.promptPollIntervalMs));
            prompt.visible = true;
            advance(\(PlaybackIdlePromptScript.promptPollIntervalMs));
            """,
            in: context
        )

        #expect(context.evaluateScript("button.clicks").toInt32() == 1)
        #expect(context.evaluateScript("timers.length").toInt32() == 0)
    }

    @Test("A closed prompt is never clicked and the watch stops")
    func closedPromptIsIgnored() throws {
        let context = try self.makeContext()
        try self.evaluate(
            """
            fire('pause', video);
            for (var i = 0; i < 40; i++) advance(\(PlaybackIdlePromptScript.promptPollIntervalMs));
            """,
            in: context
        )

        #expect(context.evaluateScript("button.clicks").toInt32() == 0)
        #expect(context.evaluateScript("timers.length").toInt32() == 0)
    }

    @Test("Repeated pauses share one prompt watch")
    func repeatedPausesShareOneWatch() throws {
        let context = try self.makeContext()
        try self.evaluate("fire('pause', video); fire('pause', video); fire('pause', video);", in: context)

        #expect(context.evaluateScript("timers.length").toInt32() == 1)
    }

    @Test("Confirming the prompt also refreshes the idle clock")
    func confirmingRefreshesIdleClock() throws {
        let context = try self.makeContext()
        try self.evaluate(
            "window._lact = 1000; nowMs = 5000000; prompt.visible = true; fire('pause', video);",
            in: context
        )

        #expect(context.evaluateScript("window._lact").toInt32() == 5_000_000)
    }

    @Test("Installing the script twice keeps one set of listeners")
    func installIsIdempotent() throws {
        let context = try self.makeContext()
        try self.evaluate(PlaybackIdlePromptScript.script, in: context)

        #expect(context.evaluateScript("document.listeners.pause.length").toInt32() == 1)
    }

    @Test("The music player installs the script at document start")
    func playerInstallsScript() throws {
        let harness = PlayerHarness()
        let manager = WebKitManager.makeTestInstance()
        let browser = SingletonPlayerWebView()
        var requests: [URL?] = []
        browser.loadRequest = { _, request in requests.append(request.url) }
        browser.bind(player: harness.player, webKitManager: manager)
        defer {
            browser.tearDown()
            harness.tearDown()
        }
        browser.load(MusicWebLoad(videoId: "a", startAt: 0, wantsPlayback: false))

        #expect(requests == [SingletonPlayerWebView.watchURL(videoId: "a")])
        let view = try #require(browser.webView)
        let script = try #require(view.configuration.userContentController.userScripts.first {
            $0.source == PlaybackIdlePromptScript.script
        })
        #expect(script.injectionTime == .atDocumentStart)
        #expect(script.isForMainFrameOnly)
    }

    private func makeContext() throws -> JSContext {
        let context = try #require(JSContext())
        try self.evaluate(
            """
            var window = globalThis;
            var nowMs = 1000000;
            Date.now = function() { return nowMs; };
            var timers = [];
            function setTimeout(callback, delay) { timers.push({ callback: callback, at: nowMs + (delay || 0) }); return timers.length; }
            function advance(ms) {
                nowMs += ms;
                var due = timers.filter(function(timer) { return timer.at <= nowMs; });
                timers = timers.filter(function(timer) { return timer.at > nowMs; });
                due.forEach(function(timer) { timer.callback(); });
            }
            var button = { clicks: 0, click: function() { this.clicks += 1; prompt.visible = false; } };
            var confirm = { querySelector: function(selector) { return selector === 'button' ? button : null; } };
            var prompt = {
                visible: false,
                getClientRects: function() { return this.visible ? [{}] : []; },
                querySelector: function(selector) { return selector.indexOf('yt-button-renderer') === 0 ? confirm : null; }
            };
            var video = { tagName: 'VIDEO', paused: false };
            var document = {
                listeners: {},
                addEventListener: function(name, handler) {
                    if (!this.listeners[name]) this.listeners[name] = [];
                    this.listeners[name].push(handler);
                },
                querySelectorAll: function(selector) {
                    return selector === 'ytmusic-you-there-renderer' ? [prompt] : [];
                }
            };
            function fire(name, target) {
                (document.listeners[name] || []).forEach(function(handler) { handler({ type: name, target: target }); });
            }
            """,
            in: context
        )
        try self.evaluate(PlaybackIdlePromptScript.script, in: context)
        return context
    }

    private func evaluate(_ script: String, in context: JSContext) throws {
        context.exception = nil
        context.evaluateScript(script)
        try #require(context.exception == nil, "JavaScript exception: \(context.exception?.toString() ?? "")")
    }
}
