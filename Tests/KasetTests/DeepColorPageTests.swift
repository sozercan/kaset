import AppKit
import SwiftUI
import Testing
@testable import Kaset

@Suite("Deep Color pages")
@MainActor
struct DeepColorPageTests {
    private static let palette = ArtworkPalette(swatches: [.init(color: OKLabColor(red: 0.9, green: 0.2, blue: 0.2), share: 1)])

    @Test("A page closes on the source that opened it when the source changes")
    func sourceSwitch() async {
        let settings = SettingsManager.shared
        let original = settings.deepColorMatchEnabled
        settings.deepColorMatchEnabled = true
        defer { settings.deepColorMatchEnabled = original }

        let music = DeepColorService(handoffDelay: .zero) { _ in await Self.palette }
        let video = DeepColorService(handoffDelay: .zero) { _ in await Self.palette }
        let model = SourcePagesModel()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SourcePages(model: model, music: music, video: video))
        window.orderFrontRegardless()
        defer { window.close() }

        await Self.wait { music.pagePalette != nil }
        #expect(music.pagePalette == Self.palette)

        model.source = .video
        await Self.wait { music.pagePalette == nil }
        #expect(music.pagePalette == nil)
        #expect(video.pagePalette == nil)

        model.source = .music
        await Self.wait { music.pagePalette != nil }
        #expect(music.pagePalette == Self.palette)

        model.showsPage = false
        await Self.wait { music.pagePalette == nil }
        #expect(music.pagePalette == nil)
    }

    private static func wait(until isReady: () -> Bool) async {
        for _ in 0 ..< 200 where !isReady() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

@MainActor
@Observable
private final class SourcePagesModel {
    var source = AppSource.music
    var showsPage = true
}

private struct SourcePages: View {
    let model: SourcePagesModel
    let music: DeepColorService
    let video: DeepColorService

    var body: some View {
        Group {
            if self.model.source == .music, self.model.showsPage {
                Color.clear.deepColorPage(artwork: [URL(fileURLWithPath: "/artwork")])
            } else {
                Color.clear
            }
        }
        .environment(self.model.source == .music ? self.music : self.video)
    }
}
