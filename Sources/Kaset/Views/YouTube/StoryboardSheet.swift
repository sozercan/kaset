import CoreGraphics
import Foundation

struct StoryboardSheet: Equatable {
    let sheetURLs: [URL]
    private let cols: Int
    private let rows: Int
    private let frameCount: Int

    private static let maxGridDimension = 50
    private static let maxFrameCount = 10000
    private static let maxSheets = 8

    init?(spec: String) {
        let parts = spec.components(separatedBy: "|")
        guard parts.count >= 2 else { return nil }

        let fields = parts[1].components(separatedBy: "#")
        guard fields.count >= 8,
              let cols = Int(fields[3]),
              let rows = Int(fields[4]),
              let frameCount = Int(fields[2]),
              cols > 0, cols <= Self.maxGridDimension,
              rows > 0, rows <= Self.maxGridDimension,
              frameCount > 0, frameCount <= Self.maxFrameCount
        else {
            return nil
        }

        let sheetCount = min(
            Int((Double(frameCount) / Double(cols * rows)).rounded(.up)),
            Self.maxSheets
        )
        let urls = Self.sheetURLs(base: parts[0], name: fields[6], sigh: fields[7], sheetCount: sheetCount)
        guard !urls.isEmpty else { return nil }

        self.sheetURLs = urls
        self.cols = cols
        self.rows = rows
        self.frameCount = frameCount
    }

    func frame(at fraction: Double) -> Frame? {
        guard fraction.isFinite else { return nil }
        let index = min(Int(max(0, min(fraction, 1)) * Double(self.frameCount)), self.frameCount - 1)
        let perSheet = self.cols * self.rows
        let sheetIndex = index / perSheet
        guard let url = self.sheetURLs[safe: sheetIndex] else { return nil }
        return Frame(url: url, sheet: self, sheetIndex: sheetIndex, cellIndex: index % perSheet)
    }

    struct Frame: Equatable {
        let url: URL
        let sheet: StoryboardSheet
        let sheetIndex: Int
        let cellIndex: Int

        func crop(_ image: CGImage) -> CGImage? {
            let rects = self.sheet.cellRects(forSheetAt: self.sheetIndex, pixelWidth: image.width, height: image.height)
            guard let rect = rects[safe: self.cellIndex] else { return nil }
            return image.cropping(to: rect)
        }
    }

    func cellRects(forSheetAt sheetIndex: Int, pixelWidth width: Int, height: Int) -> [CGRect] {
        let cellW = width / self.cols
        let cellH = height / self.rows
        guard cellW > 0, cellH > 0 else { return [] }
        let perSheet = self.cols * self.rows
        let remaining = self.frameCount - sheetIndex * perSheet
        guard remaining > 0 else { return [] }
        return (0 ..< min(perSheet, remaining)).map { cell in
            CGRect(
                x: cell % self.cols * cellW,
                y: cell / self.cols * cellH,
                width: cellW,
                height: cellH
            )
        }
    }

    private static func sheetURLs(base: String, name: String, sigh: String, sheetCount: Int) -> [URL] {
        (0 ..< sheetCount).compactMap { sheet in
            let resolved = base
                .replacingOccurrences(of: "$L", with: "0")
                .replacingOccurrences(of: "$N", with: name)
                .appending("&sigh=\(sigh)")
                .replacingOccurrences(of: "$M", with: String(sheet))
            guard let url = URL(string: resolved), Self.isAllowedStoryboardURL(url) else { return nil }
            return url
        }
    }

    private static func isAllowedStoryboardURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased()
        else {
            return false
        }
        return host == "ytimg.com" || host.hasSuffix(".ytimg.com")
    }
}
