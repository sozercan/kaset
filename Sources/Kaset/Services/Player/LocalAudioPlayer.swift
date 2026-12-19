import AVFoundation
import Foundation

@MainActor
protocol LocalAudioPlaying: AnyObject {
    var isActive: Bool { get }
    func load(url: URL, videoId: String, startAt: TimeInterval, playing: Bool, volume: Double) -> Bool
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
    private var activeVideoId: String?
    private var progressTask: Task<Void, Never>?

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
