import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite("Equalizer bars view")
@MainActor
struct EqualizerBarsViewTests {
    private static func attached(_ view: EqualizerBarsView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 40, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        view.frame = NSRect(x: 0, y: 0, width: EqualizerBarsView.contentWidth, height: 12)
        window.contentView?.addSubview(view)
        window.orderFrontRegardless()
        Self.spin { view.window?.occlusionState.contains(.visible) == true }
        view.layout()
        return window
    }

    private static func spin(until isReady: () -> Bool) {
        let deadline = Date().addingTimeInterval(2)
        while !isReady(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    private static func bars(_ view: EqualizerBarsView) -> [CALayer] {
        view.layer?.sublayers ?? []
    }

    private static func hostedColor(_ equalizer: EqualizerView, theme: DeepColorTheme?) throws -> NSColor {
        let host = NSHostingView(rootView: equalizer.environment(\.deepColorTheme, theme))
        host.frame = NSRect(x: 0, y: 0, width: 40, height: 12)
        host.layoutSubtreeIfNeeded()
        return try #require(Self.barsView(in: host)).color
    }

    private static func barsView(in view: NSView) -> EqualizerBarsView? {
        view as? EqualizerBarsView ?? view.subviews.lazy.compactMap(self.barsView).first
    }

    @Test("Bars animate in Core Animation once the window is visible")
    func animatesInWindow() {
        let view = EqualizerBarsView()
        view.frame = NSRect(x: 0, y: 0, width: EqualizerBarsView.contentWidth, height: 12)
        view.layout()
        #expect(Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") == nil })

        let window = Self.attached(view)
        let bars = Self.bars(view)
        #expect(bars.count == 3)
        #expect(bars.allSatisfy { ($0.animation(forKey: "equalizer") as? CABasicAnimation)?.repeatCount == .infinity })
        #expect(view.window === window)
        window.close()
    }

    @Test("Bars stop animating while the window is ordered out and resume when it is visible again")
    func suspendsWhileWindowHidden() {
        let view = EqualizerBarsView()
        let window = Self.attached(view)
        #expect(Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") != nil })

        window.orderOut(nil)
        Self.spin { Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") == nil } }
        #expect(Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") == nil })
        #expect(view.window === window)

        window.orderFrontRegardless()
        Self.spin { Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") != nil } }
        #expect(Self.bars(view).allSatisfy { ($0.animation(forKey: "equalizer") as? CABasicAnimation)?.repeatCount == .infinity })
        window.close()
    }

    @Test("Reduce Motion leaves the bars still")
    func reduceMotionStopsAnimation() {
        let view = EqualizerBarsView()
        view.reduceMotion = true
        let window = Self.attached(view)
        #expect(Self.bars(view).allSatisfy { $0.animation(forKey: "equalizer") == nil })
        #expect(view.window === window)
        window.close()
    }

    @Test("Bars use the configured color")
    func appliesColor() {
        let view = EqualizerBarsView()
        view.color = .white
        let window = Self.attached(view)
        view.updateLayer()
        let expected = NSColor.white.usingColorSpace(.sRGB)
        let colors = Self.bars(view).compactMap { $0.backgroundColor.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB) }
        #expect(colors.count == 3)
        #expect(colors.allSatisfy { $0 == expected })
        #expect(view.window === window)
        window.close()
    }

    @Test("An explicit color wins over the Deep Color Match accent, which wins over the brand accent")
    func resolvesColor() throws {
        let palette = try #require(ArtworkPalette(swatches: [.init(color: OKLabColor(red: 0.1, green: 0.1, blue: 0.9), share: 1)]))
        let theme = DeepColorTheme(palette: palette, depth: .ambient, colorScheme: .dark)
        #expect(try Self.hostedColor(EqualizerView(color: .white), theme: theme) == .white)
        #expect(try Self.hostedColor(EqualizerView(), theme: theme) == theme.accent.nsColor)
        #expect(try Self.hostedColor(EqualizerView(), theme: nil) == PackageResourceLookup.brandAccentNSColor)
    }
}
