import AVFoundation
import MusicStream

@MainActor
enum AudioProbe {
    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    static func run(_ videoID: String) async -> Bool {
        let failure: String
        do {
            let stream = try await MusicStream.resolve(videoID: videoID, low: false)
            Self.write("Guest AAC audio, \(stream.bitrate) bits/s")
            let item = AVPlayerItem(url: stream.url)
            let player = AVQueuePlayer(items: [item])
            player.isMuted = true
            player.volume = 0
            defer { player.pause() }
            player.play()
            let deadline = ContinuousClock.now + .seconds(15)
            var positionAfterSeek: Double?
            while ContinuousClock.now < deadline {
                if item.status == .failed || player.status == .failed {
                    break
                }
                let position = player.currentTime().seconds
                if let positionAfterSeek, position > positionAfterSeek + 1 {
                    Self.write("Muted playback advanced before and after seeking")
                    return true
                }
                if positionAfterSeek == nil, position > 1, item.duration.seconds.isFinite {
                    let target = max(0, item.duration.seconds * 0.75 - 1)
                    let time = CMTime(seconds: target, preferredTimescale: 600)
                    player.pause()
                    guard await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) else { break }
                    let landed = player.currentTime().seconds
                    guard abs(landed - target) < 0.5 else { break }
                    positionAfterSeek = landed
                    player.play()
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            failure = "AVFoundation could not advance the stream"
        } catch MusicStream.Failure.signInRequired {
            failure = "YouTube requires sign-in. Kaset uses WebKit for this track."
        } catch {
            failure = "No compatible guest stream (\(type(of: error)))"
        }
        Self.write(failure)
        return false
    }
}
