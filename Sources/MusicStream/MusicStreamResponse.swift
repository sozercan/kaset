import Foundation

extension MusicStream {
    struct Selection {
        let audio: Audio
        let length: Int
        let manifest: URL?
        let track: String?
    }

    struct AudioTrack: Decodable {
        enum CodingKeys: String, CodingKey {
            case id, audioIsDefault
        }

        let id: String?
        let isDefault: Bool

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            self.id = try values.decodeIfPresent(String.self, forKey: .id)
            self.isDefault = try values.decodeIfPresent(Bool.self, forKey: .audioIsDefault) ?? false
        }
    }

    struct Response: Decodable {
        struct Playability: Decodable {
            let status: String
        }

        struct Details: Decodable {
            let videoId: String
            let isLiveContent: Bool
        }

        struct Format: Decodable {
            let mimeType: String
            let bitrate: Int?
            let averageBitrate: Int?
            let contentLength: String?
            let url: String?
            let drmFamilies: ListPresence?
            let audioTrack: AudioTrack?
            let xtags: String?

            var rank: Int {
                let padded = (self.xtags ?? "").replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                    .padding(toLength: ((self.xtags ?? "").count + 3) / 4 * 4, withPad: "=", startingAt: 0)
                if Data(base64Encoded: padded)?.range(of: Data("\u{5}acont\u{12}\u{8}original".utf8)) != nil {
                    return 2
                }
                return self.audioTrack?.isDefault == false ? 0 : 1
            }

            var audio: Audio? {
                guard self.mimeType.hasPrefix("audio/mp4;"), self.mimeType.contains("mp4a"), self.drmFamilies?.isEmpty != false,
                      let bitrate = self.averageBitrate ?? self.bitrate, bitrate > 0, let url = MusicStream.streamURL(self.url)
                else { return nil }
                return Audio(url: url, bitrate: bitrate)
            }
        }

        struct Streams: Decodable {
            let adaptiveFormats: [Format]
            let hlsManifestUrl: String?
        }

        struct Context: Decodable {
            let visitorData: String?
        }

        struct ListPresence: Decodable {
            let isEmpty: Bool

            init(from decoder: any Decoder) throws {
                self.isEmpty = try decoder.unkeyedContainer().isAtEnd
            }
        }

        let playabilityStatus: Playability
        let videoDetails: Details?
        let streamingData: Streams?
        let adPlacements: ListPresence?
        let playerAds: ListPresence?
        let responseContext: Context?
    }

    package static func parse(_ data: Data, videoID: String, low: Bool) throws -> Audio {
        try self.select(JSONDecoder().decode(Response.self, from: data), videoID: videoID, low: low).audio
    }

    static func select(_ result: Response, videoID: String, low: Bool) throws -> Selection {
        if result.playabilityStatus.status == "LOGIN_REQUIRED" {
            throw Failure.signInRequired
        }
        guard result.playabilityStatus.status == "OK", result.videoDetails?.videoId == videoID else { throw Failure.unavailable }
        guard result.videoDetails?.isLiveContent == false else { throw Failure.live }
        guard result.adPlacements?.isEmpty != false, result.playerAds?.isEmpty != false else { throw Failure.ads }
        guard let streams = result.streamingData else { throw Failure.unavailable }
        let formats = streams.adaptiveFormats.compactMap { format in format.audio.map { (format: format, audio: $0) } }
        let rank = formats.map(\.format.rank).max()
        let preferred = formats.filter { $0.format.rank == rank }
        guard let best = preferred.max(by: { low ? $0.audio.bitrate > $1.audio.bitrate : $0.audio.bitrate < $1.audio.bitrate }) else {
            throw Failure.noAAC
        }
        return Selection(
            audio: best.audio, length: best.format.contentLength.flatMap(Int.init) ?? 0,
            manifest: MusicStream.streamURL(streams.hlsManifestUrl), track: best.format.audioTrack?.id
        )
    }
}
