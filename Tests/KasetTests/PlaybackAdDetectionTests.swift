import JavaScriptCore
import Testing
@testable import Kaset

@Suite("Playback ad detection", .tags(.service))
@MainActor
struct PlaybackAdDetectionTests {
    @Test(
        "Both players identify ads by CSS class, by server-stitched state, and by class when the player API fails",
        arguments: [false, true],
        [
            "moviePlayer.classes['ad-interrupting'] = true;",
            "api.getPresentingPlayerType = function(includeStitchedAds) { return includeStitchedAds === true ? 2 : 1; };",
            "musicApi.getPresentingPlayerType = moviePlayer.getPresentingPlayerType = function() { throw new Error('not ready'); }; moviePlayer.classes['ad-showing'] = true;",
        ]
    )
    func adsAreDetected(isMusic: Bool, setup: String) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate("var api = \(isMusic ? "musicApi" : "moviePlayer"); \(setup)", in: context)

        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Ordinary and remote playback do not become ads", arguments: [false, true])
    func contentIsNotAnAd(isMusic: Bool) throws {
        for presentingType in ["1", "3", "undefined", "null", "'2'"] {
            let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
            try PlaybackAdDetectionHarness.evaluate(
                "moviePlayer.presentingType = \(presentingType); musicApi.presentingType = \(presentingType);",
                in: context
            )

            try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

            #expect(!context.evaluateScript("lastState().isAd").toBool())
        }
    }

    @Test("A failed API probe does not interrupt state updates", arguments: [false, true])
    func failedAPIProbe(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            """
            moviePlayer.getPresentingPlayerType = function() { throw new Error('not ready'); };
            musicApi.presentingType = 2;
            """,
            in: context
        )

        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool() == isMusic)
        #expect(context.evaluateScript("lastState().progress").toDouble() == 12)
    }

    @Test("Paused players report ad class changes without media events", arguments: [false, true])
    func pausedAdTransitions(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            postedMessages = [];
            moviePlayer.classes['ad-showing'] = true;
            notifyClassChange(moviePlayer);
            """,
            in: context
        )
        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(
            """
            notifyClassChange(moviePlayer);
            delete moviePlayer.classes['ad-showing'];
            notifyClassChange(moviePlayer);
            """,
            in: context
        )
        #expect(context.evaluateScript("stateCount()").toInt32() == 2)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Ad player events report transitions while paused", arguments: [false, true], ["onAdStart", "onAdStateChange"])
    func playerAdEvents(isMusic: Bool, event: String) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            postedMessages = [];
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            activeApi.presentingType = 2;
            activeApi.fire('\(event)');
            """,
            in: context
        )
        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate("activeApi.presentingType = 1; activeApi.fire('onAdEnd');", in: context)
        #expect(context.evaluateScript("stateCount()").toInt32() == 2)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
    }
}
