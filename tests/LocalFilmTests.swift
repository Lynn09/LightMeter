import Foundation
import CoreGraphics

/// Run separately with locally generated cubes. No film data ships with the tests.
@main enum LocalFilmTests {
    static func main() throws {
        var pixels = [UInt8]()
        for n in 0..<256 {
            pixels += [UInt8(n), UInt8((n * 31) % 256), UInt8(255 - n), 255]
        }
        let source = CGImage(width: 16, height: 16, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 64,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                             provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                             shouldInterpolate: false, intent: .defaultIntent)!
        func bytes(_ image: CGImage) -> Data {
            let raw = image.dataProvider!.data! as Data
            var data = Data()
            for row in 0..<image.height {
                let start = row * image.bytesPerRow
                data.append(raw[start ..< start + image.width * 4])
            }
            return data
        }
        var results = Set<Data>()
        let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("LocalLUT")
        let firstPair = ["kodak_portra_400", "fujifilm_velvia_100"]
        let additions = ["fujifilm_provia_100f", "kodak_ektachrome_100", "kodak_portra_160",
                         "kodak_gold_200", "kodak_ultramax_400"]
        let installed = firstPair + additions.filter {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0 + ".bin").path)
        }
        precondition(!FilmRenderer.available("fujifilm_velvia_50"))
        for key in installed {
            precondition(FilmRenderer.available(key), "Missing or invalid local table: \(key)")
            for ev in [-1.0, 0, 1] {
                let preview = FilmRenderer.render(source, key: key, compensation: ev)!
                let photo = try PreviewPhoto(source: source, viewToSensor: .identity,
                                             compensation: ev, simulationKey: key).render()
                precondition(bytes(preview) == bytes(photo))
                results.insert(bytes(photo))
                let crop = CGAffineTransform(a: 0, b: -1, c: 0.5, d: 0, tx: 0.25, ty: 1)
                let correction = ScanCorrection(warmth: 4, tint: -2, saturation: 5)
                let adjusted = FilmEffects(correction: correction)
                let corrected = try PreviewPhoto(source: source, viewToSensor: .identity, compensation: ev,
                                                 simulationKey: key, effects: adjusted).render()
                let live = FilmRenderer.render(source, key: key, compensation: ev, effects: adjusted)!
                precondition(bytes(live) == bytes(corrected) && bytes(live) != bytes(preview))
                let effects = FilmEffects(grain: true, halation: true, correction: correction)
                let frozen = FilmRenderer.render(source, key: key, compensation: ev,
                                                 effects: effects.framed(source, crop: crop))!
                let expected = try PreviewPhoto(source: frozen, viewToSensor: crop, compensation: 0).render()
                let saved = try PreviewPhoto(source: source, viewToSensor: crop, compensation: ev,
                                             simulationKey: key, effects: effects).render()
                precondition(bytes(saved) == bytes(expected), "Spatial effects must precede crop and rotation")
            }
        }
        precondition(results.count == installed.count * 3)
        print("LocalFilmTests passed (\(installed.count) profiles, \(results.count) renders)")
    }
}
