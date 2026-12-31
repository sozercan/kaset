import AppKit

struct ArtworkPalette: Equatable {
    struct Swatch: Equatable {
        var color: OKLabColor
        var share: Double

        var prominence: Double {
            self.share.squareRoot() * (0.03 + min(self.color.chroma * 6, 0.9))
        }
    }

    static let neutral = ArtworkPalette(sorted: [
        Swatch(color: OKLabColor(lightness: 0.35, greenRed: 0, blueYellow: 0), share: 0.6),
        Swatch(color: OKLabColor(lightness: 0.6, greenRed: 0, blueYellow: 0), share: 0.4),
    ])

    let swatches: [Swatch]

    private init(sorted swatches: [Swatch]) {
        self.swatches = swatches
    }

    init?(swatches: [Swatch]) {
        guard !swatches.isEmpty else { return nil }
        self.swatches = swatches.sorted { $0.prominence > $1.prominence }
    }

    var lead: OKLabColor {
        self.swatches.first?.color ?? OKLabColor(lightness: 0.5, greenRed: 0, blueYellow: 0)
    }

    var accent: OKLabColor {
        let lead = self.lead
        let rated = self.swatches.dropFirst().filter { $0.color.chroma > 0.035 && $0.share > 0.03 }.map { swatch in
            (color: swatch.color, rating: Self.accentRating(swatch, against: lead))
        }
        guard let best = rated.max(by: { $0.rating < $1.rating }), best.rating > 0.012 else { return lead }
        return best.color
    }

    func support(for accent: OKLabColor) -> OKLabColor {
        guard accent == self.lead else { return self.lead }
        return self.swatches.dropFirst().first?.color ?? accent
    }

    private static func accentRating(_ swatch: Swatch, against lead: OKLabColor) -> Double {
        swatch.color.chroma * pow(swatch.share, 0.35) * (0.2 + swatch.color.hueDistance(to: lead)) * (0.5 + swatch.color.lightness)
    }
}

extension ArtworkPalette {
    private static let side = 40
    private static let minimumAlpha = 25.0
    private static let clusterCount = 8
    private static let mergeDistanceSquared = 0.055 * 0.055

    static func load(_ url: URL, imageCache: ImageCache = .shared) async -> ArtworkPalette? {
        guard let image = await imageCache.image(for: url, targetSize: CGSize(width: 64, height: 64)) else { return nil }
        return await Self.extract(from: image)
    }

    @concurrent static func extract(from image: NSImage) async -> ArtworkPalette? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return Self.extract(from: source)
    }

    static func palette(of pixels: [OKLabColor]) -> ArtworkPalette? {
        guard !pixels.isEmpty else { return nil }
        var centers = Self.seeds(in: pixels)
        var counts: [Double] = []
        for _ in 0 ..< 8 {
            var sums = Array(repeating: SIMD3<Double>.zero, count: centers.count)
            counts = Array(repeating: 0, count: centers.count)
            for pixel in pixels {
                var nearest = 0
                var best = Double.infinity
                for index in centers.indices {
                    let distance = Self.squaredDistance(pixel, centers[index])
                    if distance < best {
                        best = distance
                        nearest = index
                    }
                }
                sums[nearest] += pixel.vector
                counts[nearest] += 1
            }
            let previous = centers
            for i in centers.indices where counts[i] > 0 {
                let mean = sums[i] / counts[i]
                centers[i] = OKLabColor(lightness: mean.x, greenRed: mean.y, blueYellow: mean.z)
            }
            if centers == previous {
                break
            }
        }
        let swatches = zip(centers, counts).map { Swatch(color: $0, share: $1 / Double(pixels.count)) }
        return ArtworkPalette(swatches: Self.merged(swatches.filter { $0.share > 0.008 }))
    }

    private static func merged(_ swatches: [Swatch]) -> [Swatch] {
        var result: [Swatch] = []
        for swatch in swatches.sorted(by: { $0.share > $1.share }) {
            guard let index = result.firstIndex(where: { Self.squaredDistance($0.color, swatch.color) < Self.mergeDistanceSquared }) else {
                result.append(swatch)
                continue
            }
            let share = result[index].share + swatch.share
            let blended = (result[index].color.vector * result[index].share + swatch.color.vector * swatch.share) / share
            result[index] = Swatch(color: OKLabColor(lightness: blended.x, greenRed: blended.y, blueYellow: blended.z), share: share)
        }
        return result
    }

    private static func seeds(in pixels: [OKLabColor]) -> [OKLabColor] {
        var seeds = [OKLabColor.average(pixels)]
        var distances = Array(repeating: Double.infinity, count: pixels.count)
        while seeds.count < Self.clusterCount, let newest = seeds.last {
            var farthest = 0
            for i in pixels.indices {
                distances[i] = min(distances[i], Self.squaredDistance(pixels[i], newest))
                if distances[i] > distances[farthest] {
                    farthest = i
                }
            }
            guard distances[farthest] > 0.02 * 0.02 else { break }
            seeds.append(pixels[farthest])
        }
        return seeds
    }

    private static func squaredDistance(_ lhs: OKLabColor, _ rhs: OKLabColor) -> Double {
        let delta = (lhs.vector - rhs.vector) * SIMD3(0.55, 1.5, 1.5)
        return (delta * delta).sum()
    }

    static func extract(from source: CGImage) -> ArtworkPalette? {
        let side = Self.side
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let square = CGFloat(min(source.width, source.height)) * (source.width == source.height ? 1 : 0.74)
        let crop = CGRect(x: (CGFloat(source.width) - square) / 2, y: (CGFloat(source.height) - square) / 2, width: square, height: square)
        context.interpolationQuality = .medium
        context.draw(source.cropping(to: crop.integral) ?? source, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let bytes = UnsafeRawBufferPointer(start: data, count: side * side * 4)
        let pixels = stride(from: 0, to: bytes.count, by: 4).compactMap { offset -> OKLabColor? in
            let alpha = Double(bytes[offset + 3])
            guard alpha > Self.minimumAlpha else { return nil }
            return OKLabColor(
                red: min(Double(bytes[offset]) / alpha, 1),
                green: min(Double(bytes[offset + 1]) / alpha, 1),
                blue: min(Double(bytes[offset + 2]) / alpha, 1)
            )
        }
        return Self.palette(of: pixels)
    }
}
