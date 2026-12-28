import AVFoundation
import Testing
@testable import Kaset

@Suite("Native AirPlay volume", .serialized, .tags(.service))
@MainActor
struct NativeAirPlayVolumeTests {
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

    private func prepare(_ player: PlayerService, receiver: VolumeReceiver) throws {
        try self.selectReceiver(receiver, for: player)
        let audio = NativeMusicPlayback(player: player, low: false) { _, _ in throw URLError(.cancelled) }
        audio.engine.volume = 0.75
        player.nativeAudio = audio
    }

    private func selectReceiver(_ receiver: VolumeReceiver, for player: PlayerService) throws {
        player.volume = 0.75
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
}

private final class VolumeReceiverDevice: NSObject {
    @objc let deviceFeatures = 1
}
