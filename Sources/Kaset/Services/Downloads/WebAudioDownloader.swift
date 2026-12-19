import AppKit
import Foundation
import WebKit

@MainActor
final class WebAudioDownloader: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let handlerName = "webAudioDownloader"

    private static let hookScript = """
    (function() {
        const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.webAudioDownloader;
        if (!handler) return;
        let finished = false;
        const origIsType = MediaSource.isTypeSupported.bind(MediaSource);
        MediaSource.isTypeSupported = function(mime) {
            if (mime && mime.includes('webm')) return false;
            return origIsType(mime);
        };
        const origEnd = MediaSource.prototype.endOfStream;
        MediaSource.prototype.endOfStream = function() {
            if (this._hasAudioChunks && !finished) {
                finished = true;
                handler.postMessage({type: 'END'});
            }
            return origEnd.apply(this, arguments);
        };
        const origAddSB = MediaSource.prototype.addSourceBuffer;
        MediaSource.prototype.addSourceBuffer = function(mime) {
            const ms = this;
            const sb = origAddSB.apply(this, arguments);
            if (mime && mime.includes('audio')) {
                const origAppend = sb.appendBuffer;
                sb.appendBuffer = function(buf) {
                    const bytes = new Uint8Array(buf instanceof ArrayBuffer ? buf : buf.buffer, buf.byteOffset || 0, buf.byteLength);
                    if (bytes.byteLength > 0) {
                        ms._hasAudioChunks = true;
                        let bin = '';
                        const chunk = 0x8000;
                        for (let i = 0; i < bytes.length; i += chunk) {
                            bin += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
                        }
                        const v = document.querySelector('video, audio');
                        const duration = (v && isFinite(v.duration)) ? v.duration : 0;
                        const bufferedEnd = sb.buffered.length > 0 ? sb.buffered.end(sb.buffered.length - 1) : 0;
                        handler.postMessage({type: 'CHUNK', b64: btoa(bin), duration: duration, bufferedEnd: bufferedEnd});
                    }
                    return origAppend.apply(this, arguments);
                };
                const advance = () => {
                    if (finished) return;
                    const v = document.querySelector('video, audio');
                    if (!v) return;
                    if (v.paused) {
                        v.play().catch(() => {});
                    }
                    if (sb.buffered.length === 0) return;
                    const end = sb.buffered.end(sb.buffered.length - 1);
                    const duration = isFinite(v.duration) ? v.duration : 0;
                    if (duration > 0 && end >= duration - 0.5) {
                        setTimeout(() => {
                            if (!finished) {
                                finished = true;
                                clearInterval(timer);
                                handler.postMessage({type: 'END', duration: duration});
                            }
                        }, 400);
                    } else if (duration > 0 && end > 0 && !v.seeking && v.currentTime < end - 0.5) {
                        v.currentTime = end - 0.1;
                    }
                };
                const timer = setInterval(advance, 400);
                sb.addEventListener('updateend', advance);
            }
            return sb;
        };
        const muteMedia = () => {
            document.querySelectorAll('video, audio').forEach(el => {
                el.muted = true;
                el.volume = 0;
            });
        };
        const observer = new MutationObserver(muteMedia);
        if (document.documentElement) {
            observer.observe(document.documentElement, { childList: true, subtree: true });
        }
        document.addEventListener('DOMContentLoaded', muteMedia);
    })();
    """

    private var window: NSWindow?
    private var webView: WKWebView?
    private var fileHandle: FileHandle?
    private var receivedBytes: Int64 = 0
    private var lastDuration: TimeInterval?
    private var onProgress: ((Double) -> Void)?
    private var continuation: CheckedContinuation<(Int64, TimeInterval?), any Error>?
    private var inactivityTask: Task<Void, Never>?

    func downloadAudio(
        videoId: String,
        to tempURL: URL,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws -> (Int64, TimeInterval?) {
        guard let watchURL = URL(string: "https://music.youtube.com/watch?v=\(videoId)") else {
            throw StreamResolutionError.invalidURL
        }

        if FileManager.default.fileExists(atPath: tempURL.path) {
            try FileManager.default.removeItem(at: tempURL)
        }
        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        self.fileHandle = try FileHandle(forWritingTo: tempURL)
        self.receivedBytes = 0
        self.lastDuration = nil
        self.onProgress = onProgress

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                let config = WKWebViewConfiguration()
                config.websiteDataStore = WebKitManager.shared.dataStore
                config.mediaTypesRequiringUserActionForPlayback = []
                let script = WKUserScript(source: Self.hookScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
                config.userContentController.addUserScript(script)
                config.userContentController.add(self, name: Self.handlerName)

                let origin = NSScreen.main?.visibleFrame.origin ?? .zero
                let window = NSWindow(
                    contentRect: NSRect(x: origin.x, y: origin.y, width: 320, height: 240),
                    styleMask: [.borderless],
                    backing: .buffered,
                    defer: false
                )
                window.isReleasedWhenClosed = false
                window.alphaValue = 0.001
                window.ignoresMouseEvents = true
                window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
                let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 240), configuration: config)
                webView.customUserAgent = WebKitManager.userAgent
                webView.navigationDelegate = self
                window.contentView = webView
                window.orderFrontRegardless()
                self.window = window
                self.webView = webView

                self.resetInactivityTimeout()
                webView.load(URLRequest(url: watchURL))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(with: .failure(CancellationError()))
            }
        }
    }

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let type = body["type"] as? String
        else { return }
        let b64 = body["b64"] as? String
        let duration = body["duration"] as? Double
        let bufferedEnd = body["bufferedEnd"] as? Double
        Task { @MainActor [weak self] in
            self?.handleMessage(type: type, b64: b64, duration: duration, bufferedEnd: bufferedEnd)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(StreamResolutionError.networkError(underlying: error)))
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error) {
        Task { @MainActor [weak self] in
            self?.finish(with: .failure(StreamResolutionError.networkError(underlying: error)))
        }
    }

    private func handleMessage(type: String, b64: String?, duration: Double?, bufferedEnd: Double?) {
        guard self.continuation != nil else { return }
        if let duration, duration > 0 {
            self.lastDuration = duration
        }
        switch type {
        case "CHUNK":
            self.resetInactivityTimeout()
            if let b64, let data = Data(base64Encoded: b64), !data.isEmpty {
                do {
                    try self.fileHandle?.write(contentsOf: data)
                    self.receivedBytes += Int64(data.count)
                } catch {
                    self.finish(with: .failure(error))
                    return
                }
            }
            if let duration, duration > 0, let bufferedEnd {
                self.onProgress?(min(0.99, max(0, bufferedEnd / duration)))
            }
        case "END":
            if self.receivedBytes >= 4096 {
                self.onProgress?(1)
                self.finish(with: .success((self.receivedBytes, self.lastDuration)))
            }
        default:
            break
        }
    }

    private func resetInactivityTimeout() {
        self.inactivityTask?.cancel()
        self.inactivityTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled, let self else { return }
            self.finish(with: .failure(StreamResolutionError.noCompatibleAudioFormat))
        }
    }

    private func finish(with result: Result<(Int64, TimeInterval?), any Error>) {
        self.inactivityTask?.cancel()
        self.inactivityTask = nil
        try? self.fileHandle?.close()
        self.fileHandle = nil
        self.onProgress = nil
        let cont = self.continuation
        self.continuation = nil
        self.tearDown()
        cont?.resume(with: result)
    }

    private func tearDown() {
        if let webView = self.webView {
            self.webView = nil
            webView.pauseAllMediaPlayback(completionHandler: nil)
            webView.navigationDelegate = nil
            webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
            webView.loadHTMLString("", baseURL: nil)
        }
        if let window = self.window {
            self.window = nil
            window.close()
        }
    }
}
