import Foundation
import JavaScriptCore
import Synchronization
import Testing
@testable import Kaset

@Suite(.serialized, .tags(.api))
@MainActor
struct YouTubePlaybackAndHistoryRegressionTests {
    private final class AsyncOutOfOrderHistoryProtocol: URLProtocol {
        static let browseCount = Atomic<Int>(0)
        static let continuationTokens = Mutex<[String]>([])
        nonisolated(unsafe) static var pendingFirst: AsyncOutOfOrderHistoryProtocol?
        nonisolated(unsafe) static var firstStarted: AsyncGate?
        nonisolated(unsafe) static var secondStarted: AsyncGate?

        static func reset(firstStarted: AsyncGate, secondStarted: AsyncGate) {
            self.browseCount.store(0, ordering: .releasing)
            self.continuationTokens.withLock { $0.removeAll() }
            self.pendingFirst = nil
            self.firstStarted = firstStarted
            self.secondStarted = secondStarted
        }

        static func clear() {
            self.pendingFirst = nil
            self.firstStarted = nil
            self.secondStarted = nil
        }

        static func finishFirst(cursor: String) {
            guard let proto = self.pendingFirst, let url = proto.request.url else { return }
            self.pendingFirst = nil
            self.respond(proto, url: url, payload: Payloads.historyPayload(cursor: cursor))
        }

        private static func respond(_ proto: URLProtocol, url: URL, payload: [String: Any]) {
            guard let data = try? JSONSerialization.data(withJSONObject: payload),
                  let response = HTTPURLResponse(
                      url: url,
                      statusCode: 200,
                      httpVersion: nil,
                      headerFields: ["Content-Type": "application/json"]
                  )
            else { return }
            proto.client?.urlProtocol(proto, didReceive: response, cacheStoragePolicy: .notAllowed)
            proto.client?.urlProtocol(proto, didLoad: data)
            proto.client?.urlProtocolDidFinishLoading(proto)
        }

        override static func canInit(with _: URLRequest) -> Bool {
            true
        }

        override static func canonicalRequest(for request: URLRequest) -> URLRequest {
            request
        }

        override func startLoading() {
            guard let url = self.request.url,
                  let bodyData = try? Payloads.requestBodyData(self.request),
                  let body = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
            else { return }

            if let continuation = body["continuation"] as? String {
                Self.continuationTokens.withLock { $0.append(continuation) }
                Self.respond(self, url: url, payload: Payloads.historyContinuationPayload(nextCursor: "history-page-3"))
                return
            }

            let callIndex = Self.browseCount.wrappingAdd(1, ordering: .acquiringAndReleasing).newValue
            if callIndex == 1 {
                Self.pendingFirst = self
                let gate = Self.firstStarted
                Task { await gate?.open() }
            } else {
                Self.respond(self, url: url, payload: Payloads.historyPayload(cursor: "fresh-history-cursor"))
                let gate = Self.secondStarted
                Task { await gate?.open() }
            }
        }

        override func stopLoading() {}
    }

    @Test("Overlapping getHistory responses completing out of order keep newest cursor")
    func overlappingHistoryResponsesKeepNewestCursor() async throws {
        APICache.shared.invalidateAll()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AsyncOutOfOrderHistoryProtocol.self]
        let session = URLSession(configuration: configuration)

        let firstStarted = AsyncGate()
        let secondStarted = AsyncGate()
        AsyncOutOfOrderHistoryProtocol.reset(firstStarted: firstStarted, secondStarted: secondStarted)
        defer { AsyncOutOfOrderHistoryProtocol.clear() }

        let webKitManager = WebKitManager.makeTestInstance()
        let authCookie = try #require(HTTPCookie(properties: [
            .name: "__Secure-3PAPISID",
            .value: "mock-token",
            .domain: ".youtube.com",
            .path: "/",
        ]))
        await webKitManager.dataStore.httpCookieStore.setCookie(authCookie)
        let authService = AuthService(webKitManager: webKitManager)
        authService.completeLogin(sapisid: "mock-token")
        let resolver = YTMusicAPIKeyResolver(session: session, environment: { name in
            name == YTMusicAPIKeyResolver.environmentVariable ? "mock-token" : nil
        })
        let client = YTMusicClient(
            authService: authService,
            webKitManager: webKitManager,
            session: session,
            apiKeyResolver: resolver
        )

        async let firstHistory = client.getHistory()
        await firstStarted.wait()

        async let secondHistory = client.getHistory()
        await secondStarted.wait()
        _ = try await secondHistory

        AsyncOutOfOrderHistoryProtocol.finishFirst(cursor: "stale-history-cursor")
        _ = try await firstHistory

        _ = try await client.getHistoryContinuation()
        let recordedTokens = AsyncOutOfOrderHistoryProtocol.continuationTokens.withLock { $0 }
        #expect(recordedTokens == ["fresh-history-cursor"])
    }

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

    private enum Payloads {
        static func requestBodyData(_ request: URLRequest) throws -> Data {
            if let body = request.httpBody {
                return body
            }
            guard let stream = request.httpBodyStream else {
                return Data()
            }
            stream.open()
            defer { stream.close() }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count > 0 {
                    data.append(buffer, count: count)
                } else {
                    break
                }
            }
            return data
        }

        static func historyPayload(cursor: String) -> [String: Any] {
            [
                "contents": [
                    "singleColumnBrowseResultsRenderer": [
                        "tabs": [[
                            "tabRenderer": [
                                "content": [
                                    "sectionListRenderer": [
                                        "contents": [],
                                        "continuations": [[
                                            "nextContinuationData": [
                                                "continuation": cursor,
                                            ],
                                        ]],
                                    ],
                                ],
                            ],
                        ]],
                    ],
                ],
            ]
        }

        static func historyContinuationPayload(nextCursor: String) -> [String: Any] {
            [
                "continuationContents": [
                    "sectionListContinuation": [
                        "contents": [],
                        "continuations": [[
                            "nextContinuationData": [
                                "continuation": nextCursor,
                            ],
                        ]],
                    ],
                ],
            ]
        }
    }
}
