import Foundation
import CoreGraphics
import CoreVideo

/// Simultaneous estimates from a processed preview. Tone mapping and clipping
/// limit accuracy, and device exposure metadata can lag the frame during AE changes.
struct ZoneMeteringReading: Equatable, Sendable {
    struct Cell: Equatable, Sendable {
        let ev100: Double
        let relativeEV: Double
        let isClipped: Bool
    }

    let cells: [Cell] // Row-major in viewfinder coordinates.
    let rawEV100: Double
    let ev100: Double
    let cameraID: String
    let isStable: Bool
    let time: TimeInterval

    // Approximate inverse sRGB transfer. The same lookup is shared by all frames.
    private static let linear: [Double] = (0...255).map {
        let v = Double($0) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    static func measure(_ buffer: CVPixelBuffer, viewToSensor: CGAffineTransform,
                        cameraEV: Double, calibration: Double, cameraID: String,
                        isStable: Bool, time: TimeInterval, divisions: Int = 3) -> Self? {
        guard (3...5).contains(divisions), cameraEV.isFinite, calibration.isFinite, time.isFinite,
              viewToSensor.a * viewToSensor.d != viewToSensor.b * viewToSensor.c,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CGFloat(CVPixelBufferGetWidth(buffer))
        let height = CGFloat(CVPixelBufferGetHeight(buffer))
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var offsets: [(ev: Double, clipped: Bool)] = []
        // Equal-area stratified samples keep the workload independent of camera resolution.
        let side = (48 + divisions - 1) / divisions
        for cell in 0..<(divisions * divisions) {
            var total = 0.0
            var clipped = 0
            for y in 0..<side {
                for x in 0..<side {
                    let u = (CGFloat(cell % divisions * side + x) + 0.5) / CGFloat(divisions * side)
                    let v = (CGFloat(cell / divisions * side + y) + 0.5) / CGFloat(divisions * side)
                    let p = CGPoint(x: u, y: v).applying(viewToSensor)
                    guard p.x >= 0, p.y >= 0, p.x < 1, p.y < 1 else { return nil }
                    let address = Int(p.y * height) * stride + Int(p.x * width) * 4
                    let rgb = base.advanced(by: address).assumingMemoryBound(to: UInt8.self)
                    let light = 0.2126 * linear[Int(rgb[2])] + 0.7152 * linear[Int(rgb[1])] + 0.0722 * linear[Int(rgb[0])]
                    total += light
                    if light <= linear[3] || light >= linear[252] { clipped += 1 }
                }
            }
            let count = side * side
            let luminance = max(linear[3], total / Double(count))
            offsets.append((log2(luminance / 0.18), clipped * 10 >= count))
        }
        let mean = offsets.reduce(0) { $0 + $1.ev } / Double(offsets.count)
        let cells = offsets.map {
            Cell(ev100: cameraEV + calibration + $0.ev, relativeEV: $0.ev - mean, isClipped: $0.clipped)
        }
        return Self(cells: cells, rawEV100: cameraEV + mean, ev100: cameraEV + mean + calibration,
                    cameraID: cameraID, isStable: isStable, time: time)
    }
}

import VideoToolbox

/// Capture PTS and wall clock are different clocks. Age is measured only against delivery uptime.
struct FrameTiming: Sendable {
    let presentationTime: TimeInterval?
    let capturedAt: Date
    let deliveredAt: TimeInterval
    let sessionGeneration: Int

    init(presentationTime: TimeInterval?, deliveredAt: TimeInterval,
         sessionGeneration: Int, capturedAt: Date = Date()) {
        self.presentationTime = presentationTime.flatMap { $0.isFinite ? $0 : nil }
        self.capturedAt = capturedAt
        self.deliveredAt = deliveredAt
        self.sessionGeneration = sessionGeneration
    }

    func isCurrent(generation: Int, now: TimeInterval, maxAge: TimeInterval) -> Bool {
        generation == sessionGeneration && now >= deliveredAt && now - deliveredAt <= maxAge
    }
}

/// Retain one immutable camera sample with its original crop, never a stream of frames.
final class ZoneFrame: @unchecked Sendable {
    let reading: ZoneMeteringReading
    let viewToSensor: CGAffineTransform
    let timing: FrameTiming
    var capturedAt: Date { timing.capturedAt }
    var presentationTime: TimeInterval? { timing.presentationTime }
    var sessionGeneration: Int { timing.sessionGeneration }
    private let buffer: CVPixelBuffer

    init(reading: ZoneMeteringReading, buffer: CVPixelBuffer, viewToSensor: CGAffineTransform,
         timing: FrameTiming? = nil) {
        self.timing = timing ?? FrameTiming(presentationTime: nil, deliveredAt: reading.time, sessionGeneration: 0)
        self.reading = reading
        self.buffer = buffer
        self.viewToSensor = viewToSensor
    }

    func snapshot() -> CGImage? {
        var image: CGImage?
        guard VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image) == noErr else { return nil }
        return image
    }

    func overlay(_ settings: PreviewAssist) -> CGImage? {
        settings.render(buffer)
    }

    func transform(image: CGImage, size: CGSize) -> CGAffineTransform {
        CGAffineTransform(scaleX: 1 / CGFloat(image.width), y: 1 / CGFloat(image.height))
            .concatenating(viewToSensor.inverted())
            .concatenating(CGAffineTransform(scaleX: size.width, y: size.height))
    }
}

/// Shared by the viewfinder and scale. Letters identify rows, numbers identify columns.
struct ZoneMap {
    struct Cell: Identifiable {
        let id: Int
        let coordinate: String
        let offset: Double
        let clipped: Bool
        var position: Double { min(10, max(0, 5 + offset)) }
    }

    let cells: [Cell]
    let low: Int?
    let high: Int?
    let selected: Int?

    init(divisions: Int, offsets: [Double], clipped: [Bool], selected: Int?) {
        guard (3...5).contains(divisions), offsets.count == divisions * divisions,
              clipped.count == offsets.count, offsets.allSatisfy(\.isFinite) else {
            cells = []; low = nil; high = nil; self.selected = nil
            return
        }
        let rows = ["A", "B", "C", "D", "E"]
        cells = offsets.indices.map { index in
            Cell(id: index, coordinate: rows[index / divisions] + String(index % divisions + 1),
                 offset: offsets[index], clipped: clipped[index])
        }
        self.selected = selected.flatMap { offsets.indices.contains($0) ? $0 : nil }
        let minimum = offsets.min()!, maximum = offsets.max()!
        // Equal readings at the displayed precision have no meaningful extremes.
        let hasRange = (minimum * 10).rounded() != (maximum * 10).rounded()
        low = hasRange ? offsets.firstIndex(of: minimum) : nil
        high = hasRange ? offsets.firstIndex(of: maximum) : nil
    }

    var markers: [Cell] {
        if let selected { return [cells[selected]] }
        if let low, let high { return [cells[low], cells[high]] }
        return []
    }
}
