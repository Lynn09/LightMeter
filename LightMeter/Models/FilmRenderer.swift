import CoreImage
import Foundation

struct FilmEffects: Equatable, Sendable {
    var grain = false
    var halation = false
    var longEdgeMM: Double = 36
    var framePixels: Double = 0
    var correction = ScanCorrection()

    func framed(_ image: CGImage, crop: CGAffineTransform?) -> Self {
        guard let crop else { return self }
        var result = self
        let w = CGFloat(image.width), h = CGFloat(image.height)
        result.framePixels = max(hypot(crop.a * w, crop.b * h), hypot(crop.c * w, crop.d * h)).rounded()
        return result
    }
}

/// Local research only. A process keeps the same validated cubes for preview and export.
enum FilmRenderer {
    static func available(_ key: String) -> Bool {
        cube(key) != nil
    }

    static func render(_ source: CGImage, key: String, compensation: Double,
                       effects: FilmEffects = FilmEffects()) -> CGImage? {
        #if DEBUG || SPEKTRAFILM_BETA
        guard let data = cube(key), compensation.isFinite else { return nil }
        var image = CIImage(cgImage: source)
        if compensation != 0 {
            // The cube is indexed by encoded sRGB. Apply stops to linear light first.
            image = image.applyingFilter("CISRGBToneCurveToLinear")
                .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: compensation])
                .applyingFilter("CILinearToSRGBToneCurve")
        }
        let exposed = image
        image = image.applyingFilter("CIColorCube", parameters: [
            "inputCubeDimension": dimension, "inputCubeData": data
        ])
        let correction = effects.correction
        if correction.version == 1, correction != ScanCorrection() {
            let warm = CGFloat(correction.warmth) * 0.008
            let tint = CGFloat(correction.tint) * 0.006
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1 + warm + tint, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1 - tint, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 1 - warm + tint, w: 0)
            ]).applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1 + Double(correction.saturation) * 0.025
            ])
        }
        let pixels = effects.framePixels > 0 ? effects.framePixels : max(image.extent.width, image.extent.height)
        let density = pixels / effects.longEdgeMM
        guard density.isFinite, density > 0 else { return nil }
        // Artistic scales at the film plane, not measurements of individual emulsions.
        if effects.halation {
            image = addHalation(to: image, exposed: exposed, radius: min(64, max(1, density * 0.18)))
        }
        if effects.grain {
            image = addGrain(to: image, size: density * 0.04)
        }
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space)
        #else
        return nil
        #endif
    }

    private static func cube(_ key: String) -> Data? {
        #if DEBUG || SPEKTRAFILM_BETA
        return cubes[key]
        #else
        return nil
        #endif
    }

    #if DEBUG || SPEKTRAFILM_BETA
    // A fixed monochrome noise tile keeps live, frozen and saved frames in phase.
    private static let noise: CIImage = {
        let side = 512
        var state: UInt32 = 0x9E3779B9
        var bytes = Data(capacity: side * side)
        for _ in 0..<(side * side) {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            bytes.append(UInt8(truncatingIfNeeded: state))
        }
        return CIImage(bitmapData: bytes, bytesPerRow: side, size: CGSize(width: side, height: side),
                       format: .R8, colorSpace: nil)
            .applyingFilter("CIAffineTile")
    }()

    private static func addGrain(to image: CIImage, size: Double) -> CIImage {
        // Overlay preserves the black and white points while texturing midtones.
        // Below one pixel, attenuate unresolved grains instead of aliasing the tile.
        let scale = min(8, max(1, size))
        let amplitude = 0.10 * min(1, size)
        let bias = (1 - amplitude) / 2
        let channel = CIVector(x: amplitude, y: 0, z: 0, w: 0)
        let texture = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .cropped(to: image.extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": channel, "inputGVector": channel, "inputBVector": channel,
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
            ])
        return texture.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: image])
    }

    private static func addHalation(to image: CIImage, exposed: CIImage, radius: Double) -> CIImage {
        // Threshold before the LUT compresses highlights, then diffuse a warm glow.
        let luma = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        let glow = exposed.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": luma, "inputGVector": luma, "inputBVector": luma,
            "inputBiasVector": CIVector(x: -0.8, y: -0.8, z: -0.8, w: 0)
        ]).applyingFilter("CIColorClamp", parameters: [
            "inputMaxComponents": CIVector(x: 0.2, y: 0.2, z: 0.2, w: 1)
        ]).clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: image.extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputGVector": CIVector(x: 0, y: 0.25, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: 0.08, w: 0)
            ])
        return glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: image])
    }

    private static let dimension = 33
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let context = CIContext(options: [.workingColorSpace: space, .cacheIntermediates: false])
    private static let cubes: [String: Data] = {
        let profiles = [
            "fujifilm_velvia_100", "fujifilm_provia_100f", "kodak_ektachrome_100",
            "kodak_portra_160", "kodak_portra_400", "kodak_gold_200", "kodak_ultramax_400"
        ]
        var tables: [String: Data] = [:]
        for key in profiles { tables[key] = load(key) }
        return tables
    }()

    private static func load(_ key: String) -> Data? {
        let url: URL
        #if FILM_RENDERER_TEST
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        #if SPEKTRAFILM_BETA
        url = root.appendingPathComponent("BetaLUT").appendingPathComponent(key + ".bin")
        #else
        url = root.appendingPathComponent("LocalLUT").appendingPathComponent(key + ".bin")
        #endif
        #elseif SPEKTRAFILM_BETA
        guard let bundled = Bundle.main.url(forResource: key, withExtension: "bin", subdirectory: "BetaLUT") else { return nil }
        url = bundled
        #else
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        url = documents.appendingPathComponent("LocalLUT").appendingPathComponent(key + ".bin")
        #endif
        let count = dimension * dimension * dimension * 4 * MemoryLayout<Float>.size
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: count + 1), data.count == count else { return nil }
        // Red advances fastest. RGBA Float32 is little-endian on supported Apple devices.
        let valid = data.withUnsafeBytes { bytes in
            for (index, component) in bytes.bindMemory(to: Float.self).enumerated() {
                guard (0...1).contains(component), index % 4 != 3 || component == 1 else { return false }
            }
            return true
        }
        return valid ? data : nil
    }
    #endif
}
