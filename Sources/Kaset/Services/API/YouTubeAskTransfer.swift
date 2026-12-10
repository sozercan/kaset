import Foundation
import YouTubeAskCore

enum YouTubeAskTransfer {
    static func parse(_ data: Data) async throws -> YouTubeAskParsedConversation {
        do {
            return try await Task.detached(priority: .userInitiated) {
                try YouTubeAskParser.parseConversation(from: YouTubeAskWireDecoder.decode(data))
            }.value
        } catch is CancellationError {
            throw CancellationError()
        } catch YouTubeAskCoreError.responseTooLarge {
            throw YouTubeAskClientError.responseTooLarge
        } catch {
            throw YouTubeAskClientError.invalidResponse
        }
    }

    static func load(_ request: URLRequest, session: URLSession) async throws -> (Data, Int) {
        let limit = YouTubeAskLimits.maximumResponseBytes
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw YouTubeAskClientError.invalidResponse }
            guard http.expectedContentLength <= Int64(limit) else {
                bytes.task.cancel()
                throw YouTubeAskClientError.responseTooLarge
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else {
                    bytes.task.cancel()
                    throw YouTubeAskClientError.responseTooLarge
                }
                data.append(byte)
            }
            return (data, http.statusCode)
        } catch let error as YouTubeAskClientError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw YouTubeAskClientError.unavailable
        }
    }
}
