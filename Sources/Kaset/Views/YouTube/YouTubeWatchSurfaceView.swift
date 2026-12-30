import SwiftUI
import WebKit

struct YouTubeWatchSurfaceView: NSViewRepresentable {
    @Environment(YouTubePlayerService.self) private var youtubePlayer

    let attachment: YouTubeWatchSurfaceAttachment

    func makeNSView(context _: Context) -> YouTubeWatchContainerView {
        let container = YouTubeWatchContainerView()
        container.layer?.backgroundColor = NSColor.black.cgColor
        return container
    }

    func updateNSView(_ nsView: YouTubeWatchContainerView, context _: Context) {
        nsView.attachment = self.attachment
        YouTubeWatchWebView.shared.ensureInHierarchy(container: nsView, player: self.youtubePlayer)
    }

    static func dismantleNSView(_ view: YouTubeWatchContainerView, coordinator _: ()) {
        view.cancelAttachment()
    }
}

@MainActor
enum YouTubeWatchSurfaceAttachment {
    case inline(videoId: String)
    case floating

    @discardableResult
    func claim(surface: NSView, in container: NSView, player: YouTubePlayerService) -> Bool {
        guard let video = player.currentVideo else { return false }
        switch self {
        case let .inline(videoId):
            guard player.surfaceLocation == .inline, video.videoId == videoId else { return false }
        case .floating:
            guard player.surfaceLocation == .floating else { return false }
        }
        guard surface.superview !== container else { return true }
        surface.removeFromSuperview()
        container.addSubview(surface)
        return true
    }
}

final class YouTubeWatchContainerView: NSView {
    var attachment: YouTubeWatchSurfaceAttachment?
    private var pendingAttachment: ((YouTubeWatchContainerView) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.postsFrameChangedNotifications = true
        self.wantsLayer = true
        self.layer?.masksToBounds = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attachWhenReady(_ attach: @escaping (YouTubeWatchContainerView) -> Void) {
        self.pendingAttachment = attach
        self.attachIfReady()
    }

    func cancelAttachment() {
        self.attachment = nil
        self.pendingAttachment = nil
    }

    private func attachIfReady() {
        guard let pendingAttachment, self.window != nil, !self.alignedWebViewFrame().isEmpty else { return }
        self.pendingAttachment = nil
        pendingAttachment(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        self.attachIfReady()
    }

    override func layout() {
        super.layout()
        self.attachIfReady()
        let alignedFrame = self.alignedWebViewFrame()
        guard !alignedFrame.isEmpty else { return }
        for subview in self.subviews where subview is WKWebView {
            subview.frame = alignedFrame
        }
    }

    func alignedWebViewFrame() -> NSRect {
        guard self.bounds.width > 0, self.bounds.height > 0 else { return .zero }
        if self.window != nil {
            return self.backingAlignedRect(self.bounds, options: .alignAllEdgesInward)
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        return Self.pixelAlignedBounds(self.bounds, backingScaleFactor: scale)
    }

    static func pixelAlignedBounds(_ bounds: NSRect, backingScaleFactor: CGFloat) -> NSRect {
        let scale = max(backingScaleFactor, 1.0)
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        let minX = ceil(bounds.minX * scale) / scale
        let minY = ceil(bounds.minY * scale) / scale
        let maxX = floor(bounds.maxX * scale) / scale
        let maxY = floor(bounds.maxY * scale) / scale
        guard maxX > minX, maxY > minY else { return .zero }
        return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
