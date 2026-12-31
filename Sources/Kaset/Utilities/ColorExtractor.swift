import AppKit
import SwiftUI

enum ColorExtractor {
    struct ColorPalette: Equatable {
        let primary: Color
        let secondary: Color
        let lightTint: Color

        static let `default` = ColorPalette(
            primary: Color(nsColor: NSColor(white: 0.15, alpha: 1)),
            secondary: Color(nsColor: NSColor(white: 0.08, alpha: 1)),
            lightTint: Color(nsColor: NSColor.controlAccentColor).opacity(0.3)
        )
    }

    static func cachedPalette(for url: URL, targetSize: CGSize = CGSize(width: 64, height: 64), imageCache: ImageCache = .shared) async -> ColorPalette {
        guard let image = await imageCache.image(for: url, targetSize: targetSize) else { return .default }
        return self.extractPalette(from: image)
    }

    static func extractPalette(from image: NSImage) -> ColorPalette {
        let side = 8
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return .default }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return .default }
        let bytes = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: side * side * 4), count: side * side * 4)
        var total = SIMD4<Double>.zero
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let rgb = SIMD3<Double>(Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2])) / 255
            let brightness = rgb.max()
            guard brightness > 0.1, brightness < 0.95 else { continue }
            let weight = (brightness - rgb.min()) / brightness * 0.7 + 0.3
            total += SIMD4(rgb * weight, weight)
        }
        guard total.w > 0 else { return .default }
        let average = NSColor(red: total.x / total.w, green: total.y / total.w, blue: total.z / total.w, alpha: 1)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
        let dark = { (darken: CGFloat) in
            Color(nsColor: NSColor(hue: hue, saturation: min(saturation * 1.2, 1), brightness: max(brightness * (1 - darken), 0.05), alpha: 1))
        }
        return ColorPalette(
            primary: dark(0.4),
            secondary: dark(0.7),
            lightTint: Color(nsColor: NSColor(hue: hue, saturation: saturation * 0.4, brightness: min(brightness * 1.3 + 0.4, 1), alpha: 1))
        )
    }
}
