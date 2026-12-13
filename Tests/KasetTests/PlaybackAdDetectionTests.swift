import JavaScriptCore
import Testing
@testable import Kaset

@Suite("Playback ad detection", .tags(.service))
@MainActor
struct PlaybackAdDetectionTests {
    @Test("Both players identify interrupting ads", arguments: [false, true])
    func interruptingAds(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate("moviePlayer.classes['ad-interrupting'] = true;", in: context)

        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Both players identify ad media without a CSS marker", arguments: [false, true])
    func presentingAdPlayer(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            isMusic ? "musicApi.presentingType = 2;" : "moviePlayer.presentingType = 2;",
            in: context
        )

        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Both players request server-stitched ad state", arguments: [false, true])
    func serverStitchedAdState(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            """
            \(isMusic ? "musicApi" : "moviePlayer").getPresentingPlayerType = function(includeStitchedAds) {
                return includeStitchedAds === true ? 2 : 1;
            };
            """,
            in: context
        )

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

    @Test("A failing player API preserves CSS ad detection", arguments: [false, true])
    func failingAPIKeepsDOMFallback(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            """
            moviePlayer.getPresentingPlayerType = function() { throw new Error('not ready'); };
            musicApi.getPresentingPlayerType = moviePlayer.getPresentingPlayerType;
            moviePlayer.classes['ad-showing'] = true;
            """,
            in: context
        )

        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)

        #expect(context.evaluateScript("lastState().isAd").toBool())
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
