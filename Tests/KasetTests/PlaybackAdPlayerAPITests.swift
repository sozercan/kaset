import JavaScriptCore
import Testing
@testable import Kaset

@Suite("Playback ad player API", .tags(.service))
@MainActor
struct PlaybackAdPlayerAPITests {
    @Test("Player replacement reconnects ad observation without stale listeners", arguments: [false, true])
    func replacementPlayer(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        let playerAPI = isMusic ? "musicPlayer.playerApi" : "moviePlayer"
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var oldPlayer = \(playerAPI);
            var replacementPlayer = makePlayer();
            \(playerAPI) = replacementPlayer;
            replacementPlayer.presentingType = 2;
            notifyChildrenChanged();
            timers.splice(0).forEach(function(callback) { callback(); });
            notifyChildrenChanged();
            timers.splice(0).forEach(function(callback) { callback(); });
            """,
            in: context
        )
        #expect(context.evaluateScript("lastState().isAd").toBool())
        #expect(context.evaluateScript("replacementPlayer.listeners.onAdStart.length").toInt32() == 1)

        try PlaybackAdDetectionHarness.evaluate("postedMessages = []; oldPlayer.fire('onAdStart');", in: context)
        #expect(context.evaluateScript("stateCount()").toInt32() == 0)
        try PlaybackAdDetectionHarness.evaluate("replacementPlayer.presentingType = 1; replacementPlayer.fire('onAdEnd');", in: context)
        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(!context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(
            "postedMessages = []; moviePlayer.classes['ad-showing'] = true; notifyClassChange(moviePlayer);",
            in: context
        )
        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Ad listeners attach when the player API initializes late", arguments: [false, true], [false, true])
    func latePlayerAPI(isMusic: Bool, notifiesChildren: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            var playerAddEventListener = activeApi.addEventListener;
            var presentingPlayerType = activeApi.getPresentingPlayerType;
            delete activeApi.getPresentingPlayerType;
            activeApi.addEventListener = function() {};
            """,
            in: context
        )
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            activeApi.getPresentingPlayerType = presentingPlayerType;
            activeApi.addEventListener = playerAddEventListener;
            if (\(notifiesChildren)) notifyChildrenChanged();
            timers.splice(0).forEach(function(callback) { callback(); });
            postedMessages = [];
            activeApi.presentingType = 2;
            activeApi.fire('onAdStart');
            """,
            in: context
        )

        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Music ad listeners attach when the API object appears without DOM changes")
    func lateMusicAPIObject() throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: true)
        try PlaybackAdDetectionHarness.evaluate("delete musicPlayer.playerApi;", in: context)
        try PlaybackAdDetectionHarness.installObserver(isMusic: true, in: context)

        try PlaybackAdDetectionHarness.evaluate(
            """
            musicPlayer.playerApi = musicApi;
            timers.splice(0).forEach(function(callback) { callback(); });
            postedMessages = [];
            musicApi.presentingType = 2;
            musicApi.fire('onAdStart');
            """,
            in: context
        )

        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("API hookup retries stop after readiness or the retry limit", arguments: [false, true])
    func apiAttachmentRetriesStop(apiBecomesReady: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: false)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var presentingPlayerType = moviePlayer.getPresentingPlayerType;
            delete moviePlayer.getPresentingPlayerType;
            \(PlaybackAdDetectionScript.detection)
            \(PlaybackAdDetectionScript.observation)
            var adChanges = 0;
            var refresh = observeAdStateChanges(function() { adChanges += 1; });
            refresh();
            var retryTurns = 0;
            while (timers.length && retryTurns < 100) {
                if (\(apiBecomesReady)) moviePlayer.getPresentingPlayerType = presentingPlayerType;
                timers.splice(0).forEach(function(callback) { callback(); });
                retryTurns += 1;
            }
            moviePlayer.presentingType = 2;
            moviePlayer.fire('onAdStart');
            """,
            in: context
        )

        #expect(context.evaluateScript("retryTurns").toInt32() > 0)
        #expect(context.evaluateScript("timers.length").toInt32() == 0)
        #expect(context.evaluateScript("adChanges").toInt32() == (apiBecomesReady ? 1 : 0))
    }

    @Test("Ad-end events clear ads first observed through media updates", arguments: [false, true])
    func adEndAfterMediaSample(isMusic: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var activeApi = \(isMusic ? "musicApi" : "moviePlayer");
            activeApi.presentingType = 2;
            fireVideoEvent('waiting');
            """,
            in: context
        )
        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(
            """
            postedMessages = [];
            activeApi.presentingType = 1;
            activeApi.fire('onAdEnd');
            """,
            in: context
        )
        #expect(context.evaluateScript("stateCount()").toInt32() == 1)
        #expect(!context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Ad endings are never reported as content endings", arguments: [false, true], [false, true])
    func adEndsAreNotContentEnds(isMusic: Bool, signalClearsFirst: Bool) throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: isMusic)
        try PlaybackAdDetectionHarness.evaluate(
            "currentData = { video_id: 'creative', title: 'Advertisement' }; moviePlayer.presentingType = 2; musicApi.presentingType = 2;",
            in: context
        )
        try PlaybackAdDetectionHarness.installObserver(isMusic: isMusic, in: context)
        if signalClearsFirst {
            try PlaybackAdDetectionHarness.evaluate("moviePlayer.presentingType = 1; musicApi.presentingType = 1;", in: context)
        }
        try PlaybackAdDetectionHarness.evaluate("postedMessages = []; video.ended = true; fireVideoEvent('ended');", in: context)

        let ended = "postedMessages.filter(function(message) { return message.type === '\(isMusic ? "TRACK_ENDED" : "VIDEO_ENDED")'; })"
        if isMusic {
            #expect(context.evaluateScript("\(ended).length").toInt32() == 0)
        } else {
            #expect(context.evaluateScript("\(ended)[0].isAd").toBool())
        }
    }

    @Test("Music ad state clears once the ad class is removed")
    func musicMetadataWaitsForContent() throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: true)
        try PlaybackAdDetectionHarness.evaluate("moviePlayer.classes['ad-showing'] = true;", in: context)
        try PlaybackAdDetectionHarness.installObserver(isMusic: true, in: context)

        try PlaybackAdDetectionHarness.evaluate(
            """
            delete moviePlayer.classes['ad-showing'];
            fireVideoEvent('waiting');
            """,
            in: context
        )
        #expect(!context.evaluateScript("lastState().isAd").toBool())
    }

    @Test("Music ad creatives report ad state until content returns")
    func musicAdCreativeMetadata() throws {
        let context = try PlaybackAdDetectionHarness.makeContext(isMusic: true)
        try PlaybackAdDetectionHarness.installObserver(isMusic: true, in: context)
        try PlaybackAdDetectionHarness.evaluate(
            """
            var contentData = currentData;
            currentData = { video_id: 'creative', title: 'Advertisement', author: 'Advertiser' };
            moviePlayer.classes['ad-showing'] = true;
            fireVideoEvent('waiting');
            """,
            in: context
        )
        #expect(context.evaluateScript("lastState().isAd").toBool())

        try PlaybackAdDetectionHarness.evaluate(
            """
            currentData = contentData;
            delete moviePlayer.classes['ad-showing'];
            fireVideoEvent('waiting');
            """,
            in: context
        )
        #expect(!context.evaluateScript("lastState().isAd").toBool())
    }
}
