import Foundation

package extension MusicStream {
    struct File: Sendable, Equatable {
        package let url: URL
        package let index: Int
        package let bitrate: Int
    }

    typealias Solve = (_ name: String, _ value: String) throws -> String

    static func file(_ data: Data, videoID: String, solve: Solve) throws -> File {
        let streams = try Self.streams(JSONDecoder().decode(Response.self, from: data), videoID: videoID)
        let formats = streams.adaptiveFormats.filter { $0.rate != nil }
        let rank = formats.map(\.rank).max()
        guard let format = formats.first(where: { $0.itag == 141 && $0.rank == rank }), let bitrate = format.rate,
              let index = Int(format.indexRange?.end ?? ""), (1 ..< 1_048_576).contains(index) else { throw Failure.noAAC }
        let cipher = Self.form(format.signatureCipher ?? "")
        guard let address = format.url ?? cipher["url"], Self.streamURL(address) != nil,
              var components = URLComponents(string: address) else { throw Failure.noAAC }
        var items = components.percentEncodedQueryItems ?? []
        if let n = components.queryItems?.first(where: { $0.name == "n" })?.value {
            let solved = try Self.encoded(solve("n", n))
            items = items.map { $0.name == "n" ? URLQueryItem(name: "n", value: solved) : $0 }
        }
        if format.url == nil {
            guard let signature = cipher["s"] else { throw Failure.noAAC }
            try items.append(URLQueryItem(name: Self.encoded(cipher["sp"] ?? "signature"), value: Self.encoded(solve("sig", signature))))
        }
        components.percentEncodedQueryItems = items
        guard let url = Self.streamURL(components.string) else { throw Failure.unavailable }
        return File(url: url, index: index, bitrate: bitrate)
    }

    static func playlist(_ header: Data, url: URL) -> String? {
        let bytes = [UInt8](header)
        func number(_ offset: Int, _ length: Int) -> Int? {
            guard offset >= 0, offset + length <= bytes.count else { return nil }
            return Int(exactly: bytes[offset ..< offset + length].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        }
        var start = 0
        while let size = number(start, 4), size >= 8, number(start + 4, 4) != 0x7369_6478 {
            start += size
        }
        guard let size = number(start, 4), number(start + 4, 4) == 0x7369_6478, let version = number(start + 8, 1),
              let scale = number(start + 16, 4), scale > 0 else { return nil }
        let wide = version == 0 ? 4 : 8
        guard let first = number(start + 20 + wide, wide), first <= Int.max - start - size,
              let count = number(start + 22 + 2 * wide, 2), count > 0 else { return nil }
        var offset = start + size + first
        var lines = ["#EXT-X-MAP:URI=\"{$file}\",BYTERANGE=\"\(start)@0\""]
        var longest = 0.0
        for index in 0 ..< count {
            let entry = start + 24 + 2 * wide + index * 12
            guard let length = number(entry, 4), length >> 31 == 0, length <= Int.max - offset,
                  let ticks = number(entry + 4, 4) else { return nil }
            let seconds = Double(ticks) / Double(scale)
            lines += ["#EXTINF:\(seconds.formatted(.number.precision(.fractionLength(5)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))),", "#EXT-X-BYTERANGE:\(length)@\(offset)", "{$file}"]
            offset += length
            longest = max(longest, seconds)
        }
        let head = ["#EXTM3U", "#EXT-X-VERSION:8", "#EXT-X-DEFINE:NAME=\"file\",VALUE=\"\(url.absoluteString)\"", "#EXT-X-TARGETDURATION:\(Int(longest.rounded(.up)))", "#EXT-X-PLAYLIST-TYPE:VOD"]
        return (head + lines + ["#EXT-X-ENDLIST", ""]).joined(separator: "\n")
    }

    private static func encoded(_ value: String) throws -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved), !encoded.isEmpty else { throw Failure.unavailable }
        return encoded
    }

    private static func form(_ query: String) -> [String: String] {
        let fields = query.split(separator: "&").compactMap { field -> (String, String)? in
            let parts = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let value = parts[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding else { return nil }
            return (String(parts[0]), value)
        }
        return Dictionary(fields) { first, _ in first }
    }
}
