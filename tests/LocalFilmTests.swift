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
        for key in ["kodak_portra_400", "fujifilm_velvia_100"] {
            precondition(FilmRenderer.available(key), "Missing local table: \\(key)")
            for ev in [-1.0, 0, 1] {
                let preview = FilmRenderer.render(source, key: key, compensation: ev)!
                let photo = try PreviewPhoto(source: source, viewToSensor: .identity,
                                             compensation: ev, simulationKey: key).render()
                precondition(bytes(preview) == bytes(photo))
                results.insert(bytes(photo))
            }
        }
        precondition(results.count == 6)
        print("LocalFilmTests passed")
    }
}
