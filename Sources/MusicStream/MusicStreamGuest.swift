import Foundation
import Synchronization

package extension MusicStream {
    final class Guest: Sendable {
        private struct State {
            var visitor: String?
            var delivery = Delivery.untested
        }

        package static let shared = Guest(session: MusicStream.session)
        private static let fileLimit = 10 * 1_048_576
        private static let refusalOffset = 1_048_577

        private let session: URLSession
        private let state = Mutex(State())

        package init(session: URLSession) {
            self.session = session
        }

        package func resolve(videoID: String, low: Bool, delivery: Delivery = .untested) async throws -> Audio {
            let sent = self.state.withLock { $0.visitor }
            let selection: Selection
            do {
                selection = try await self.load(videoID, low: low, visitor: sent)
            } catch Failure.signInRequired {
                selection = try await self.retry(videoID, low: low, sent: sent)
            }
            let refused = await self.refusesFiles(selection)
            if delivery == .segments || refused {
                return try await self.segments(selection, low: low)
            }
            if selection.length > Self.fileLimit, let audio = try? await self.segments(selection, low: low) {
                return audio
            }
            return selection.audio
        }

        private func retry(_ videoID: String, low: Bool, sent: String?) async throws -> Selection {
            if sent != nil, let selection = try? await self.load(videoID, low: low, visitor: nil) {
                return selection
            }
            guard let fresh = self.state.withLock({ $0.visitor }), fresh != sent else { throw Failure.signInRequired }
            return try await self.load(videoID, low: low, visitor: fresh)
        }

        private func load(_ videoID: String, low: Bool, visitor: String?) async throws -> Selection {
            let (data, response) = try await self.session.data(for: MusicStream.request(videoID: videoID, visitor: visitor))
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == 401 || status == 403 {
                throw Failure.refused
            }
            guard status == 200 else { throw Failure.unavailable }
            let result = try JSONDecoder().decode(Response.self, from: data)
            if let issued = result.responseContext?.visitorData {
                self.state.withLock { $0 = $0.visitor == issued ? $0 : State(visitor: issued) }
            }
            return try MusicStream.select(result, videoID: videoID, low: low)
        }

        private func refusesFiles(_ selection: Selection) async -> Bool {
            let (visitor, known) = self.state.withLock { ($0.visitor, $0.delivery) }
            guard known == .untested, selection.length > Self.refusalOffset else { return known == .segments }
            var request = URLRequest(url: selection.audio.url, timeoutInterval: 3)
            request.setValue("bytes=\(selection.length - 1)-\(selection.length - 1)", forHTTPHeaderField: "Range")
            guard let status = try? await (self.session.data(for: request).1 as? HTTPURLResponse)?.statusCode,
                  status == 206 || status == 403 else { return false }
            self.state.withLock { $0.delivery = $0.visitor == visitor ? (status == 403 ? .segments : .files) : $0.delivery }
            return status == 403
        }

        private func segments(_ selection: Selection, low: Bool) async throws -> Audio {
            guard let manifest = selection.manifest else { throw Failure.noAAC }
            var request = URLRequest(url: manifest)
            request.setValue(MusicStream.agent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await self.session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let playlist = String(bytes: data, encoding: .utf8),
                  let url = MusicStream.rendition(playlist, low: low, track: selection.track)
            else { throw Failure.noAAC }
            return Audio(url: url, bitrate: selection.audio.bitrate)
        }
    }

    static func rendition(_ playlist: String, low: Bool, track: String?) -> URL? {
        let audio = playlist.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") }
        let renditions = (low ? ["233", "234"] : ["234", "233"]).flatMap { group in audio.filter { $0.contains("GROUP-ID=\"\(group)\"") } }
        let own = track.flatMap { id in renditions.first { $0.contains("YT-EXT-AUDIO-CONTENT-ID=\"\(id)\"") } }
        let uri = (track == nil ? renditions.first : own)?.components(separatedBy: "URI=\"").dropFirst().first?.prefix { $0 != "\"" }
        return MusicStream.streamURL(uri.map(String.init))
    }
}
