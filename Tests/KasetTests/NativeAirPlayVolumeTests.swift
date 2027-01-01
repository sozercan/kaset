import AVFoundation
import Testing
@testable import Kaset

@Suite("Native AirPlay volume", .serialized, .tags(.service))
@MainActor
struct NativeAirPlayVolumeTests {
    enum StartupRequest: CaseIterable {
        case mute
        case slider
        case repeatedZero
        case repeatedZeroAfterInsertion
        case pauseAfterInsertion
        case muteWhileResolving
        case skipWhileResolving
        case changeQualityWhileResolving
        case queueFromRestoredTrack
        case queueAfterStop
    }

    enum StartupBoundary: CaseIterable {
        case playback
        case activationExpired
        case resetAlreadyCorrected
        case otherExternalLevel
        case receiverReplaced
        case anotherCommand
        case initiallySilent
    }

    @Test("Selecting a native receiver before Play immediately enables receiver volume")
    func preselectedReceiver() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        player.transport.nativeQuality = { .high }
        let song = TestFixtures.makeSong(id: "a")
        player.transport.present(.init(song: song, entryID: nil, episode: nil), progress: 0, duration: 10, ended: false)
        try self.selectReceiver(receiver, for: player)

        #expect(player.nativeAudio == nil)
        #expect(player.volumeReceiverName == "Test Speaker")
        #expect(player.volumeLabel.contains("Test Speaker"))
        #expect(receiver.writes.isEmpty)
        #expect(player.volume == 0.25)
        player.setVolumeImmediately(0.5)
        #expect(receiver.writes == [0.5])
        await player.toggleMute()
        #expect(player.isMuted)
        await player.toggleMute()
        #expect(player.volume == 0.5)
        #expect(receiver.writes == [0.5, 0, 0.5])
        #expect(player.localVolume == 0.75)
        #expect(player.nativeAudio == nil)

        player.webAirPlayChanged(isConnected: true)
        #expect(player.volume == 0.75)
        #expect(player.volumeReceiverName == nil)
    }

    @Test("An explicit mute before the first item survives one initial receiver reset", arguments: StartupRequest.allCases)
    func startupMute(request: StartupRequest) async throws {
        let harness = PlayerHarness()
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { harness.tearDown(removing: url) }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepareDeferred(player, receiver: receiver, url: url)
        switch request {
        case .mute, .queueFromRestoredTrack, .skipWhileResolving, .pauseAfterInsertion, .changeQualityWhileResolving:
            await player.toggleMute()
        case .slider, .repeatedZeroAfterInsertion:
            player.setVolumeImmediately(0)
        case .repeatedZero:
            player.setVolumeImmediately(0)
            player.setVolumeImmediately(0)
        case .muteWhileResolving:
            break
        case .queueAfterStop:
            player.playbackQueue = PlaybackQueue(songs: PlayerHarness.songs("a"), currentIndex: 0)
            await player.stopAndClearQueue(intent: player.beginMusicPlaybackIntent())
            try #require(player.binding == .idle)
            try #require(player.nativeAirPlay.isConnected)
            await player.toggleMute()
        }
        switch request {
        case .queueFromRestoredTrack, .queueAfterStop, .muteWhileResolving, .skipWhileResolving, .changeQualityWhileResolving:
            try await self.loadNewQueue(player, url: url, request: request)
        default:
            try await self.insertInitialItem(player)
        }
        if request == .repeatedZeroAfterInsertion {
            player.setVolumeImmediately(0)
        } else if request == .pauseAfterInsertion {
            player.transport.pause()
        }
        #expect(receiver.writes == [0])
        receiver.setVolumeExternally(0.1)
        #expect(await eventually { receiver.writes == [0, 0] })
        #expect(player.volume == 0)
        await player.toggleMute()
        #expect(receiver.writes == [0, 0, 0.25])
    }

    @Test("Stepping down from ten percent mutes and preserves the last audible level")
    func stepToZero() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)
        player.volumeBeforeMute = 0.63
        player.beginVolumeAdjustment()
        #expect(player.volumeBeforeMute == 0.63)
        player.setVolumeImmediately(0.1)
        await player.setVolume(player.volume - 0.1)
        #expect(player.isMuted)
        await player.toggleMute()
        #expect(player.volume == Double(Float(0.1)))
    }

    @Test("The receiver keeps an external 10% level after the startup mute window", arguments: StartupBoundary.allCases)
    func externalVolumeWins(boundary: StartupBoundary) async throws {
        let harness = PlayerHarness()
        let url = try TestFixtures.makeSilentAudio(seconds: 10)
        defer { harness.tearDown(removing: url) }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepareDeferred(player, receiver: receiver, url: url)
        var expectedWrites: [Float] = boundary == .initiallySilent ? [] : [0]
        if boundary == .initiallySilent {
            receiver.setVolumeExternally(0)
            try #require(await eventually { player.volume == 0 })
            player.setVolumeImmediately(0)
        } else {
            await player.toggleMute()
        }
        try await self.insertInitialItem(player)
        switch boundary {
        case .playback:
            await player.resume()
            try #require(await eventually { player.isPlaying })
        case .activationExpired:
            try await Task.sleep(for: .seconds(2.1))
            try #require(!player.binding.wantsPlayback)
        case .resetAlreadyCorrected:
            receiver.setVolumeExternally(0.1)
            expectedWrites.append(0)
            try #require(await eventually { receiver.writes == expectedWrites })
        case .otherExternalLevel:
            receiver.setVolumeExternally(0.125)
            try #require(await eventually { player.volume == 0.125 })
        case .receiverReplaced:
            receiver.outputDevices = [.init()]
        case .anotherCommand:
            player.setVolumeImmediately(0.5)
            expectedWrites.append(0.5)
        case .initiallySilent:
            break
        }
        receiver.setVolumeExternally(0.1)
        #expect(await eventually { player.volume == Double(Float(0.1)) })
        #expect(receiver.writes == expectedWrites)
    }
}

extension NativeAirPlayVolumeTests {
    @Test("The slider and mute control the selected receiver without changing local volume")
    func receiverVolume() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)

        #expect(receiver.writes.isEmpty)
        #expect(player.volume == 0.25)
        await player.setVolume(0.5)
        #expect(receiver.writes == [0.5])
        #expect(player.volume == 0.5)
        #expect(player.nativeAudio?.engine.volume == 0.75)

        await player.toggleMute()
        #expect(player.isMuted)
        #expect(receiver.writes == [0.5, 0])
        await player.toggleMute()
        #expect(!player.isMuted)
        #expect(receiver.writes == [0.5, 0, 0.5])

        player.transport.stopNativeAudio()
        #expect(player.volume == 0.75)
    }

    @Test("Receiver volume changes made outside Kaset are reflected in the controls")
    func volumeReadback() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)

        receiver.setVolumeExternally(0.375)
        try #require(await eventually { player.volume == 0.375 })
        #expect(receiver.writes.isEmpty)
        await player.toggleMute()
        await player.toggleMute()
        #expect(receiver.writes == [0, 0.375])
    }

    @Test("A replacement or reconnected receiver has no restore level at zero", arguments: [true, false])
    func routeChange(replaced: Bool) async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)
        await player.toggleMute()

        if replaced {
            receiver.outputDevices = [.init()]
            receiver.outputDevices.first?.name = "Replacement Speaker"
        } else {
            let devices = receiver.outputDevices
            receiver.outputDevices = []
            player.nativeAirPlay.refresh()
            #expect(player.volume == 0.75)
            receiver.outputDevices = devices
            player.nativeAirPlay.refresh()
        }

        await player.toggleMute()
        #expect(receiver.writes == [0])
        #expect(player.isMuted)
        #expect(player.volumeReceiverName == (replaced ? "Replacement Speaker" : "Test Speaker"))
    }

    @Test("A retained speaker does not supply volume when WebKit loads or plays a track", arguments: [false, true])
    func webFallback(loaded: Bool) async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)
        let defaults = UserDefaults.standard
        let savedVolume = defaults.object(forKey: "playerVolume") as? Double
        let savedMuteLevel = defaults.object(forKey: "playerVolumeBeforeMute") as? Double
        await player.toggleMute()
        #expect(defaults.object(forKey: "playerVolume") as? Double == savedVolume)
        #expect(defaults.object(forKey: "playerVolumeBeforeMute") as? Double == savedMuteLevel)

        player.transport.nativeQuality = { .high }
        player.currentTrack = TestFixtures.makeSong(id: "a")
        player.binding = .loaded(MusicWebLoad(videoId: "a", startAt: 0, wantsPlayback: true))
        player.transport.fallbackToWeb(.stalled)
        if loaded {
            harness.confirm(playing: false)
        }
        try #require(player.binding.load?.webReason == .stalled)
        #expect(player.nativeAudio == nil)
        #expect(player.nativeAirPlay.isConnected)
        #expect(player.volume == 0.75)
        #expect(!player.isMuted)

        player.setVolumeImmediately(0.375)
        #expect(harness.web.calls.last == .volume(0.375))
        #expect(receiver.writes == [0])
    }

    @Test("A stale native engine on another context does not control the selected receiver")
    func mismatchedEngine() throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let player = harness.player
        let receiver = VolumeReceiver()
        try self.prepare(player, receiver: receiver)
        player.transport.nativeQuality = { .high }
        let engine = try #require(player.nativeAudio?.engine)
        let otherContext = VolumeReceiver()
        player.nativeAirPlay.contextForPlayer = { $0 === engine ? otherContext : receiver }

        #expect(player.volume == 0.75)
        player.setVolumeImmediately(0.375)
        #expect(engine.volume == 0.375)
        #expect(receiver.writes.isEmpty)
        #expect(otherContext.writes.isEmpty)
    }

    @Test("A receiver without volume control uses the local level")
    func unsupportedReceiver() async throws {
        let harness = PlayerHarness()
        defer { harness.tearDown() }
        let receiver = VolumeReceiver()
        receiver.canSetVolume = false
        let player = harness.player
        try self.prepare(player, receiver: receiver)
        #expect(player.volume == 0.75)
        player.localVolume = 0
        player.volumeBeforeMute = 2
        await player.toggleMute()
        #expect(player.volume == 1)
        #expect(receiver.writes.isEmpty)
    }
}

extension NativeAirPlayVolumeTests {
    private func loadNewQueue(_ player: PlayerService, url: URL, request: StartupRequest) async throws {
        let gate = AsyncGate()
        player.transport.resolveAudio = { _, _ in
            await gate.wait()
            return TestFixtures.audioStream(url)
        }
        let songs = request == .skipWhileResolving ? PlayerHarness.songs("b", "c") : PlayerHarness.songs("b")
        await player.playQueue(songs, startingAt: 0)
        if request == .muteWhileResolving {
            #expect(player.binding.wantsPlayback)
            #expect(player.nativeAudio != nil)
            #expect(player.nativeAudio?.engine.currentItem == nil)
            await player.toggleMute()
        }
        if request == .changeQualityWhileResolving {
            try #require(player.nativeAudio?.low == false)
            player.transport.nativeQuality = { .low }
            player.audioPreferenceChanged()
            try #require(player.nativeAudio?.low == true)
        }
        if request == .skipWhileResolving {
            let engine = player.nativeAudio?.engine
            #expect(engine != nil)
            #expect(engine?.currentItem == nil)
            #expect(player.binding.load?.videoId == "b")
            await player.next()
            #expect(player.binding.load?.videoId == "c")
            #expect(player.nativeAudio?.engine === engine)
            #expect(engine?.currentItem == nil)
        }
        player.transport.pause()
        #expect(!player.binding.wantsPlayback)
        await gate.open()
        try #require(await eventually { player.nativeAudio?.engine.currentItem != nil })
    }

    private func prepare(_ player: PlayerService, receiver: VolumeReceiver) throws {
        try self.selectReceiver(receiver, for: player)
        let audio = NativeMusicPlayback(player: player, low: false) { _, _ in throw URLError(.cancelled) }
        audio.engine.volume = 0.75
        player.nativeAudio = audio
    }

    private func prepareDeferred(_ player: PlayerService, receiver: VolumeReceiver, url: URL) throws {
        let song = TestFixtures.makeSong(id: "a")
        player.transport.nativeQuality = { .high }
        player.transport.resolveAudio = { _, _ in TestFixtures.audioStream(url) }
        player.transport.present(.init(song: song, entryID: nil, episode: nil), progress: 0, duration: 10, ended: false)
        try self.selectReceiver(receiver, for: player)
    }

    private func insertInitialItem(_ player: PlayerService) async throws {
        player.transport.reload(at: 0, playing: false)
        try #require(await eventually { player.nativeAudio?.engine.currentItem != nil })
    }

    private func selectReceiver(_ receiver: VolumeReceiver, for player: PlayerService) throws {
        player.localVolume = 0.75
        let airPlay = player.nativeAirPlay
        airPlay.contextForPlayer = { _ in receiver }
        try #require(airPlay.prepareContext())
        try #require(airPlay.isConnected)
    }
}

private final class VolumeReceiver: NSObject {
    @objc var canSetVolume = true
    @objc let canMute = false
    @objc var outputDevices: [VolumeReceiverDevice] = [.init()]
    @objc dynamic var volume: Float {
        get { self.level }
        set {
            self.level = newValue
            self.writes.append(newValue)
        }
    }

    private var level: Float = 0.25
    private(set) var writes: [Float] = []

    func setVolumeExternally(_ level: Float) {
        self.level = level
        NotificationCenter.default.post(name: OutputContext.volumeChange, object: self)
    }
}

private final class VolumeReceiverDevice: NSObject {
    @objc let deviceFeatures = 1
    @objc var name = "Test Speaker"
}
