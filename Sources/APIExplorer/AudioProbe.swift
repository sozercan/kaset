import AVFoundation
import MusicStream

@MainActor
enum AudioProbe {
    private static func write(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    enum Source {
        case guest, account, video

        var label: String {
            switch self {
            case .guest: "Guest AAC audio"
            case .account: "Account AAC audio"
            case .video: "Guest video with AAC audio"
            }
        }
    }

    private struct Unavailable: Error {
        let reason: String
    }

    private struct Session {
        let api: InnerTube
        let request: DiscoveryRequest
        let credentials: Credentials
        let script: MusicStream.PlayerScript.Player
        let data: Data
    }

    private static func player(_ videoID: String, settings: Settings) async throws -> Session {
        var settings = settings
        settings.clientVersion = settings.clientVersion ?? Target.music.fallbackClientVersion
        guard let credentials = settings.usableCredentials else {
            throw Unavailable(reason: "No signed-in Music session available to the explorer")
        }
        let script = try await MusicStream.PlayerScript.shared.player()
        let context: JSON = ["contentPlaybackContext": ["signatureTimestamp": .number(Double(script.timestamp))]]
        let request = try DiscoveryRequest(endpoint: "player", body: ["videoId": .string(videoID)])
        let api = try await InnerTube.connect(settings)
        let response = try await api.send(request.endpoint, request.body.merging(["playbackContext": context]) { $1 }, auth: credentials)
        guard response.status == 200 else { throw Unavailable(reason: "Music player returned HTTP \(response.status)") }
        return Session(api: api, request: request, credentials: credentials, script: script, data: response.data)
    }

    static func playReport(_ videoID: String, settings: Settings, send: Bool = false) async -> Bool {
        do {
            let player = try await Self.player(videoID, settings: settings)
            let json = try JSON(data: player.data)
            let tracking = json["playbackTracking"]
            let urls = ["videostatsPlaybackUrl", "videostatsWatchtimeUrl"].map { URL(string: tracking[$0, "baseUrl"].string ?? "") }
            let hosts = urls.map { $0?.host ?? "missing" }
            let schedule = tracking["videostatsScheduledFlushWalltimeSeconds"].array.compactMap(\.int)
            let session = try DiscoveryAudit(response: json, request: player.request).session
            Self.write("Server session: \(session)")
            Self.write("Signature timestamp \(player.script.timestamp); playback \(hosts[0]); watch time \(hosts[1])")
            Self.write("Reports at \(schedule) s, then every \(tracking["videostatsDefaultFlushIntervalSeconds"].int ?? 0) s.")
            guard session == .signedIn, urls.allSatisfy(Self.acceptsReportURL) else { return false }
            guard send else {
                Self.write("No play was reported.")
                return true
            }
            let headers = try player.api.prepare(player.request.endpoint, [:], auth: player.credentials).headers.filter { $0.key != "Content-Type" }
            return try await Self.send(tracking, headers: headers)
        } catch let error as Unavailable {
            Self.write(error.reason)
            return false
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

    private static func account(_ videoID: String, settings: Settings) async throws -> MusicStream.Audio {
        let player = try await Self.player(videoID, settings: settings)
        let started = ContinuousClock.now
        let stream = try await MusicStream.Solver.shared.audio(player.data, videoID: videoID, player: player.script)
        Self.write("Player \(player.script.id) solved in \((ContinuousClock.now - started).formatted(.units(allowed: [.milliseconds])))")
        return stream
    }

    static func run(_ videoID: String, source: Source, settings: Settings) async -> Bool {
        let failure: String
        do {
            let stream = switch source {
            case .account: try await Self.account(videoID, settings: settings)
            case .guest: try await MusicStream.resolve(videoID: videoID, low: false)
            case .video: try await MusicStream.resolveVideo(videoID: videoID)
            }
            Self.write("\(source.label), \(stream.bitrate) bits/s, HLS segments")
            failure = try await Self.play(stream, showsVideo: source == .video)
        } catch MusicStream.Failure.signInRequired {
            failure = "YouTube requires sign-in for this request."
        } catch let error as Unavailable {
            failure = error.reason
        } catch {
            failure = "No compatible audio stream (\(type(of: error)))"
        }
        guard !failure.isEmpty else { return true }
        Self.write(failure)
        return false
    }

    private static func play(_ stream: MusicStream.Audio, showsVideo: Bool) async throws -> String {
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
                Self.write("Muted playback advanced before and after seeking in \(Int(item.duration.seconds)) s")
                guard showsVideo else { return "" }
                guard item.presentationSize.height > 0 else { return "The stream played without a picture" }
                let audio = try await item.asset.loadMediaSelectionGroup(for: .audible)
                let language = audio.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0)?.extendedLanguageTag }
                Self.write("Video \(Int(item.presentationSize.width))×\(Int(item.presentationSize.height)), audio language \(language ?? "unmarked"), \(audio?.options.count ?? 0) option(s)")
                return ""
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
        return "AVFoundation could not advance the stream at \(position.isFinite ? Int(position) : 0) s\(error)"
    }
}
