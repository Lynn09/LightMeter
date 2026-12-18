import Foundation
import CoreGraphics

@main enum PreviewPhotoTests {
    static func main() throws {
        let pixels: [UInt8] = (1...24).flatMap { [UInt8($0 * 10), 0, 0, 255] }
        let source = CGImage(width: 6, height: 4, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 24,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                             provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                             shouldInterpolate: false, intent: .defaultIntent)!
        func red(_ m: CGAffineTransform, _ ev: Double = 0) throws -> [Int] {
            let image = try PreviewPhoto(source: source, viewToSensor: m, compensation: ev).render()
            let data = image.dataProvider!.data! as Data
            var result: [Int] = []
            for y in 0..<image.height {
                for x in 0..<image.width { result.append(Int(data[y * image.bytesPerRow + x * 4])) }
            }
            return result
        }
        let portrait = CGAffineTransform(a: 0, b: -1, c: 0.5, d: 0, tx: 1.0/6, ty: 1)
        let actual = try red(portrait)
        precondition(actual == [200,140,80,20,210,150,90,30,220,160,100,40], "Wrong portrait crop: \(actual)")
        let original = try red(.identity)
        precondition(original == (1...24).map { $0 * 10 })
        let darker = try red(.identity, -1)
        precondition(abs(darker.last! - 120) <= 1)
        print("PreviewPhotoTests passed")
    }
}
