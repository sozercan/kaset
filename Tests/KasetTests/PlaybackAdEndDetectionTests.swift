import JavaScriptCore
import Testing
@testable import Kaset

@Suite("Playback ad end detection", .tags(.service))
@MainActor
struct PlaybackAdEndDetectionTests {
    @Test("Music waits for content metadata after an early ad-end event", arguments: [false, true], [false, true])
    func musicAdEndBeforeMetadata(startsDuringAd: Bool, textReturnsFirst: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: true)
        if !startsDuringAd {
            try PlaybackAdDetectionHarness.installObserver(isMusic: true, in: context)
        }
        try PlaybackAdDetectionHarness.evaluate(
            """
            var contentData = currentData;
            currentData = { video_id: 'creative', title: 'Advertisement', author: 'Advertiser' };
            video.currentSrc = 'https://media.example/creative';
            video.currentTime = 0;
            video.duration = 30;
            musicApi.presentingType = 2;
            musicApi.fire('onAdStart');
            """,
            in: context
        )
        if startsDuringAd {
            try PlaybackAdDetectionHarness.installObserver(isMusic: true, in: context)
        }
        #expect(context.evaluateScript("lastState().isAd").toBool())

        if textReturnsFirst {
            try PlaybackAdDetectionHarness.evaluate(
                "currentData.title = contentData.title; currentData.author = contentData.author; fireVideoEvent('waiting');",
                in: context
            )
        }
        try PlaybackAdDetectionHarness.evaluate("musicApi.presentingType = 1; musicApi.fire('onAdEnd');", in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(PlaybackAdDetectionHarness.contentReturnsScript, in: context)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
        #expect(context.evaluateScript("lastState().videoId").toString() == "content")
        #expect(context.evaluateScript("lastState().title").toString() == "Song")
    }

    @Test("Both players accept requested content when its metadata leads the watch URL during an ad", arguments: [false, true])
    func requestedMetadataDuringAd(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            currentData = { video_id: 'next', title: 'Next song', author: 'Artist' };
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            activeApi.presentingType = 2;
            activeApi.fire('onAdStart');
            window.location.href = 'https://\(isMusic ? "music" : "www").youtube.com/watch?v=next';
            activeApi.presentingType = 1;
            activeApi.fire('onAdEnd');
            """,
            in: context
        )

        #expect(!context.evaluateScript("lastState().isAd").toBool())
        #expect(context.evaluateScript("lastState().videoId").toString() == "next")
    }

    @Test("Early ad-end events preserve native content state on both players", arguments: [false, true], [false, true])
    func earlyAdEndPreservesNativeState(isMusic: Bool, contentIDReturnsFirst: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var contentData = currentData;
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            currentData = { video_id: 'creative', title: 'Advertisement', author: 'Advertiser' };
            video.currentSrc = 'https://media.example/creative';
            video.currentTime = 0;
            video.duration = 30;
            activeApi.presentingType = 2;
            activeApi.fire('onAdStart');
            if (\(contentIDReturnsFirst)) currentData = contentData;
            activeApi.presentingType = 1;
            activeApi.fire('onAdEnd');
            """,
            in: context
        )
        let isAd = context.evaluateScript("lastState().isAd").toBool()
        let hasReadyMedia = context.evaluateScript("lastState().hasReadyMedia").toBool()
        if !isMusic {
            #expect(context.evaluateScript("video.__kasetBoundVideoId").toString() == "creative")
        }
        #expect(isAd)
        #expect(context.evaluateScript(PlaybackAdDetectionHarness.standaloneDetection).toBool())
        if !isMusic {
            PlaybackAdDetectionHarness.expectYouTubePlayerKeepsContent(context: context, isAd: isAd, hasReadyMedia: hasReadyMedia)
        }

        try PlaybackAdDetectionHarness.evaluate("currentData = null;", in: context)
        #expect(context.evaluateScript(PlaybackAdDetectionHarness.standaloneDetection).toBool())
        try PlaybackAdDetectionHarness.evaluate(PlaybackAdDetectionHarness.contentReturnsScript, in: context)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
        #expect(context.evaluateScript("lastState().videoId").toString() == "content")
    }

    @Test("Consecutive creatives remain ads between player ad signals", arguments: [false, true])
    func consecutiveAdCreatives(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var contentData = currentData;
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            currentData = { video_id: 'creative-one', title: 'First ad' };
            video.currentSrc = 'https://media.example/creative-one';
            video.currentTime = 0;
            video.duration = 30;
            activeApi.presentingType = 2;
            activeApi.fire('onAdStart');
            activeApi.presentingType = 1;
            currentData = { video_id: 'creative-two', title: 'Second ad' };
            video.currentSrc = 'https://media.example/creative-two';
            activeApi.fire('onAdEnd');
            """,
            in: context
        )

        if !isMusic {
            #expect(context.evaluateScript("video.__kasetBoundVideoId").toString() == "creative-two")
        }
        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(PlaybackAdDetectionHarness.contentReturnsScript, in: context)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
        if !isMusic {
            #expect(context.evaluateScript("video.__kasetBoundVideoId").toString() == "content")
        }
    }

    @Test("Recovery seeks wait for content when only the player API identifies an ad")
    func recoverySeekWaitsForContent() throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: false)
        try PlaybackAdDetectionHarness.installObserver(isMusic: false, in: context)
        try PlaybackAdDetectionHarness.evaluate("moviePlayer.presentingType = 2; video.__kasetBoundVideoId = 'content';", in: context)
        let script = YouTubeWatchCommandScripts.recoverySeek(token: 7, target: 42, videoId: "content")

        try PlaybackAdDetectionHarness.evaluate(script, in: context)

        #expect(context.evaluateScript("video.currentTime").toDouble() == 12)
        #expect(context.evaluateScript("window.__kasetSeek.target").toDouble() == 42)
    }
}
