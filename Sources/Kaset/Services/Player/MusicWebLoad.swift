import Foundation

enum MusicPlaybackRoute: Equatable {
    case native(low: Bool)
    case web(WebPlaybackReason)

    var isNative: Bool {
        guard case .native = self else { return false }
        return true
    }

    func usesSameEngine(as other: MusicPlaybackRoute) -> Bool {
        switch (self, other) {
        case (.web, .web): true
        case let (.native(low), .native(otherLow)): low == otherLow
        default: false
        }
    }
}

struct MusicWebLoad: Equatable {
    let videoId: String
    let token: String
    var startAt: TimeInterval
    var wantsPlayback: Bool
    let route: MusicPlaybackRoute

    init(videoId: String, startAt: TimeInterval, wantsPlayback: Bool, route: MusicPlaybackRoute, token: String = UUID().uuidString) {
        self.videoId = videoId
        self.token = token
        self.startAt = startAt
        self.wantsPlayback = wantsPlayback
        self.route = route
    }
}

enum MusicWebBinding: Equatable {
    case idle
    case deferred(resumeAt: TimeInterval)
    case loading(MusicWebLoad)
    case loaded(MusicWebLoad)

    var load: MusicWebLoad? {
        switch self {
        case .idle, .deferred: nil
        case let .loading(load), let .loaded(load): load
        }
    }

    var isLoaded: Bool {
        if case .loaded = self {
            true
        } else {
            false
        }
    }

    var wantsPlayback: Bool {
        self.load?.wantsPlayback ?? false
    }

    func settingPlayback(_ wantsPlayback: Bool) -> MusicWebBinding {
        switch self {
        case .idle, .deferred:
            return self
        case var .loading(load):
            load.wantsPlayback = wantsPlayback
            return .loading(load)
        case var .loaded(load):
            load.wantsPlayback = wantsPlayback
            return .loaded(load)
        }
    }
}

struct MusicWebState: Equatable {
    let token: String
    let videoId: String
    let isPlaying: Bool
    let progress: TimeInterval
    let duration: TimeInterval
    let isAd: Bool
    let hasReadyMedia: Bool
    let title: String
    let artist: String
    let thumbnailURL: URL?
    let playbackRate: Double

    init(_ json: JSON) {
        self.token = json["token"].string ?? ""
        self.videoId = json["videoId"].string ?? ""
        self.isPlaying = json["isPlaying"].bool ?? false
        self.progress = json["progress"].double ?? 0
        self.duration = json["duration"].double ?? 0
        self.isAd = json["isAd"].bool ?? false
        self.hasReadyMedia = json["hasReadyMedia"].bool ?? false
        self.title = json["title"].string ?? ""
        self.artist = json["artist"].string ?? ""
        self.thumbnailURL = json["thumbnailUrl"].string.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        self.playbackRate = json["playbackRate"].double ?? 1
    }
}

enum MusicBridgeEvent: Equatable {
    case state(MusicWebState)
    case ended(token: String, videoId: String)
    case remote(RemoteMusicCommandPayload)
    case airPlay(isConnected: Bool)
    case injection(videoId: String, confirmed: Bool, sourceNotReady: Bool)

    init?(_ json: JSON) {
        switch json["type"].string {
        case "STATE_UPDATE": self = .state(MusicWebState(json))
        case "TRACK_ENDED": self = .ended(token: json["token"].string ?? "", videoId: json["videoId"].string ?? "")
        case "REMOTE_PLAY": self = .remote(.play)
        case "REMOTE_PAUSE": self = .remote(.pause)
        case "REMOTE_NEXT": self = .remote(.trackNavigation(direction: .forward))
        case "REMOTE_PREVIOUS": self = .remote(.trackNavigation(direction: .backward))
        case "AIRPLAY_STATUS": self = .airPlay(isConnected: json["isConnected"].bool ?? false)
        case "QUEUE_INJECTION_RESULT":
            guard let videoId = json["videoId"].string else { return nil }
            let reason = json["reason"].string
            self = .injection(
                videoId: videoId,
                confirmed: json["success"].bool == true && reason == "queue-readback-confirmed",
                sourceNotReady: reason == "queue-source-not-ready"
            )
        default: return nil
        }
    }
}
