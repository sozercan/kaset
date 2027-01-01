import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite("Playback Details layout", .serialized)
@MainActor
struct PlaybackDetailsLayoutTests {
    @Test("A longer translated fallback reason wraps within the popover")
    func translatedReasonWraps() throws {
        let harness = PlayerHarness()
        let originalLanguage = SettingsManager.shared.contentLanguage
        defer {
            AppLocalization.setLanguage(originalLanguage.languageCode)
            harness.tearDown()
        }
        var load = MusicWebLoad(videoId: "test", startAt: 0, wantsPlayback: false)
        load.webReason = .noAAC
        harness.player.binding = .loaded(load)

        func size(_ language: String) throws -> CGSize {
            AppLocalization.setLanguage(language)
            let view = PlaybackDetails()
                .environment(harness.player)
                .environment(\.locale, Locale(identifier: language))
            let image = try #require(ImageRenderer(content: view).nsImage)
            return image.size
        }

        let english = try size("en")
        let spanish = try size("es")
        #expect(spanish.width == english.width)
        #expect(spanish.height > english.height)
    }

    @Test("Popover matches appearance and keeps readable text contrast in full screen and player bar")
    func popoverContrastMatchesSurface() throws {
        let harness = PlayerHarness()
        let originalAppearance = NSApplication.shared.appearance
        defer {
            NSApplication.shared.appearance = originalAppearance
            harness.tearDown()
        }
        var load = MusicWebLoad(videoId: "test", startAt: 0, wantsPlayback: false)
        load.webReason = .noAAC
        harness.player.binding = .loaded(load)

        let palette = try #require(ArtworkPalette(swatches: [.init(color: OKLabColor(red: 0.2, green: 0.4, blue: 0.9), share: 1)]))
        let darkTheme = DeepColorTheme(palette: palette, depth: .immersive, colorScheme: .dark)
        let lightTheme = DeepColorTheme(palette: palette, depth: .ambient, colorScheme: .light)

        try PopoverContrastProbe.assertContrast(player: harness.player, app: .aqua, forcesDark: true, theme: nil, expected: .dark)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .aqua, forcesDark: true, theme: darkTheme, expected: .dark)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .darkAqua, forcesDark: true, theme: nil, expected: .dark)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .aqua, forcesDark: false, theme: nil, expected: .light)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .aqua, forcesDark: false, theme: lightTheme, expected: .light)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .aqua, forcesDark: false, theme: nil, whiteForeground: true, expected: .light)
        try PopoverContrastProbe.assertContrast(player: harness.player, app: .darkAqua, forcesDark: false, theme: nil, expected: .dark)
    }

    @Test("Open popover from player bar tracks live appearance changes")
    func popoverTracksLiveAppearanceChanges() throws {
        let harness = PlayerHarness()
        let originalAppearance = NSApplication.shared.appearance
        defer {
            NSApplication.shared.appearance = originalAppearance
            harness.tearDown()
        }
        var load = MusicWebLoad(videoId: "test", startAt: 0, wantsPlayback: false)
        load.webReason = .noAAC
        harness.player.binding = .loaded(load)

        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let host = NSHostingView(rootView: PopoverContrastProbe.makeHostView(player: harness.player, forcesDark: false, theme: nil, whiteForeground: false))
        let window = PopoverContrastProbe.makeHostWindow(content: host, appearance: nil)
        var popoverWindow: NSWindow?
        defer { PopoverContrastProbe.dismiss(popoverWindow, from: window) }

        popoverWindow = try PopoverContrastProbe.openPopover(in: window, host: host)
        let popover = try #require(popoverWindow)
        try PopoverContrastProbe.expectContrast(in: popover, expected: .light)

        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        try PopoverContrastProbe.expectContrast(in: popover, expected: .dark)

        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        try PopoverContrastProbe.expectContrast(in: popover, expected: .light)
    }
}

@MainActor
private enum PopoverContrastProbe {
    enum ExpectedTone {
        case light
        case dark
    }

    static func assertContrast(
        player: PlayerService,
        app: NSAppearance.Name,
        forcesDark: Bool,
        theme: DeepColorTheme?,
        whiteForeground: Bool = false,
        expected: ExpectedTone
    ) throws {
        NSApplication.shared.appearance = NSAppearance(named: app)
        let root = Self.makeHostView(player: player, forcesDark: forcesDark, theme: theme, whiteForeground: whiteForeground)
        let host = NSHostingView(rootView: root)
        let window = Self.makeHostWindow(content: host, appearance: NSAppearance(named: app))
        var popoverWindow: NSWindow?
        defer { Self.dismiss(popoverWindow, from: window) }

        popoverWindow = try Self.openPopover(in: window, host: host)
        let popover = try #require(popoverWindow)
        try Self.expectContrast(in: popover, expected: expected)
    }

    static func makeHostWindow(content host: NSHostingView<some View>, appearance: NSAppearance?) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 120),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.alphaValue = 0.01
        host.frame = NSRect(x: 0, y: 0, width: 220, height: 120)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        return window
    }

    static func openPopover(in window: NSWindow, host: NSView) throws -> NSWindow {
        let readyDeadline = Date().addingTimeInterval(2.5)
        while host.fittingSize.width <= 0, Date() < readyDeadline {
            Self.spin(for: 0.02)
            host.layoutSubtreeIfNeeded()
        }
        Self.spin(for: 0.02)
        let existingWindows = Set(NSApplication.shared.windows.map(ObjectIdentifier.init))
        try Self.sendClick(in: window, to: host)
        return try Self.waitForPopover(for: window, excluding: existingWindows)
    }

    static func expectContrast(in popoverWindow: NSWindow, expected: ExpectedTone, timeout: TimeInterval = 2.5) throws {
        let deadline = Date().addingTimeInterval(timeout)
        var isDarkSurface = false
        var pixels = (light: 0, dark: 0)
        while true {
            let surfaceAppearance = Self.popoverSurfaceAppearance(in: popoverWindow)
            isDarkSurface = surfaceAppearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
                .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            pixels = try Self.pixelCounts(in: popoverWindow)
            let matches = switch expected {
            case .dark: isDarkSurface && pixels.light > pixels.dark && pixels.light > 100
            case .light: !isDarkSurface && pixels.dark > pixels.light && pixels.dark > 100
            }
            if matches || Date() >= deadline {
                break
            }
            Self.spin(for: 0.02)
        }

        switch expected {
        case .dark:
            #expect(isDarkSurface)
            #expect(pixels.light > pixels.dark)
            #expect(pixels.light > 100)
        case .light:
            #expect(!isDarkSurface)
            #expect(pixels.dark > pixels.light)
            #expect(pixels.dark > 100)
        }
    }

    static func makeHostView(
        player: PlayerService,
        forcesDark: Bool,
        theme: DeepColorTheme?,
        whiteForeground: Bool
    ) -> some View {
        let base = PlaybackStatisticsButton(compact: !forcesDark)
            .padding(24)
            .environment(player)
            .environment(\.deepColorTheme, theme)
        return Group {
            if forcesDark {
                base.environment(\.colorScheme, .dark)
            } else if whiteForeground {
                base.foregroundStyle(.white, .white.opacity(0.8), .white.opacity(0.6))
            } else {
                base.deepColorText()
            }
        }
    }

    static func popoverSurfaceAppearance(in window: NSWindow) -> NSAppearance {
        if let frame = window.contentView?.superview,
           let backdrop = frame.subviews.first(where: {
               $0 is NSVisualEffectView || String(describing: type(of: $0)).contains("Glass")
           })
        {
            return backdrop.effectiveAppearance
        }
        return window.effectiveAppearance
    }

    static func pixelCounts(in window: NSWindow) throws -> (light: Int, dark: Int) {
        let view = try #require(window.contentView)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        var light = 0
        var dark = 0
        for row in 0 ..< rep.pixelsHigh {
            for col in 0 ..< rep.pixelsWide {
                guard let color = rep.colorAt(x: col, y: row)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                let luminance = 0.2126 * Double(color.redComponent) + 0.7152 * Double(color.greenComponent) + 0.0722 * Double(color.blueComponent)
                if luminance > 0.7 {
                    light += 1
                } else if luminance < 0.3 {
                    dark += 1
                }
            }
        }
        return (light, dark)
    }

    static func sendClick(in window: NSWindow, to view: NSView) throws {
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let timestamp = ProcessInfo.processInfo.systemUptime
        let down = try #require(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: point,
            modifierFlags: [],
            timestamp: timestamp,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let up = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: point,
            modifierFlags: [],
            timestamp: timestamp,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0
        ))
        window.sendEvent(down)
        window.sendEvent(up)
    }

    static func waitForPopover(for hostWindow: NSWindow, excluding existingWindows: Set<ObjectIdentifier>) throws -> NSWindow {
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            if let popover = hostWindow.childWindows?.first(where: {
                $0.isVisible && !existingWindows.contains(ObjectIdentifier($0))
            }) {
                return popover
            }
            if let popover = NSApplication.shared.windows.first(where: {
                $0.parent === hostWindow && $0.isVisible && !existingWindows.contains(ObjectIdentifier($0))
            }) {
                return popover
            }
            Self.spin(for: 0.02)
        }
        return try #require(hostWindow.childWindows?.first { !existingWindows.contains(ObjectIdentifier($0)) })
    }

    static func dismiss(_ popoverWindow: NSWindow?, from hostWindow: NSWindow) {
        if let popoverWindow {
            popoverWindow.orderOut(nil)
            popoverWindow.close()
            let deadline = Date().addingTimeInterval(2)
            while popoverWindow.isVisible, Date() < deadline {
                Self.spin(for: 0.02)
            }
        }
        hostWindow.orderOut(nil)
        hostWindow.contentView = nil
    }

    static func spin(for duration: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(duration))
    }
}
