import Foundation
import JavaScriptCore
import Testing
@testable import Kaset

@Suite("YouTube caption tracks", .tags(.service))
@MainActor
struct YouTubeCaptionTrackTests {
    private static let player = """
    var window = globalThis, selected = null, loadedTracks = [], activeTrack = {};
    var response = { captions: { playerCaptionsTracklistRenderer: { captionTracks: [
        { vssId: '.en', languageCode: 'en', name: { simpleText: 'English' } },
        { vssId: 'a.en', languageCode: 'en', kind: 'asr', name: { runs: [{ text: 'English' }, { text: ' (auto-generated)' }] } },
    ] } } };
    var player = {
        loadModule() {}, getPlayerResponse: () => response, getAvailableQualityLevels: () => ['hd720'], getPlaybackQuality: () => 'hd720',
        getOption: (module, name, options) => name === 'track' ? activeTrack
            : loadedTracks.filter(track => track.kind !== 'asr' || (options && options.includeAsr)),
        setOption: (module, name, value) => { selected = value; }
    };
    var document = { getElementById: () => player };
    """

    private static let loaded = """
    loadedTracks = [
        { vss_id: '.en', languageCode: 'en', languageName: 'English', displayName: 'English', kind: '' },
        { vss_id: '.en.eEY6OEpapPo', languageCode: 'en', languageName: 'English', displayName: 'English - Commentary', kind: '' },
        { vss_id: 'a.en', languageCode: 'en', languageName: 'English', displayName: 'English (auto-generated)', kind: 'asr' },
    ];
    """

    private static func context(_ setup: String = "") throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(self.player + setup)
        try #require(context.exception == nil)
        return context
    }

    private static func options(_ context: JSContext) throws -> YouTubeMediaOptions {
        let text = try #require(context.evaluateScript(YouTubeWatchCommandScripts.mediaOptions).toString())
        try #require(context.exception == nil)
        return try YouTubeMediaOptions(json: JSON(data: Data(text.utf8)))
    }

    @Test("Tracks in the same language stay apart, before and after the player loads its own list")
    func sameLanguage() throws {
        let fromResponse = try Self.options(Self.context())
        #expect(fromResponse.captionTracks.map(\.id) == [".en", "a.en"])
        #expect(fromResponse.captionTracks.map(\.languageCode) == ["en", "en"])
        #expect(fromResponse.activeCaptionTrack == nil)

        let fromPlayer = try Self.options(Self.context(Self.loaded))
        #expect(fromPlayer.captionTracks.map(\.displayName) == ["English", "English - Commentary", "English (auto-generated)"])
        #expect(Set(fromResponse.captionTracks).isSubset(of: fromPlayer.captionTracks))
    }

    @Test("A video without captions is told apart from a player that has not answered yet")
    func noneOrNotKnown() throws {
        #expect(try Self.options(Self.context("response = {};")).captions == .tracks([]))
        #expect(try Self.options(Self.context("response = null;")).captions == .notKnown)
        let noPlayer = try Self.context("player = null;")
        #expect(try Self.options(noPlayer).captions == .notKnown)
    }

    @Test("Choosing a track gives the player its own entry for exactly that track", arguments: [".en.eEY6OEpapPo", "a.en", ".en"])
    func select(id: String) throws {
        let context = try Self.context(Self.loaded)
        let track = try #require(Self.options(context).captionTracks.first { $0.id == id })
        context.evaluateScript(YouTubeWatchCommandScripts.captionTrack(track))
        #expect(context.evaluateScript("selected.vss_id").toString() == id)
        #expect(context.evaluateScript("selected.displayName").toString() == track.displayName)
    }

    @Test("An automatic track chosen before the player loads its list is still marked automatic")
    func selectAutomaticBeforeLoading() throws {
        let context = try Self.context()
        let track = try #require(Self.options(context).captionTracks.first { $0.id == "a.en" })
        context.evaluateScript(YouTubeWatchCommandScripts.captionTrack(track))
        #expect(context.evaluateScript("selected.vss_id").toString() == "a.en")
        #expect(context.evaluateScript("selected.kind").toString() == "asr")
    }

    @Test("The playing track is the listed one, and turning captions off leaves none")
    func active() throws {
        let context = try Self.context(Self.loaded + "activeTrack = loadedTracks[2];")
        let options = try Self.options(context)
        #expect(options.activeCaptionTrack == options.captionTracks.last)

        let withoutVssId = try Self.context("activeTrack = { languageCode: 'en' };")
        #expect(try Self.options(withoutVssId).activeCaptionTrack?.id == ".en")

        context.evaluateScript(YouTubeWatchCommandScripts.captionTrack(nil))
        #expect(context.evaluateScript("Object.keys(selected).length").toInt32() == 0)
    }

    @Test("A track the player no longer lists falls back to its language")
    func missingTrack() throws {
        let context = try Self.context("response = {};")
        context.evaluateScript(YouTubeWatchCommandScripts.captionTrack(YouTubeCaptionTrack(vssId: ".fr", languageCode: "fr", displayName: "French")))
        #expect(context.evaluateScript("JSON.stringify(selected)").toString() == #"{"languageCode":"fr"}"#)
    }
}
