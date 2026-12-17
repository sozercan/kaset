import AppKit
import Foundation
import Testing
@testable import Kaset

@Suite(.tags(.parser))
struct StoryboardSheetTests {
    private static let validSpec =
        "https://i.ytimg.com/sb/VIDEOID/storyboard3_L$L/$N.jpg?sqp=TOKEN" +
        "|48#27#100#10#10#0#default#PLACEHOLDERSIGH" +
        "|80#45#100#10#10#5000#M$M#PLACEHOLDERSIGH2"

    @Test("Parses a valid spec into an https ytimg sheet URL")
    func parsesValidSpec() throws {
        let sheet = try #require(StoryboardSheet(spec: Self.validSpec))
        #expect(sheet.sheetURLs.count == 1)
        let url = try #require(sheet.sheetURLs.first)
        #expect(url.scheme == "https")
        #expect(url.host == "i.ytimg.com")
        #expect(url.absoluteString.contains("storyboard3_L0/default.jpg"))
        #expect(url.absoluteString.contains("sigh=PLACEHOLDERSIGH"))
        #expect(!url.absoluteString.contains("$"))
    }

    @Test("sheetCount rounds up when frameCount is not a grid multiple")
    func sheetCountRoundsUp() throws {
        let spec = "https://i.ytimg.com/sb/V/storyboard3_L$L/$N.jpg?sqp=T" +
            "|48#27#60#5#5#0#default#SIGH"
        let sheet = try #require(StoryboardSheet(spec: spec))
        #expect(sheet.sheetURLs.count == 3)
    }

    @Test("cellRects caps the last sheet to the remaining real frames")
    func cellRectsCapsLastSheet() throws {
        let spec = "https://i.ytimg.com/sb/V/storyboard3_L$L/$N.jpg?sqp=T" +
            "|48#27#60#5#5#0#default#SIGH"
        let sheet = try #require(StoryboardSheet(spec: spec))
        let firstSheet = sheet.cellRects(forSheetAt: 0, pixelWidth: 250, height: 250)
        #expect(firstSheet.count == 25)
        let lastSheet = sheet.cellRects(forSheetAt: 2, pixelWidth: 250, height: 250)
        #expect(lastSheet.count == 10)
    }

    @Test("cellRects returns nothing for a sheet index past the frame count")
    func cellRectsEmptyPastEnd() throws {
        let sheet = try #require(StoryboardSheet(spec: Self.validSpec))
        #expect(sheet.cellRects(forSheetAt: 99, pixelWidth: 100, height: 100).isEmpty)
    }

    @Test("cellRects returns nothing when the sheet is too small to subdivide")
    func cellRectsEmptyForTinySheet() throws {
        let sheet = try #require(StoryboardSheet(spec: Self.validSpec))
        #expect(sheet.cellRects(forSheetAt: 0, pixelWidth: 4, height: 4).isEmpty)
    }

    @Test(
        "Rejects specs whose base resolves to a non-ytimg or non-https host",
        arguments: [
            "http://127.0.0.1/sb/V/storyboard3_L$L/$N.jpg?sqp=T|48#27#100#10#10#0#default#SIGH",
            "https://evil.example.com/sb/V/$N.jpg?sqp=T|48#27#100#10#10#0#default#SIGH",
            "http://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#10#10#0#default#SIGH",
            "https://notytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#10#10#0#default#SIGH",
        ]
    )
    func rejectsDisallowedHosts(spec: String) {
        #expect(StoryboardSheet(spec: spec) == nil)
    }

    @Test("Accepts subdomains of ytimg.com over https")
    func acceptsYtimgSubdomain() throws {
        let spec = "https://i9.ytimg.com/sb/V/storyboard3_L$L/$N.jpg?sqp=T" +
            "|48#27#100#10#10#0#default#SIGH"
        let sheet = try #require(StoryboardSheet(spec: spec))
        #expect(sheet.sheetURLs.first?.host == "i9.ytimg.com")
    }

    @Test("Rejects an empty or single-field spec")
    func rejectsMalformedSpec() {
        #expect(StoryboardSheet(spec: "") == nil)
        #expect(StoryboardSheet(spec: "https://i.ytimg.com/sb/V/$N.jpg") == nil)
    }

    @Test("Rejects a level whose field list is too short")
    func rejectsShortFieldList() {
        let spec = "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#10#10"
        #expect(StoryboardSheet(spec: spec) == nil)
    }

    @Test(
        "Rejects non-positive or non-numeric grid/frame values",
        arguments: [
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#0#10#0#default#S",
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#10#0#0#default#S",
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#0#10#10#0#default#S",
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#abc#10#10#0#default#S",
        ]
    )
    func rejectsInvalidDimensions(spec: String) {
        #expect(StoryboardSheet(spec: spec) == nil)
    }

    @Test(
        "Rejects oversized grid/frame values that exceed the security caps",
        arguments: [
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#9999#10#0#default#S",
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#100#10#9999#0#default#S",
            "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#999999999#10#10#0#default#S",
        ]
    )
    func rejectsOversizedDimensions(spec: String) {
        #expect(StoryboardSheet(spec: spec) == nil)
    }
}

@Suite(.tags(.model))
@MainActor
struct ColorMatchStyleTests {
    @Test("The shared picker persists independently of Color Match")
    func stylePersistence() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        let manager = isolated.make()
        #expect(!manager.deepColorMatchEnabled)
        #expect(manager.backgroundStyle == .still)
        #expect(ColorMatchStyle.allCases == [.still, .animated, .live])
        for style in ColorMatchStyle.allCases {
            #expect(!style.displayName.isEmpty)
            manager.backgroundStyle = style
            #expect(isolated.make().backgroundStyle == style)
            #expect(!isolated.make().deepColorMatchEnabled)
        }
    }

    @Test("Explicit YouTube preferences migrate once", arguments: [("soft", ColorMatchStyle.still), ("glow", .animated), ("live", .live)])
    func migrateStyle(old: String, expected: ColorMatchStyle) throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        isolated.set(old, .ambientBackdropStyle)
        let manager = isolated.make()
        #expect(manager.deepColorMatchEnabled)
        #expect(manager.backgroundStyle == expected)
        manager.deepColorMatchEnabled = false
        manager.backgroundStyle = .still
        let reloaded = isolated.make()
        #expect(!reloaded.deepColorMatchEnabled)
        #expect(reloaded.backgroundStyle == .still)
    }

    @Test("A disabled YouTube backdrop preserves the previous Color Match animation")
    func migrateAnimation() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        isolated.set(false, .ambientBackdropEnabled)
        isolated.set("live", .ambientBackdropStyle)
        isolated.set(true, .animatesBackground)
        isolated.set(true, .deepColorMatchEnabled)
        let manager = isolated.make()
        #expect(manager.deepColorMatchEnabled)
        #expect(manager.backgroundStyle == .animated)
    }

    @Test("Explicitly disabling Color Match takes precedence over Live")
    func preserveDisabled() throws {
        let isolated = try IsolatedSettings()
        defer { isolated.tearDown() }
        isolated.set(false, .deepColorMatchEnabled)
        isolated.set(true, .ambientBackdropEnabled)
        isolated.set("live", .ambientBackdropStyle)
        let manager = isolated.make()
        #expect(!manager.deepColorMatchEnabled)
        #expect(manager.backgroundStyle == .live)
    }

    @Test("Motion and power restrictions use static artwork", arguments: ColorMatchStyle.allCases)
    func staticFallback(style: ColorMatchStyle) {
        #expect(style.effective(reduceMotion: false, lowPower: false, reduceTransparency: false) == style)
        #expect(style.effective(reduceMotion: true, lowPower: false, reduceTransparency: false) == .still)
        #expect(style.effective(reduceMotion: false, lowPower: true, reduceTransparency: false) == .still)
        #expect(style.effective(reduceMotion: false, lowPower: false, reduceTransparency: true) == .still)
    }
}

@Suite(.tags(.model))
struct VideoColorSampleTests {
    @Test("Seeking picks the correct sheet and never samples padding")
    func seek() throws {
        let sheet = try #require(StoryboardSheet(spec: "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|48#27#5#2#2#0#M$M#SIGH"))
        #expect(sheet.frame(at: -1)?.cellIndex == 0)
        #expect(sheet.frame(at: 0.79)?.cellIndex == 3)
        #expect(sheet.frame(at: 0.8)?.sheetIndex == 1)
        #expect(sheet.frame(at: 1)?.cellIndex == 0)
        #expect(sheet.frame(at: 1.1)?.sheetIndex == 1)
        #expect(sheet.frame(at: .nan) == nil)
    }

    @Test("Missing storyboards use numbered stills and invalid timing skips sampling")
    func fallback() {
        #expect(VideoColorSample(videoId: "V", sheet: nil, progress: 2, duration: 0) == nil)
        #expect(VideoColorSample(videoId: "V", sheet: nil, progress: .nan, duration: 10) == nil)
        #expect(VideoColorSample(videoId: "V", sheet: nil, progress: 5, duration: 10)?.still?.lastPathComponent == "2.jpg")
        #expect(VideoColorSample(videoId: "V", sheet: nil, progress: 10, duration: 10)?.still?.lastPathComponent == "3.jpg")
    }

    @Test("Playback extracts different colors from two cells in one cached sheet")
    func framePalette() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = MockURLProtocol.makeMockSession { _ in throw URLError(.notConnectedToInternet) }
        let cache = ImageCache(directory: directory, session: session)
        let sheet = try #require(StoryboardSheet(spec: "https://i.ytimg.com/sb/V/$N.jpg?sqp=T|8#8#2#2#1#0#default#SIGH"))
        let url = try #require(sheet.sheetURLs.first)
        let context = try #require(CGContext(
            data: nil, width: 16, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 8, y: 0, width: 8, height: 8))
        let bitmap = try NSBitmapImageRep(cgImage: #require(context.makeImage()))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: cache.fileURL(for: url))
        let first = try #require(VideoColorSample(videoId: "V", sheet: sheet, progress: 0, duration: 100))
        let last = try #require(VideoColorSample(videoId: "V", sheet: sheet, progress: 100, duration: 100))
        let red = try #require(await first.palette(imageCache: cache)).lead.displayRGB
        let blue = try #require(await last.palette(imageCache: cache)).lead.displayRGB
        #expect(red.x > 0.9 && red.z < 0.1)
        #expect(blue.z > 0.9 && blue.x < 0.1)
        let missing = try #require(VideoColorSample(videoId: "V", sheet: nil, progress: 0, duration: 100))
        #expect(await missing.palette(imageCache: cache) == nil)
    }
}
