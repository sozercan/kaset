import AVFoundation
import MusicStream

@MainActor
enum AudioProbe {
    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    private static func signedInStream(_ videoID: String, settings: Settings) async throws -> MusicStream.Audio? {
        var settings = settings
        settings.clientVersion = settings.clientVersion ?? Target.music.fallbackClientVersion
        let request = try DiscoveryRequest(endpoint: "player", body: ["videoId": .string(videoID)])
        guard let credentials = settings.usableCredentials else {
            Self.write("No signed-in Music session available to the explorer")
            return nil
        }
        let api = try await InnerTube.connect(settings)
        let response = try await api.send(request.endpoint, request.body, auth: credentials)
        guard response.status == 200 else {
            Self.write("Music player returned HTTP \(response.status)")
            return nil
        }
        let audit = try DiscoveryAudit(response: JSON(data: response.data), request: request)
        Self.write("Server session: \(audit.session)")
        guard audit.session == .signedIn else { return nil }
        return try await MusicStream.resolveAccount(response.data, videoID: videoID, low: false)
    }

    static func run(_ videoID: String, account: Settings? = nil) async -> Bool {
        let failure: String
        do {
            let stream: MusicStream.Audio
            if let account {
                guard let result = try await Self.signedInStream(videoID, settings: account) else { return false }
                stream = result
            } else {
                stream = try await MusicStream.resolve(videoID: videoID, low: false)
            }
            Self.write("\(account == nil ? "Guest" : "Signed-in") AAC audio, \(stream.bitrate) bits/s")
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
            failure = "YouTube requires sign-in for this request."
        } catch MusicStream.Failure.playerScript {
            failure = "Resolution failed in the Music web player script"
        } catch {
            failure = "No compatible audio stream (\(type(of: error)))"
        }
        Self.write(failure)
        return false
    }
}
