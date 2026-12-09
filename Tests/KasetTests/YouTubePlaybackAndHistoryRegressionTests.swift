import Foundation
import JavaScriptCore
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api))
@MainActor
struct YouTubePlaybackAndHistoryRegressionTests {
    @Test("Recovery seek confirms on typed seeked, recovers delayed snapback, and ignores replaced media expiry")
    func recoverySeekTypedEventsAndSnapback() throws {
        let context = try self.makeRecoveryObserverContext(
            videoId: "abc",
            pendingSeek: 42,
            pendingSeekVideoId: "abc"
        )
        context.evaluateScript(
            """
            video.seeking = true;
            video.currentTime = 42;
            listeners.timeupdate({ type: 'timeupdate', currentTarget: video });
            """
        )
        #expect(!context.evaluateScript("messages.some(function(m) { return m.pendingSeekApplied === true; })").toBool())
        #expect(context.evaluateScript("window.__kasetPendingSeek").toDouble() == 42)

        context.evaluateScript(
            """
            video.seeking = false;
            video.currentTime = 42;
            listeners.seeked({ type: 'seeked', currentTarget: video });
            """
        )
        #expect(context.evaluateScript("messages.some(function(m) { return m.pendingSeekApplied === true; })").toBool())
        #expect(context.evaluateScript("window.__kasetPendingSeek === null").toBool())
        #expect(context.evaluateScript("typeof window.__kasetPendingSeekConfirmHandler === 'function'").toBool())

        context.evaluateScript(
            """
            video.currentTime = 48;
            listeners.timeupdate({ type: 'timeupdate', currentTarget: video });
            """
        )
        #expect(context.evaluateScript("video.currentTime").toDouble() == 48)

        context.evaluateScript(
            """
            video.currentTime = 0;
            listeners.timeupdate({ type: 'timeupdate', currentTarget: video });
            """
        )
        #expect(context.evaluateScript("video.currentTime").toDouble() == 42)
        #expect(context.evaluateScript("window.__kasetPendingSeekRetried").toBool())
        #expect(context.evaluateScript("window.__kasetPendingSeekConfirmHandler === null").toBool())
        #expect(context.evaluateScript("scheduledTimeouts[0].cancelled").toBool())

        context.evaluateScript(
            """
            video.currentTime = 0;
            listeners.timeupdate({ type: 'timeupdate', currentTarget: video });
            """
        )
        #expect(context.evaluateScript("video.currentTime").toDouble() == 0)

        let replacementContext = try self.makeRecoveryObserverContext(
            videoId: "abc",
            pendingSeek: 42,
            pendingSeekVideoId: "abc"
        )
        replacementContext.evaluateScript(
            """
            video.seeking = false;
            video.currentTime = 42;
            listeners.seeked({ type: 'seeked', currentTarget: video });
            video.currentTime = 5;
            video.currentSrc = 'https://media.example/replacement';
            video.__kasetMediaGeneration += 1;
            runNextTimeout();
            """
        )
        #expect(replacementContext.evaluateScript("video.currentTime").toDouble() == 5)
        #expect(replacementContext.evaluateScript("window.__kasetPendingSeekConfirmHandler === null").toBool())
    }

    private func makeRecoveryObserverContext(
        videoId: String,
        pendingSeek: Double,
        pendingSeekVideoId: String
    ) throws -> JSContext {
        let context = try #require(JSContext())
        let videoIdLiteral = YouTubeWatchWebView.jsStringLiteral(videoId)
        let pendingSeekVideoIdLiteral = YouTubeWatchWebView.jsStringLiteral(pendingSeekVideoId)
        context.evaluateScript(
            """
            var window = globalThis;
            var messages = [];
            var scheduledTimeouts = [];
            var cancelledTimeoutIds = [];
            var nextTimeoutId = 1;
            var listeners = {};
            var currentDataVideoId = \(videoIdLiteral);
            var console = { log: function() {} };
            function setInterval() { return 0; }
            function setTimeout(callback) {
                var id = nextTimeoutId++;
                scheduledTimeouts.push({ id: id, callback: callback, cancelled: false });
                return id;
            }
            function clearTimeout(id) {
                cancelledTimeoutIds.push(id);
                for (var i = 0; i < scheduledTimeouts.length; i++) {
                    if (scheduledTimeouts[i].id === id) {
                        scheduledTimeouts[i].cancelled = true;
                    }
                }
            }
            function runNextTimeout() {
                while (scheduledTimeouts.length > 0) {
                    var entry = scheduledTimeouts.shift();
                    if (entry && !entry.cancelled && entry.callback) {
                        entry.callback();
                        return;
                    }
                }
            }
            var video = {
                paused: false,
                ended: false,
                seeking: false,
                currentTime: 0,
                duration: 100,
                readyState: 1,
                currentSrc: 'https://media.example/abc',
                volume: 1,
                muted: false,
                seekable: {
                    length: 1,
                    start: function() { return 0; },
                    end: function() { return 100; }
                },
                addEventListener: function(name, callback) { listeners[name] = callback; },
                play: function() {
                    this.paused = false;
                    this.ended = false;
                    if (listeners.play) { listeners.play({ type: 'play', currentTarget: this }); }
                    if (listeners.playing) { listeners.playing({ type: 'playing', currentTarget: this }); }
                },
                pause: function() {
                    this.paused = true;
                    if (listeners.pause) { listeners.pause({ type: 'pause', currentTarget: this }); }
                }
            };
            var player = {
                classList: { contains: function() { return false; } },
                getPresentingPlayerType: function() { return 1; },
                addEventListener: function() {},
                getVideoData: function() {
                    return { video_id: currentDataVideoId, title: 'Title' };
                },
                unMute: function() {}
            };
            var document = {
                title: 'Title - YouTube',
                getElementById: function(id) { return id === 'movie_player' ? player : null; },
                querySelector: function(selector) {
                    return selector === '#movie_player video' || selector === 'video' ? video : null;
                }
            };
            window.webkit = {
                messageHandlers: {
                    youtubePlayer: {
                        postMessage: function(message) { messages.push(message); }
                    }
                }
            };
            window.__kasetDocumentGeneration = 7;
            window.__kasetPendingSeek = \(pendingSeek);
            window.__kasetPendingSeekVideoId = \(pendingSeekVideoIdLiteral);
            """
        )
        context.evaluateScript(YouTubeWatchWebView.observerScript)
        return context
    }
}
