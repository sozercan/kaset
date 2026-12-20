import AVFoundation
import MusicStream

@MainActor
enum AudioProbe {
    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    static func playReport(_ videoID: String, settings: Settings, send: Bool = false) async -> Bool {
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
            let api = try await InnerTube.connect(settings)
            let response = try await api.send(request.endpoint, body, auth: credentials)
            guard response.status == 200 else {
                Self.write("Music player returned HTTP \(response.status)")
                return false
            }
            let json = try JSON(data: response.data)
            let tracking = json["playbackTracking"]
            let urls = ["videostatsPlaybackUrl", "videostatsWatchtimeUrl"].map { URL(string: tracking[$0, "baseUrl"].string ?? "") }
            let hosts = urls.map { $0?.host ?? "missing" }
            let schedule = tracking["videostatsScheduledFlushWalltimeSeconds"].array.compactMap(\.int)
            let session = try DiscoveryAudit(response: json, request: request).session
            Self.write("Server session: \(session)")
            Self.write("Signature timestamp \(timestamp); playback \(hosts[0]); watch time \(hosts[1])")
            Self.write("Reports at \(schedule) s, then every \(tracking["videostatsDefaultFlushIntervalSeconds"].int ?? 0) s.")
            guard session == .signedIn, urls.allSatisfy(Self.acceptsReportURL) else { return false }
            guard send else {
                Self.write("No play was reported.")
                return true
            }
            let headers = try api.prepare(request.endpoint, [:], auth: credentials).headers.filter { $0.key != "Content-Type" }
            return try await Self.send(tracking, headers: headers)
        } catch {
            Self.write("Play reporting is unavailable (\(type(of: error)))")
            return false
        }
    }

    nonisolated static func acceptsReportURL(_ url: URL?) -> Bool {
        url?.scheme == "https" && url?.host == "s.youtube.com"
    }

    private static func send(_ tracking: JSON, headers: [String: String]) async throws -> Bool {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let play = ["ver": "2", "c": "WEB_REMIX", "cpn": String((0 ..< 16).compactMap { _ in alphabet.randomElement() })]
        var from = 0
        for (to, final) in [(0, false), (10, false), (20, false), (22, true)] {
            try await Task.sleep(for: .seconds(to - from))
            let key = to == 0 ? "videostatsPlaybackUrl" : "videostatsWatchtimeUrl"
            var query = play
            if to > 0 {
                query.merge(["cmt": "\(to).000", "st": "\(from).000", "et": "\(to).000", "rt": "\(to)", "state": final ? "paused" : "playing"]) { $1 }
                query["final"] = final ? "1" : nil
            }
            guard let base = URL(string: tracking[key, "baseUrl"].string ?? "") else { return false }
            var request = URLRequest(url: base.appending(queryItems: query.map(URLQueryItem.init)))
            request.httpShouldHandleCookies = false
            headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
            let status = try await HTTP.fetch(request, limit: InnerTube.responseLimit).status
            Self.write("\(to == 0 ? "Playback" : "Watch time to \(to) s") answered HTTP \(status)")
            guard (200 ... 299).contains(status) else { return false }
            from = to
        }
        return true
    }

    static func run(_ videoID: String) async -> Bool {
        let failure: String
        do {
            let stream = try await MusicStream.resolve(videoID: videoID, low: false)
            Self.write("Guest AAC audio, \(stream.bitrate) bits/s, HLS segments")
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
                    Self.write("Muted playback advanced before and after seeking in \(Int(item.duration.seconds)) s of audio")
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
