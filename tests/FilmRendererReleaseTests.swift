import Foundation
import CoreGraphics

@main
enum FilmRendererReleaseTests {
    static func main() throws {
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let localDir = root.appendingPathComponent("LocalLUT", isDirectory: true)
        let betaDir = root.appendingPathComponent("BetaLUT", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: localDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: betaDir, withIntermediateDirectories: true)

        var cube = [Float]()
        cube.reserveCapacity(33 * 33 * 33 * 4)
        for b in 0...32 {
            for g in 0...32 {
                for r in 0...32 {
                    cube.append(contentsOf: [Float(r) / 32, Float(g) / 32, Float(b) / 32, 1])
                }
            }
        }
        let cubeData = cube.withUnsafeBytes { Data($0) }

        let pixels: [UInt8] = [128, 128, 128, 255, 64, 192, 32, 255, 255, 255, 255, 255, 0, 0, 0, 255]
        let source = CGImage(
            width: 2, height: 2, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
            provider: CGDataProvider(data: Data(pixels) as CFData)!,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!

        let allKeys = [
            "fujifilm_velvia_100", "fujifilm_provia_100f", "kodak_ektachrome_100",
            "kodak_portra_160", "kodak_portra_400", "kodak_gold_200", "kodak_ultramax_400"
        ]

        #if SPEKTRAFILM_BETA
        // Beta must read ONLY from BetaLUT/, reject corrupt LUTs, and reject Velvia 50.
        try cubeData.write(to: betaDir.appendingPathComponent("kodak_portra_400.bin"))
        try cubeData.write(to: localDir.appendingPathComponent("fujifilm_velvia_100.bin"))
        try Data(repeating: 0, count: 1024).write(to: betaDir.appendingPathComponent("fujifilm_provia_100f.bin"))

        require(FilmRenderer.available("kodak_portra_400"), "Beta must load valid LUT from BetaLUT/")
        require(FilmRenderer.render(source, key: "kodak_portra_400", compensation: 0) != nil,
                "Beta must render valid LUT from BetaLUT/")
        require(!FilmRenderer.available("fujifilm_velvia_100"),
                "Beta must not read LUTs from LocalLUT/")
        require(!FilmRenderer.available("fujifilm_provia_100f"),
                "Beta must reject truncated/corrupt LUTs")
        require(!FilmRenderer.available("fujifilm_velvia_50"),
                "Beta must reject unavailable Velvia 50")
        print("FilmRendererReleaseTests (Beta) passed")
        #else
        // Release must return false/nil even when valid LUTs exist in both directories.
        for key in allKeys {
            try cubeData.write(to: localDir.appendingPathComponent(key + ".bin"))
            try cubeData.write(to: betaDir.appendingPathComponent(key + ".bin"))
        }
        for key in allKeys {
            require(!FilmRenderer.available(key), "Release must disable FilmRenderer.available(\(key))")
            require(FilmRenderer.render(source, key: key, compensation: 0) == nil,
                    "Release must disable FilmRenderer.render(\(key))")
        }
        print("FilmRendererReleaseTests (Release) passed")
        #endif
    }
}
