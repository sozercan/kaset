import Foundation

extension MusicStream {
    struct Selection {
        let audio: Audio
        let manifest: URL?
        let track: String?
    }

    struct ByteRange: Decodable {
        let end: String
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
            let itag: Int?
            let mimeType: String
            let bitrate: Int?
            let averageBitrate: Int?
            let url: String?
            let signatureCipher: String?
            let indexRange: ByteRange?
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

            var rate: Int? {
                guard self.mimeType.hasPrefix("audio/mp4;"), self.mimeType.contains("mp4a"), self.drmFamilies?.isEmpty != false,
                      let bitrate = self.averageBitrate ?? self.bitrate, bitrate > 0 else { return nil }
                return bitrate
            }

            var audio: Audio? {
                guard let rate = self.rate, let url = MusicStream.streamURL(self.url) else { return nil }
                return Audio(url: url, bitrate: rate)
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
        let streams = try Self.streams(result, videoID: videoID)
        let formats = streams.adaptiveFormats.compactMap { format in format.audio.map { (format: format, audio: $0) } }
        let rank = formats.map(\.format.rank).max()
        let preferred = formats.filter { $0.format.rank == rank }
        guard let best = preferred.max(by: { low ? $0.audio.bitrate > $1.audio.bitrate : $0.audio.bitrate < $1.audio.bitrate }) else {
            throw Failure.noAAC
        }
        return Selection(
            audio: best.audio, manifest: MusicStream.streamURL(streams.hlsManifestUrl), track: best.format.audioTrack?.id
        )
    }

    static func streams(_ result: Response, videoID: String) throws -> Response.Streams {
        if result.playabilityStatus.status == "LOGIN_REQUIRED" {
            throw Failure.signInRequired
        }
        guard result.playabilityStatus.status == "OK", result.videoDetails?.videoId == videoID else { throw Failure.unavailable }
        guard result.videoDetails?.isLiveContent == false else { throw Failure.live }
        guard result.adPlacements?.isEmpty != false, result.playerAds?.isEmpty != false else { throw Failure.ads }
        guard let streams = result.streamingData else { throw Failure.unavailable }
        return streams
    }
}
