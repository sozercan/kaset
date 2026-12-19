import AVFoundation
import Foundation

@MainActor
protocol LocalAudioPlaying: AnyObject {
    var isActive: Bool { get }
    func load(url: URL, videoId: String, startAt: TimeInterval, playing: Bool, volume: Double) -> Bool
    func crossfadeTo(url: URL, videoId: String, duration: TimeInterval, volume: Double) -> Bool
    func play()
    func pause()
    func seek(to time: TimeInterval)
    func setVolume(_ volume: Double)
    func stop()
}

@MainActor
final class LocalAudioPlayer: NSObject, LocalAudioPlaying, AVAudioPlayerDelegate {
    private unowned let player: PlayerService
    private var audioPlayer: AVAudioPlayer?
    private var outgoingPlayer: AVAudioPlayer?
    private var activeVideoId: String?
    private var progressTask: Task<Void, Never>?
    private var crossfadeTask: Task<Void, Never>?

    init(player: PlayerService) {
        self.player = player
        super.init()
    }

    var isActive: Bool {
        self.audioPlayer != nil
    }

    func load(url: URL, videoId: String, startAt: TimeInterval, playing: Bool, volume: Double) -> Bool {
        self.stop()
        do {
            let avPlayer = try AVAudioPlayer(contentsOf: url)
            avPlayer.delegate = self
            avPlayer.volume = Float(min(1, max(0, volume)))
            avPlayer.prepareToPlay()
            if startAt > 0, startAt < avPlayer.duration {
                avPlayer.currentTime = startAt
            }
            self.audioPlayer = avPlayer
            self.activeVideoId = videoId
            self.player.updatePlaybackState(
                isPlaying: playing,
                progress: avPlayer.currentTime,
                duration: avPlayer.duration,
                observedVideoId: videoId
            )
            if playing {
                self.play()
            }
            return true
        } catch {
            DiagnosticsLogger.player.error("Failed to open local audio for \(videoId): \(error.localizedDescription)")
            self.stop()
            return false
        }
    }

    func crossfadeTo(url: URL, videoId: String, duration: TimeInterval, volume: Double) -> Bool {
        self.crossfadeTask?.cancel()
        self.crossfadeTask = nil
        self.outgoingPlayer?.stop()
        self.outgoingPlayer = nil

        let previous = self.audioPlayer
        previous?.delegate = nil
        self.outgoingPlayer = previous

        do {
            let incoming = try AVAudioPlayer(contentsOf: url)
            incoming.delegate = self
            incoming.volume = 0
            incoming.prepareToPlay()
            incoming.play()

            self.audioPlayer = incoming
            self.activeVideoId = videoId
            self.player.updatePlaybackState(
                isPlaying: true,
                progress: 0,
                duration: incoming.duration,
                observedVideoId: videoId
            )
            self.startProgressLoop()

            let targetVolume = min(1, max(0, volume))
            let fadeDuration = max(0.5, duration)
            let startedAt = ContinuousClock.now
            self.crossfadeTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(33))
                    guard !Task.isCancelled, let self else { return }
                    let elapsed = Double((ContinuousClock.now - startedAt).components.seconds)
                        + Double((ContinuousClock.now - startedAt).components.attoseconds) / 1e18
                    let progress = min(1.0, max(0.0, elapsed / fadeDuration))
                    let angle = progress * (.pi / 2)
                    self.outgoingPlayer?.volume = Float(targetVolume * cos(angle))
                    self.audioPlayer?.volume = Float(targetVolume * sin(angle))
                    if progress >= 1.0 {
                        self.outgoingPlayer?.stop()
                        self.outgoingPlayer = nil
                        self.crossfadeTask = nil
                        return
                    }
                }
            }
            return true
        } catch {
            self.outgoingPlayer = nil
            self.audioPlayer = previous
            self.audioPlayer?.delegate = self
            DiagnosticsLogger.player.error("AutoMix crossfade failed for \(videoId): \(error.localizedDescription)")
            return false
        }
    }

    func play() {
        guard let audioPlayer = self.audioPlayer, let videoId = self.activeVideoId else { return }
        audioPlayer.play()
        self.player.updatePlaybackState(
            isPlaying: true,
            progress: audioPlayer.currentTime,
            duration: audioPlayer.duration,
            observedVideoId: videoId
        )
        self.startProgressLoop()
    }

    func pause() {
        guard let audioPlayer = self.audioPlayer, let videoId = self.activeVideoId else { return }
        audioPlayer.pause()
        self.progressTask?.cancel()
        self.progressTask = nil
        self.player.updatePlaybackState(
            isPlaying: false,
            progress: audioPlayer.currentTime,
            duration: audioPlayer.duration,
            observedVideoId: videoId
        )
        self.player.lyricsTimeline.observePlayback(
            progress: audioPlayer.currentTime,
            isPlaying: false,
            rate: 1,
            videoId: videoId,
            at: .now
        )
    }

    func seek(to time: TimeInterval) {
        guard let audioPlayer = self.audioPlayer, let videoId = self.activeVideoId else { return }
        let clamped = min(max(0, time), audioPlayer.duration)
        audioPlayer.currentTime = clamped
        self.player.updatePlaybackState(
            isPlaying: audioPlayer.isPlaying,
            progress: clamped,
            duration: audioPlayer.duration,
            observedVideoId: videoId
        )
        self.player.lyricsTimeline.seek(to: clamped)
    }

    func setVolume(_ volume: Double) {
        self.audioPlayer?.volume = Float(min(1, max(0, volume)))
    }

    func stop() {
        self.progressTask?.cancel()
        self.progressTask = nil
        self.crossfadeTask?.cancel()
        self.crossfadeTask = nil
        self.outgoingPlayer?.stop()
        self.outgoingPlayer?.delegate = nil
        self.outgoingPlayer = nil
        self.audioPlayer?.stop()
        self.audioPlayer?.delegate = nil
        self.audioPlayer = nil
        self.activeVideoId = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, self.audioPlayer != nil else { return }
            self.progressTask?.cancel()
            self.progressTask = nil
            await self.player.transport.trackEnded()
        }
    }

    private func startProgressLoop() {
        self.progressTask?.cancel()
        self.progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self,
                      let audioPlayer = self.audioPlayer,
                      let videoId = self.activeVideoId
                else { return }
                self.player.updatePlaybackState(
                    isPlaying: audioPlayer.isPlaying,
                    progress: audioPlayer.currentTime,
                    duration: audioPlayer.duration,
                    observedVideoId: videoId
                )
                self.player.lyricsTimeline.observePlayback(
                    progress: audioPlayer.currentTime,
                    isPlaying: audioPlayer.isPlaying,
                    rate: 1,
                    videoId: videoId,
                    at: .now
                )
            }
        }
    }
}
