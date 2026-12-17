import Foundation
import MusicStream

extension YTMusicClient {
    static func audioStream(videoID: String, low: Bool) async throws -> URL {
        do {
            return try await MusicStream.resolve(videoID: videoID, low: low).url
        } catch MusicStream.Failure.refused {
            throw YTMusicError.authExpired
        }
    }
}
