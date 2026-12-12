import AppKit

@MainActor
final class YouTubeVideoWindowResizeGuard: NSObject, NSWindowDelegate {
    private let minContentSize: NSSize
    private var onDidFailToEnterFullScreen: ((NSWindow) -> Void)?
    private var onDidFailToExitFullScreen: ((NSWindow) -> Void)?

    init(
        minContentSize: NSSize,
        onDidFailToEnterFullScreen: ((NSWindow) -> Void)? = nil,
        onDidFailToExitFullScreen: ((NSWindow) -> Void)? = nil
    ) {
        self.minContentSize = minContentSize
        self.onDidFailToEnterFullScreen = onDidFailToEnterFullScreen
        self.onDidFailToExitFullScreen = onDidFailToExitFullScreen
        super.init()
    }

    func invalidate() {
        self.onDidFailToEnterFullScreen = nil
        self.onDidFailToExitFullScreen = nil
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        self.onDidFailToEnterFullScreen?(window)
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        self.onDidFailToExitFullScreen?(window)
    }

    static func normalizedContentSize(
        for proposed: NSSize,
        minContentSize: NSSize,
        current: NSSize? = nil
    ) -> NSSize {
        let heightDriven: Bool = if let current {
            abs(proposed.height - current.height) > abs(proposed.width - current.width)
        } else {
            false
        }

        if heightDriven {
            let height = max(proposed.height, minContentSize.height)
            var width = (height * 16 / 9).rounded()
            if width < minContentSize.width {
                width = minContentSize.width
            }
            return NSSize(width: width, height: height)
        }

        let width = max(proposed.width, minContentSize.width)
        var height = (width * 9 / 16).rounded()
        if height < minContentSize.height {
            height = minContentSize.height
        }
        return NSSize(width: width, height: height)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard !sender.styleMask.contains(.fullScreen) else { return frameSize }
        let proposedFrame = NSRect(origin: .zero, size: frameSize)
        let proposedContent = sender.contentRect(forFrameRect: proposedFrame).size
        let currentContent = sender.contentRect(forFrameRect: sender.frame).size
        let clampedContent = Self.normalizedContentSize(
            for: proposedContent,
            minContentSize: self.minContentSize,
            current: currentContent
        )
        let clampedFrame = sender.frameRect(forContentRect: NSRect(origin: .zero, size: clampedContent))
        return clampedFrame.size
    }
}
