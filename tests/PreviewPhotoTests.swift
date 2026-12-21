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
        func red(_ m: CGAffineTransform, _ ev: Double = 0, key: String? = nil) throws -> [Int] {
            let image = try PreviewPhoto(source: source, viewToSensor: m, compensation: ev, simulationKey: key).render()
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
        let base = PreviewPhoto(source: source, viewToSensor: portrait, compensation: 0)
        precondition(base.highResolutionSource(source) == nil, "No upscaled video frame")
        let high = CGContext(data: nil, width: 12, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        high.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        high.fill(CGRect(x: 0, y: 0, width: 12, height: 10))
        high.interpolationQuality = .none
        high.draw(source, in: CGRect(x: 0, y: 1, width: 12, height: 8))
        let hd = try base.highResolutionSource(high.makeImage()!)!.render()
        precondition(hd.width == 8 && hd.height == 6)
        let hdData = hd.dataProvider!.data! as Data
        for y in 0..<hd.height {
            for x in 0..<hd.width {
                let value = Int(hdData[y * hd.bytesPerRow + 4 * x])
                precondition(value == actual[y / 2 * 4 + x / 2], "HD crop and rotation must match the viewfinder")
            }
        }
        let original = try red(.identity)
        precondition(original == (1...24).map { $0 * 10 })
        let darker = try red(.identity, -1)
        precondition(abs(darker.last! - 120) <= 1)
        #if FILM_RENDERER_TEST
        let dir = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("LocalLUT")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var cube = [Float]()
        for b in 0...32 {
            for g in 0...32 {
                for r in 0...32 {
                    cube.append(contentsOf: [Float(r)/32, Float(g)/32, Float(b)/32, 1])
                }
            }
        }
        let key = "kodak_portra_400"
        try cube.withUnsafeBytes { Data($0) }.write(to: dir.appendingPathComponent(key + ".bin"))
        cube[0] = .nan
        try cube.withUnsafeBytes { Data($0) }.write(to: dir.appendingPathComponent("fujifilm_velvia_100.bin"))
        precondition(FilmRenderer.available(key))
        precondition(!FilmRenderer.available("fujifilm_velvia_100"))
        precondition(!FilmRenderer.available("../kodak_portra_400"))
        precondition(FilmRenderer.render(source, key: key, compensation: .infinity) == nil)
        let invalid = try? red(.identity, key: "fujifilm_velvia_100")
        precondition(invalid == nil)
        let rendered = try red(portrait, key: key)
        precondition(rendered.count == actual.count && zip(rendered, actual).allSatisfy { abs($0 - $1) <= 1 })
        let under = try red(.identity, -1, key: key)
        let over = try red(.identity, 1, key: key)
        precondition(abs(under[11] - 86) <= 1 && abs(over[11] - 165) <= 1)
        precondition(over.last == 255)
        let canvas = CGContext(data: nil, width: 256, height: 128, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        canvas.setFillColor(gray: 0.5, alpha: 1)
        canvas.fill(CGRect(x: 0, y: 0, width: 256, height: 128))
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(CGRect(x: 128, y: 0, width: 128, height: 128))
        let chart = canvas.makeImage()!
        func row(_ effects: FilmEffects) -> [UInt8] {
            let frame = FilmRenderer.render(chart, key: key, compensation: 0, effects: effects)!
            precondition(frame.width == chart.width && frame.height == chart.height)
            let data = frame.dataProvider!.data! as Data
            let start = 64 * frame.bytesPerRow
            return Array(data[start..<(start + 256 * 4)])
        }
        let plain = row(FilmEffects())
        let warm = row(FilmEffects(correction: ScanCorrection(warmth: 10)))
        precondition(warm[0] > plain[0] && warm[2] < plain[2])
        let tint = row(FilmEffects(correction: ScanCorrection(tint: 10)))
        precondition(tint[0] > plain[0] && tint[1] < plain[1])
        precondition(row(FilmEffects(correction: ScanCorrection(version: 2, warmth: 10))) == plain)
        let grain = FilmEffects(grain: true, framePixels: 1800)
        let textured = row(grain)
        precondition(textured == row(grain) && textured != plain)
        precondition(textured != row(FilmEffects(grain: true, longEdgeMM: 70, framePixels: 1800)))
        precondition(textured.prefix(512).min()! < plain[0] && textured[512...] == plain[512...])
        let halo = row(FilmEffects(halation: true, framePixels: 1800))
        precondition(halo[0] == plain[0] && halo[508] > plain[508] && halo[508] > halo[509])
        precondition(halo[480] > row(FilmEffects(halation: true, longEdgeMM: 70, framePixels: 1800))[480])
        let both = FilmEffects(grain: true, halation: true, framePixels: 1800)
        precondition(row(both) == row(both) && row(both) != textured && row(both) != halo)
        #endif
        print("PreviewPhotoTests passed")
    }
}
