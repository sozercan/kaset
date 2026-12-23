import AVFoundation
import Testing
import WebKit
@testable import Kaset

@Suite("Native AirPlay", .serialized, .tags(.service))
@MainActor
struct NativeAirPlayTests {
    private let harness = PlayerHarness()
    private let url: URL
    private var player: PlayerService {
        self.harness.player
    }

    init() throws {
        self.url = try TestFixtures.makeSilentAudio(seconds: 10)
        let url = self.url
        self.player.transport.nativeQuality = { .high }
        self.player.transport.nativeTransition = { NativeTrackTransition(style: .linear, seconds: 2) }
        self.player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        self.player.volume = 0
    }

    private func setConnected(_ connected: Bool) {
        self.player.nativeAirPlay.hasRoute = { _ in connected }
        self.player.nativeAirPlay.refresh()
    }

    private func context(of player: AVPlayer?) -> NSObject? {
        player?.value(forKey: "outputContext") as? NSObject
    }

    @discardableResult
    private func fallBackFromSpeaker() async throws -> NSObject {
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try self.connect()
        let route = try #require(self.context(of: self.player.nativeAudio?.engine))
        self.player.transport.fallbackToWeb(.stalled)
        self.harness.confirm(playing: false)
        return route
    }

    private func connect() throws {
        try #require(self.player.nativeAirPlay.prepareContext())
        self.setConnected(true)
    }

    @Test("The speaker stays selected across tracks and new native players")
    func keepsRoute() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        await self.player.playQueue(PlayerHarness.songs("a", "b", "c"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        let local = self.context(of: self.player.nativeAudio?.engine)
        try self.connect()
        let route = try #require(self.context(of: self.player.nativeAudio?.engine))
        #expect(route != local)
        #expect(self.player.isPlaying)
        await self.player.next()
        #expect(self.player.currentTrack?.videoId == "b")
        #expect(self.context(of: self.player.nativeAudio?.engine) == route)
        self.player.transport.stopNativeAudio()
        self.player.transport.reload(at: 0, playing: true)
        #expect(self.context(of: self.player.nativeAudio?.engine) == route)
        #expect(self.player.isAirPlaying)
        #expect(self.harness.web.loads.isEmpty)
    }

    @Test("A speaker chosen before playback shows as connected and is not bypassed by a podcast")
    func connectBeforePlayback() throws {
        defer { self.harness.tearDown(removing: self.url) }
        let song = try #require(PlayerHarness.songs("a").first)
        self.player.transport.present(.init(song: song, entryID: nil, episode: nil), progress: 0, duration: 10, ended: false)
        try self.connect()
        #expect(self.player.nativeAudio == nil)
        #expect(self.player.isAirPlaying)
        self.player.transport.reload(at: 0, playing: true, webReason: .podcast)
        #expect(!self.player.isAirPlaying)
        #expect(self.harness.web.loads.last?.wantsPlayback == false)
        #expect(self.player.webSync.pendingAirPlayPicker != nil)
    }

    @Test("Crossfade pauses while a speaker is connected and returns afterwards")
    func crossfade() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.prepared?.incoming != nil })
        try self.connect()
        #expect(self.player.nativeAudio?.next?.transition == .gapless)
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.prepared != nil })
        #expect(self.player.nativeAudio?.prepared?.incoming == nil)
        self.setConnected(false)
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.prepared?.incoming != nil })
        #expect(self.context(of: self.player.nativeAudio?.prepared?.incoming) == self.context(of: self.player.nativeAudio?.engine))
        #expect(!self.player.isAirPlaying)
    }

    @Test("A song that needs the web player pauses and offers its picker once", arguments: [true, false])
    func fallback(playing: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try self.connect()
        if !playing {
            self.player.transport.pause()
        }
        self.player.transport.fallbackToWeb(.stalled)
        let load = try #require(self.harness.web.loads.first)
        #expect(load.webReason == .stalled)
        #expect(!load.wantsPlayback)
        #expect(!self.player.binding.wantsPlayback)
        #expect(self.player.state == .paused)
        #expect(!self.player.isAirPlaying)
        #expect(!self.harness.web.calls.contains(.airPlayPicker))
        self.harness.confirm(playing: false)
        self.harness.confirm(playing: false)
        #expect(self.harness.web.calls.filter { $0 == .airPlayPicker }.count == 1)
        self.player.webSync.contentProcessTerminated()
        #expect(self.harness.web.loads.last?.wantsPlayback == false)
        self.harness.confirm(playing: false)
        #expect(!self.harness.web.calls.contains(.play))
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.binding.wantsPlayback == playing)
        #expect(self.harness.web.calls.contains(.play) == playing)
        self.player.transport.pause()
        self.player.webSync.handle(.airPlay(isConnected: false))
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(!self.player.binding.wantsPlayback)
        self.player.webSync.handle(.airPlay(isConnected: false))
        await self.player.next()
        #expect(self.player.nativeAudio != nil)
        #expect(self.player.isAirPlaying)
    }

    @Test("Disconnecting in the web picker or by loading a new page also forgets the native speaker", arguments: [true, false])
    func disconnectInWeb(byNavigating: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        let route = try await self.fallBackFromSpeaker()
        self.player.webSync.handle(.airPlay(isConnected: false))
        #expect(self.player.nativeAirPlay.isConnected)
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.isAirPlaying)
        self.player.nativeAirPlay.disconnectGrace = .milliseconds(20)
        if byNavigating {
            let browser = SingletonPlayerWebView()
            browser.bind(player: self.player, webKitManager: .makeTestInstance())
            browser.webView(WKWebView(), didCommit: nil)
        } else {
            self.player.webSync.handle(.airPlay(isConnected: false))
        }
        #expect(self.player.nativeAirPlay.isConnected)
        try #require(await eventually { !self.player.nativeAirPlay.isConnected })
        await self.player.next()
        let audio = try #require(self.player.nativeAudio)
        #expect(self.context(of: audio.engine) != route)
        #expect(!self.player.isAirPlaying)
        #expect(self.player.nativeAirPlay.prepareContext())
        #expect(self.context(of: audio.engine) != route)
    }

    @Test("A brief web disconnection keeps the native speaker", arguments: [true, false])
    func transientWebDisconnect(skips: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        let route = try await self.fallBackFromSpeaker()
        self.player.nativeAirPlay.disconnectGrace = .milliseconds(100)
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.player.webSync.handle(.airPlay(isConnected: false))
        if skips {
            await self.player.next()
            #expect(self.context(of: self.player.nativeAudio?.engine) == route)
        } else {
            self.player.webSync.handle(.airPlay(isConnected: true))
        }
        try await Task.sleep(for: .milliseconds(250))
        #expect(self.player.nativeAirPlay.isConnected)
    }

    @Test("Later web playback asks for a speaker until the listener plays on the Mac", arguments: [true, false])
    func laterWebPlayback(playsLocally: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        if playsLocally {
            await self.player.resume()
            self.harness.confirm(playing: true)
        }
        self.player.transport.reload(at: 0, playing: true, webReason: .podcast)
        #expect(self.harness.web.loads.last?.wantsPlayback == playsLocally)
        #expect((self.player.webSync.pendingAirPlayPicker == nil) == playsLocally)
    }

    @Test("Pausing or reaching the end while the web picker is open does not resume", arguments: [true, false])
    func stopDuringPicker(ends: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        if ends {
            self.player.transport.markEnded()
        } else {
            await self.player.pause()
        }
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(!self.player.binding.wantsPlayback)
        #expect(!self.harness.web.calls.contains(.play))
    }

    @Test("A disconnection is still confirmed after moving to another web track")
    func disconnectAcrossWebTracks() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        self.player.nativeAirPlay.disconnectGrace = .milliseconds(50)
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.player.webSync.handle(.airPlay(isConnected: false))
        self.player.transport.reload(at: 0, playing: true, webReason: .podcast)
        try await Task.sleep(for: .milliseconds(200))
        #expect(self.player.nativeAirPlay.isConnected)
        self.harness.confirm(playing: false)
        #expect(await eventually { !self.player.nativeAirPlay.isConnected })
    }

    @Test("Losing a web speaker does not count as choosing the Mac", arguments: [true, false])
    func webSpeakerLost(playedLocallyFirst: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        try await self.fallBackFromSpeaker()
        if playedLocallyFirst {
            await self.player.resume()
            self.harness.confirm(playing: true)
        }
        self.player.webSync.handle(.airPlay(isConnected: true))
        self.harness.confirm(playing: true)
        self.player.webSync.handle(.airPlay(isConnected: false))
        self.harness.confirm(playing: true)
        self.player.transport.reload(at: 0, playing: true, webReason: .podcast)
        #expect(self.harness.web.loads.last?.wantsPlayback == false)
        #expect(self.player.webSync.pendingAirPlayPicker != nil)
    }

    @Test("Connecting during a crossfade ends it and restores the volume")
    func connectMidFade() async throws {
        defer { self.harness.tearDown(removing: self.url) }
        self.player.volume = 0.5
        await self.player.playQueue(PlayerHarness.songs("a", "b"), startingAt: 0)
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.prepared?.status == .readyToPlay })
        await self.player.seek(to: 7.5)
        try #require(await eventually(timeout: .seconds(5)) { self.player.nativeAudio?.prepared?.isFading == true })
        let incoming = try #require(self.player.nativeAudio?.prepared?.incoming)
        try #require(await eventually(timeout: .seconds(3)) { (self.player.nativeAudio?.engine.volume ?? 1) < 0.45 })
        try self.connect()
        #expect(incoming.items().isEmpty)
        #expect(self.player.currentTrack?.videoId == "a")
        #expect(self.player.nativeAudio?.next?.transition == .gapless)
        #expect(self.player.nativeAudio?.engine.volume == Float(self.player.volume))
        #expect(self.harness.web.loads.isEmpty)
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

    @Test("Route detection reads single and grouped receivers", arguments: [(1, true), (4, true), (5, true), (0, false), (2, false)])
    func detectsRoute(features: Int, connected: Bool) {
        defer { self.harness.tearDown(removing: self.url) }
        let device = StubOutputDevice(features: features)
        #expect(OutputContext.hasRoute(StubSingleContext(device: device)) == connected)
        #expect(OutputContext.hasRoute(StubGroupContext(devices: [device])) == connected)
        #expect(!OutputContext.hasRoute(StubSingleContext(device: nil)))
        #expect(!OutputContext.hasRoute(StubGroupContext(devices: [])))
        #expect(!OutputContext.hasRoute(NSObject()))
    }
}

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
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try self.connect()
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
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try self.connect()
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

    @Test("A speaker found before the page is ready must still be connected to start playback", arguments: [true, false])
    func speakerDuringLoad(staysConnected: Bool) async throws {
        defer { self.harness.tearDown(removing: self.url) }
        await self.player.play(videoId: "a")
        try #require(await eventually(timeout: .seconds(5)) { self.player.isPlaying })
        try self.connect()
        self.player.transport.fallbackToWeb(.stalled)
        self.player.webSync.handle(.airPlay(isConnected: true))
        if !staysConnected {
            self.player.webSync.handle(.airPlay(isConnected: false))
        }
        self.harness.confirm(playing: false)
        #expect(self.player.binding.wantsPlayback == staysConnected)
        #expect(self.harness.web.calls.contains(.play) == staysConnected)
        self.player.webSync.handle(.airPlay(isConnected: true))
        #expect(self.player.binding.wantsPlayback)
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
}

private final class StubOutputDevice: NSObject {
    @objc let deviceFeatures: Int

    init(features: Int) {
        self.deviceFeatures = features
    }
}

private final class StubSingleContext: NSObject {
    @objc let outputDevice: NSObject?

    init(device: NSObject?) {
        self.outputDevice = device
    }
}

private final class StubGroupContext: NSObject {
    @objc let outputDevices: [NSObject]

    init(devices: [NSObject]) {
        self.outputDevices = devices
    }
}
