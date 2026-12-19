import AVFoundation
import MusicStream

@MainActor
enum AudioProbe {
    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    static func playReport(_ videoID: String, settings: Settings) async -> Bool {
        var settings = settings
        settings.clientVersion = settings.clientVersion ?? Target.music.fallbackClientVersion
        guard let credentials = settings.usableCredentials else {
            Self.write("No signed-in Music session available to the explorer")
            return false
        }
        do {
            let timestamp = try await MusicStream.PlayerScript.shared.signatureTimestamp()
            let context: JSON = ["contentPlaybackContext": ["signatureTimestamp": .number(Double(timestamp))]]
            let request = try DiscoveryRequest(endpoint: "player", body: ["videoId": .string(videoID)])
            let body = request.body.merging(["playbackContext": context]) { $1 }
            let response = try await InnerTube.connect(settings).send(request.endpoint, body, auth: credentials)
            guard response.status == 200 else {
                Self.write("Music player returned HTTP \(response.status)")
                return false
            }
            let json = try JSON(data: response.data)
            let tracking = json["playbackTracking"]
            let hosts = ["videostatsPlaybackUrl", "videostatsWatchtimeUrl"].map { URL(string: tracking[$0, "baseUrl"].string ?? "")?.host ?? "missing" }
            let schedule = tracking["videostatsScheduledFlushWalltimeSeconds"].array.compactMap(\.int)
            let session = try DiscoveryAudit(response: json, request: request).session
            Self.write("Server session: \(session)")
            Self.write("Signature timestamp \(timestamp); playback \(hosts[0]); watch time \(hosts[1])")
            Self.write("Reports at \(schedule) s, then every \(tracking["videostatsDefaultFlushIntervalSeconds"].int ?? 0) s. No play was reported.")
            return session == .signedIn && hosts.allSatisfy { $0 == "s.youtube.com" }
        } catch {
            Self.write("Play reporting is unavailable (\(type(of: error)))")
            return false
        }
    }

    static func run(_ videoID: String, segments: Bool = false) async -> Bool {
        let failure: String
        do {
            let stream = try await MusicStream.resolve(videoID: videoID, low: false, delivery: segments ? .segments : .untested)
            Self.write("Guest AAC audio, \(stream.bitrate) bits/s, \(stream.url.pathExtension == "m3u8" ? "HLS" : "file")")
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
            let error = (item.error ?? player.error).map { " (\(($0 as NSError).domain) \(($0 as NSError).code))" } ?? ""
            let position = player.currentTime().seconds
            failure = "AVFoundation could not advance the stream at \(position.isFinite ? Int(position) : 0) s\(error)"
        } catch MusicStream.Failure.signInRequired {
            failure = "YouTube requires sign-in for this request."
        } catch {
            failure = "No compatible audio stream (\(type(of: error)))"
        }
        Self.write(failure)
        return false
    }
}
