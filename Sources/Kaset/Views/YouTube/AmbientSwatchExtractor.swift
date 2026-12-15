import AppKit
import CoreGraphics
import SwiftUI

enum AmbientSwatchExtractor {
    private struct HueBin {
        var weight: Double = 0
        var red: Double = 0
        var green: Double = 0
        var blue: Double = 0
    }

    private static let sampleDimension = 24
    private static let binCount = 12

    static func loadPaletteAndSwatches(
        url: URL,
        size: CGSize
    ) async -> (palette: ColorExtractor.ColorPalette, swatches: [Color])? {
        guard let nsImage = await ImageCache.shared.image(for: url, targetSize: size) else {
            return nil
        }
        return (ColorExtractor.extractPalette(from: nsImage), Self.extractSwatches(from: nsImage))
    }

    static func loadSwatches(url: URL, size: CGSize) async -> [Color] {
        guard let nsImage = await ImageCache.shared.image(for: url, targetSize: size) else {
            return []
        }
        return Self.extractSwatches(from: nsImage)
    }

    static func loadStoryboardSwatches(sheet: StoryboardSheet) async -> [[Color]] {
        var sets: [[Color]] = []
        var lastNonEmpty: [Color] = []
        for (sheetIndex, sheetURL) in sheet.sheetURLs.enumerated() {
            guard let nsImage = await ImageCache.shared.image(for: sheetURL, targetSize: nil),
                  let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else {
                continue
            }
            let rects = sheet.cellRects(
                forSheetAt: sheetIndex,
                pixelWidth: cgImage.width,
                height: cgImage.height
            )
            for rect in rects {
                guard let cell = cgImage.cropping(to: rect) else { continue }
                let swatches = Self.extractSwatches(from: NSImage(cgImage: cell, size: .zero))
                if !swatches.isEmpty {
                    lastNonEmpty = swatches
                }
                sets.append(lastNonEmpty)
            }
        }
        return Array(sets.drop(while: \.isEmpty))
    }

    static func extractSwatches(from image: NSImage, maxCount: Int = 5) -> [Color] {
        let pixels = Self.samplePixels(of: image)
        var bins = [HueBin](repeating: HueBin(), count: Self.binCount)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            Self.accumulate(
                red: Double(pixels[offset]) / 255,
                green: Double(pixels[offset + 1]) / 255,
                blue: Double(pixels[offset + 2]) / 255,
                into: &bins
            )
        }

        let clusters = bins
            .filter { $0.weight > 0 }
            .sorted { $0.weight > $1.weight }
            .prefix(maxCount)
            .map { bin in
                Self.glowColor(
                    red: bin.red / bin.weight,
                    green: bin.green / bin.weight,
                    blue: bin.blue / bin.weight
                )
            }
        return Array(clusters)
    }

    private static func samplePixels(of image: NSImage) -> [UInt8] {
        let dimension = Self.sampleDimension
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(
                  data: nil,
                  width: dimension,
                  height: dimension,
                  bitsPerComponent: 8,
                  bytesPerRow: dimension * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return []
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: dimension, height: dimension))

        guard let data = context.data else {
            return []
        }
        let byteCount = dimension * dimension * 4
        let pointer = data.bindMemory(to: UInt8.self, capacity: byteCount)
        return Array(UnsafeBufferPointer(start: pointer, count: byteCount))
    }

    private static func accumulate(red: Double, green: Double, blue: Double, into bins: inout [HueBin]) {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let brightness = maxC
        let saturation = maxC > 0 ? (maxC - minC) / maxC : 0

        guard brightness > 0.12, brightness < 0.97, saturation > 0.18 else {
            return
        }

        let hue = Self.hue(red: red, green: green, blue: blue, maxC: maxC, minC: minC)
        let index = min(Self.binCount - 1, Int(hue / 360 * Double(Self.binCount)))
        let pixelWeight = saturation * brightness
        bins[index].weight += pixelWeight
        bins[index].red += red * pixelWeight
        bins[index].green += green * pixelWeight
        bins[index].blue += blue * pixelWeight
    }

    private static func hue(
        red: Double,
        green: Double,
        blue: Double,
        maxC: Double,
        minC: Double
    ) -> Double {
        let delta = maxC - minC
        guard delta > 0 else { return 0 }
        var hue: Double = if maxC == red {
            ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == green {
            (blue - red) / delta + 2
        } else {
            (red - green) / delta + 4
        }
        hue *= 60
        return hue < 0 ? hue + 360 : hue
    }

    private static func glowColor(red: Double, green: Double, blue: Double) -> Color {
        let base = NSColor(red: red, green: green, blue: blue, alpha: 1)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let boosted = NSColor(
            hue: hue,
            saturation: min(saturation * 1.35, 1),
            brightness: max(min(brightness * 1.1, 0.9), 0.55),
            alpha: 1
        )
        return Color(nsColor: boosted)
    }
}
