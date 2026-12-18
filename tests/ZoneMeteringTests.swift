import Foundation
import CoreVideo
import CoreGraphics

@main
enum ZoneMeteringTests {
    static func main() {
        var storage: CVPixelBuffer?
        CVPixelBufferCreate(nil, 75, 45, kCVPixelFormatType_32BGRA, nil, &storage)
        let buffer = storage!
        CVPixelBufferLockBaseAddress(buffer, [])
        let bytes = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let levels: [UInt8] = [0, 30, 60, 85, 118, 162, 190, 220, 255]
        for y in 0..<45 {
            for x in 0..<75 {
                let level = (15..<60).contains(x) ? levels[y / 15 * 3 + (x - 15) / 15] : 255
                let index = y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
                for c in 0..<3 { bytes[index + c] = level }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        func measure(_ transform: CGAffineTransform) -> ZoneMeteringReading? {
            ZoneMeteringReading.measure(buffer, viewToSensor: transform, cameraEV: 10,
                                        calibration: 0.5, cameraID: "wide", isStable: true, time: 3)
        }
        let frame = measure(CGAffineTransform(a: 0.6, b: 0, c: 0, d: 1, tx: 0.2, ty: 0))!
        precondition(frame.cells.count == 9 && frame.isStable)
        precondition(abs(frame.ev100 - frame.rawEV100 - 0.5) < 0.0001)
        precondition(abs(frame.cells.reduce(0) { $0 + $1.relativeEV }) < 0.0001)
        precondition(abs(frame.cells[4].ev100 - 10.5) < 0.02)
        precondition(abs(frame.cells[5].ev100 - frame.cells[4].ev100 - 1) < 0.03)
        precondition(frame.cells.filter(\.isClipped).count == 2)
        let portrait = measure(CGAffineTransform(a: 0, b: -1, c: 0.6, d: 0, tx: 0.2, ty: 1))!
        for (i, j) in [6, 3, 0, 7, 4, 1, 8, 5, 2].enumerated() {
            precondition(abs(frame.cells[j].ev100 - portrait.cells[i].ev100) < 0.0001)
        }
        precondition(measure(CGAffineTransform(scaleX: 0, y: 1)) == nil)
        precondition(measure(CGAffineTransform(translationX: -0.5, y: 0)) == nil)
        for n in 2...6 {
            let grid = ZoneMeteringReading.measure(buffer, viewToSensor: .identity, cameraEV: 10,
                calibration: 0, cameraID: "wide", isStable: true, time: 0, divisions: n)
            if (3...5).contains(n) {
                precondition(grid?.cells.count == n*n)
                precondition(abs(grid!.cells.reduce(0) { $0 + $1.relativeEV }) < 0.0001)
            } else { precondition(grid == nil) }
        }
        let crop = CGAffineTransform(a: 0, b: -1, c: 0.6, d: 0, tx: 0.2, ty: 1)
        let frozen = ZoneFrame(reading: portrait, buffer: buffer, viewToSensor: crop)
        let image = frozen.snapshot()!
        let overlay = frozen.overlay(PreviewAssist(mode: .warnings, compensation: 0))!
        for source in [image, overlay] {
            let transform = frozen.transform(image: source, size: CGSize(width: 300, height: 400))
            let corner = CGPoint(x: CGFloat(source.width) * 0.2, y: CGFloat(source.height)).applying(transform)
            precondition(abs(corner.x) < 0.001 && abs(corner.y) < 0.001)
        }
        precondition(frozen.reading == portrait)
        print("ZoneMeteringTests passed")
    }
}
