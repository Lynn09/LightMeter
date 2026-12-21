import Foundation
import CoreGraphics
import CoreVideo

/// Display-referred luma from the processed preview, not scene EV or film density.
struct PreviewAssist: Equatable, Sendable {
    enum Mode: String, CaseIterable, Sendable {
        case off = "关闭"
        case warnings = "高光斑马纹与暗部"
        case falseColor = "假色分区"

        var displayName: String { NSLocalizedString(rawValue, comment: "") }
    }

    // RGBA, from deepest shadows to brightest highlights.
    static let palette: [UInt32] = [
        0x4936A8FF, 0x2569D9FF, 0x21BAD1FF, 0x56C884FF,
        0xF4D648FF, 0xFF872AFF, 0xEF334CFF
    ]
    static let thresholds = [13, 51, 102, 153, 204, 243]
    let mode: Mode
    let compensation: Double
    private let bands: [Int]

    init(mode: Mode, compensation: Double) {
        self.mode = mode
        self.compensation = compensation
        let opacity = ExposureCalculator.previewOverlayOpacity(stops: compensation)
        let bias = compensation > 0 ? 255 * opacity : 0
        bands = (0...255).map { value in
            let level = Int((Double(value) * (1 - opacity) + bias).rounded())
            return Self.thresholds.firstIndex(where: { level < $0 }) ?? Self.thresholds.count
        }
    }

    func pixel(luma: Int, x: Int, y: Int) -> UInt32 {
        let band = bands[luma]
        switch mode {
        case .off: return 0
        case .falseColor: return Self.palette[band]
        case .warnings:
            if band == 0 { return 0x287AF0B0 }
            if band == Self.thresholds.count { return (x + y) % 10 < 5 ? 0xFFAD00EB : 0x00000080 }
            return 0
        }
    }

    func render(_ frame: CVPixelBuffer) -> CGImage? {
        guard mode != .off, CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return nil }
        let width = CVPixelBufferGetWidth(frame)
        let height = CVPixelBufferGetHeight(frame)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        let step = max(1, (max(width, height) + 479) / 480)
        let columns = width / step
        let rows = height / step
        guard columns > 0, rows > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: columns * rows)
        for y in 0..<rows {
            let row = base.advanced(by: (y * step + step / 2) * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<columns {
                let i = (x * step + step / 2) * 4
                let luma = (54 * Int(row[i + 2]) + 183 * Int(row[i + 1]) + 19 * Int(row[i]) + 128) >> 8
                pixels[y * columns + x] = pixel(luma: luma, x: x, y: y).bigEndian
            }
        }
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: columns * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
