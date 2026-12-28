import AppKit
import Testing
@testable import Kaset

extension NativeAirPlayTests {
    @Test("A web crash on a speaker waits for the picker before playing again")
    func webCrashOnSpeaker() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.harness.confirm(playing: true)
        #expect(self.player.binding.wantsPlayback)
        self.player.webSync.contentProcessTerminated()
        #expect(self.harness.web.loads.last?.wantsPlayback == false)
        #expect(self.player.webSync.pendingAirPlayPicker != nil)
        self.harness.confirm(playing: false)
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("Retrying the picker after a failed page load still resumes on the speaker", arguments: [true, false])
    func retryPickerAfterFailedLoad(pauses: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.playOnSpeaker()
        self.player.transport.fallbackToWeb(.stalled)
        self.player.webSync.navigationFailed()
        if pauses {
            self.player.transport.pause()
        }
        self.player.showAirPlayPicker(from: NSView())
        #expect(self.harness.web.loads.count == 2)
        #expect(self.harness.web.loads.last?.wantsPlayback == false)
        self.harness.confirm(playing: false)
        #expect(self.harness.web.calls.contains(.airPlayPicker))
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.binding.wantsPlayback != pauses)
    }

    @Test("Changing the recording while the handoff waits keeps the play request", arguments: [true, false])
    func recordingChangeDuringHandoff(pickerOpened: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.playOnSpeaker()
        self.player.currentTrack?.musicVideoType = .atv
        self.player.currentTrack?.videoCounterpartId = "a-video"
        self.player.showVideo = true
        self.player.transport.syncVideoRecording()
        #expect(self.harness.web.loads.last?.videoId == "a-video")
        if pickerOpened {
            self.harness.confirm(playing: false)
        }
        self.player.showVideo = false
        self.player.transport.syncVideoRecording()
        if pickerOpened {
            #expect(self.player.nativeAudio != nil)
        } else {
            #expect(self.harness.web.loads.last?.videoId == "a")
            self.harness.confirm(playing: false)
            self.player.webSync.handle(.airPlay(isConnected: true))
        }
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("A speaker found before the page is ready must still be connected to start playback", arguments: [true, false], [true, false])
    func speakerDuringLoad(staysConnected: Bool, reloads: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.playOnSpeaker()
        self.player.transport.fallbackToWeb(.stalled)
        self.player.webSync.handle(.airPlay(isConnected: true))
        if reloads {
            self.player.transport.reload(at: 0, playing: self.player.intendsPlayback)
        }
        if !staysConnected {
            self.player.webSync.handle(.airPlay(isConnected: false))
        }
        self.harness.confirm(playing: false)
        #expect(self.player.binding.wantsPlayback == staysConnected)
        #expect(self.harness.web.calls.contains(.play) == staysConnected)
        #expect(self.harness.web.calls.contains(.airPlayPicker) == !staysConnected)
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.binding.wantsPlayback)
    }

    @Test("Pressing Play before the page is ready still offers the picker first")
    func playDuringLoad() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.playOnSpeaker()
        self.player.transport.pause()
        self.player.transport.fallbackToWeb(.stalled)
        await self.player.resume()
        self.harness.confirm(playing: false)
        #expect(!self.harness.web.calls.contains(.play))
        #expect(self.harness.web.calls.contains(.airPlayPicker))
        await self.player.resume()
        #expect(self.harness.web.calls.contains(.play))
    }

    @Test("A web page that fails to load does not confirm a disconnection")
    func disconnectDuringFailedLoad() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        self.player.nativeAirPlay.disconnectGrace = .milliseconds(50)
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.player.webSync.handle(.airPlay(isConnected: false))
        self.player.webSync.navigationFailed()
        try await Task.sleep(for: .milliseconds(200))
        #expect(self.player.nativeAirPlay.isConnected)
        #expect(self.player.nativeAirPlay.isConfirmingDisconnect)
    }

    @Test("Native playback is available after an unfinished load on a disconnected web-only speaker", arguments: [true, false])
    func retriesAfterWebOnlyDisconnect(navigationFails: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        self.player.transport.nativeQuality = { nil }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        self.harness.confirm()
        self.player.transport.nativeQuality = { .high }
        self.player.nativeAirPlay.disconnectGrace = .milliseconds(50)
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.player.webSync.handle(.airPlay(isConnected: false))
        try #require(!self.player.nativeAirPlay.isConnected)

        await self.player.next()
        let load = try #require(self.harness.web.loads.last)
        try #require(load.videoId == "b")
        try #require(load.webReason == .airPlay)
        if navigationFails {
            self.player.webSync.navigationFailed()
            try #require(self.player.binding == .deferred(resumeAt: 0))
        } else {
            self.harness.send(["type": "STATE_UPDATE", "videoId": "b", "hasReadyMedia": .bool(false)])
            try #require(self.player.binding == .loading(load))
        }

        try await Task.sleep(for: .milliseconds(200))
        #expect(!self.player.nativeAirPlay.isConfirmingDisconnect)
        if navigationFails {
            await self.player.resume()
        } else {
            await self.player.next()
        }
        #expect(self.player.binding.load?.videoId == (navigationFails ? "b" : "c"))
        #expect(self.player.nativeAudio != nil)
        #expect(self.harness.web.loads.count == 2)
    }

    @Test("Without a speaker, a web fallback keeps playing")
    func fallbackWithoutSpeaker() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try #require(self.player.nativeAirPlay.prepareContext())
        #expect(!self.player.isAirPlaying)
        self.player.transport.fallbackToWeb(.stalled)
        #expect(self.harness.web.loads.first?.wantsPlayback == true)
        #expect(self.player.webSync.pendingAirPlayPicker == nil)
    }
}
