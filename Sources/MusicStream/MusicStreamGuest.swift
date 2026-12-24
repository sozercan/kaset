import Foundation
import Synchronization

package extension MusicStream {
    final class Guest: Sendable {
        package static let shared = Guest(session: MusicStream.session)

        private let session: URLSession
        private let visitor = Mutex<String?>(nil)

        package init(session: URLSession) {
            self.session = session
        }

        package func resolve(videoID: String, low: Bool) async throws -> Audio {
            let selection = try await self.selection(videoID, low: low)
            guard let manifest = selection.manifest, let playlist = try await self.playlist(manifest),
                  let url = MusicStream.rendition(playlist, low: low, track: selection.track)
            else { throw Failure.noAAC }
            return Audio(url: url, bitrate: selection.audio.bitrate)
        }

        package func resolveVideo(videoID: String) async throws -> Audio {
            let selection = try await self.selection(videoID, low: false)
            guard let manifest = selection.manifest, let playlist = try await self.playlist(manifest),
                  let url = MusicStream.video(playlist, manifest: manifest, track: selection.track)
            else { throw Failure.noVideo }
            return Audio(url: url, bitrate: selection.audio.bitrate)
        }

        private func selection(_ videoID: String, low: Bool) async throws -> Selection {
            let sent = self.visitor.withLock { $0 }
            do {
                return try await self.load(videoID, low: low, visitor: sent)
            } catch Failure.signInRequired {
                return try await self.retry(videoID, low: low, sent: sent)
            }
        }

        private func retry(_ videoID: String, low: Bool, sent: String?) async throws -> Selection {
            if sent != nil, let selection = try? await self.load(videoID, low: low, visitor: nil) {
                return selection
            }
            guard let fresh = self.visitor.withLock({ $0 }), fresh != sent else { throw Failure.signInRequired }
            return try await self.load(videoID, low: low, visitor: fresh)
        }

        private func load(_ videoID: String, low: Bool, visitor: String?) async throws -> Selection {
            let (data, response) = try await self.session.data(for: MusicStream.request(videoID: videoID, visitor: visitor))
            guard try Self.accepts(response) else { throw Failure.unavailable }
            let result = try JSONDecoder().decode(Response.self, from: data)
            if let issued = result.responseContext?.visitorData {
                self.visitor.withLock { $0 = issued }
            }
            return try MusicStream.select(result, videoID: videoID, low: low)
        }

        private func playlist(_ manifest: URL) async throws -> String? {
            var request = URLRequest(url: manifest)
            request.setValue(MusicStream.agent, forHTTPHeaderField: "User-Agent")
            let (data, response) = try await self.session.data(for: request)
            return try Self.accepts(response) ? String(bytes: data, encoding: .utf8) : nil
        }

        private static func accepts(_ response: URLResponse) throws -> Bool {
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status != 401, status != 403 else { throw Failure.refused }
            return status == 200
        }
    }

    static func video(_ playlist: String, manifest: URL, track: String?) -> URL? {
        let lines = playlist.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.contains(where: { $0.hasPrefix("#EXT-X-STREAM-INF:") && $0.contains("RESOLUTION=") }) else { return nil }
        guard let track else { return manifest }
        let own = lines.compactMap { line -> String? in
            guard line.hasPrefix("#EXT-X-MEDIA:"), line.contains("TYPE=AUDIO") else { return line }
            return line.contains("YT-EXT-AUDIO-CONTENT-ID=\"\(track)\"") ? line.replacingOccurrences(of: "DEFAULT=NO", with: "DEFAULT=YES") : nil
        }
        guard own.contains(where: { $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") }) else { return nil }
        return URL(string: "data:application/vnd.apple.mpegurl;base64," + Data(own.joined(separator: "\n").utf8).base64EncodedString())
    }

    static func rendition(_ playlist: String, low: Bool, track: String?) -> URL? {
        let audio = playlist.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") }
        let renditions = (low ? ["233", "234"] : ["234", "233"]).flatMap { group in audio.filter { $0.contains("GROUP-ID=\"\(group)\"") } }
        let own = track.flatMap { id in renditions.first { $0.contains("YT-EXT-AUDIO-CONTENT-ID=\"\(id)\"") } }
        let uri = (track == nil ? renditions.first : own)?.components(separatedBy: "URI=\"").dropFirst().first?.prefix { $0 != "\"" }
        return MusicStream.streamURL(uri.map(String.init))
    }
}
