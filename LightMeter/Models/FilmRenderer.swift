import CoreImage
import Foundation

/// Local research only. A process keeps the same validated cubes for preview and export.
enum FilmRenderer {
    static func available(_ key: String) -> Bool {
        cube(key) != nil
    }

    static func render(_ source: CGImage, key: String, compensation: Double) -> CGImage? {
        #if DEBUG
        guard let data = cube(key), compensation.isFinite else { return nil }
        var image = CIImage(cgImage: source)
        if compensation != 0 {
            // The cube is indexed by encoded sRGB. Apply stops to linear light first.
            image = image.applyingFilter("CISRGBToneCurveToLinear")
                .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: compensation])
                .applyingFilter("CILinearToSRGBToneCurve")
        }
        image = image.applyingFilter("CIColorCube", parameters: [
            "inputCubeDimension": dimension, "inputCubeData": data
        ])
        return context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: space)
        #else
        return nil
        #endif
    }

    private static func cube(_ key: String) -> Data? {
        #if DEBUG
        return cubes[key]
        #else
        return nil
        #endif
    }

    #if DEBUG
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
        #if FILM_RENDERER_TEST
        let documents = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        #else
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        #endif
        let url = documents.appendingPathComponent("LocalLUT").appendingPathComponent(key + ".bin")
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
