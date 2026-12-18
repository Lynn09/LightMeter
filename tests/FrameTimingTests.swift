import Foundation
import CoreVideo
import CoreGraphics

@main
enum FrameTimingTests {
    static func main() {
        let time = Date(timeIntervalSince1970: 12345)
        let timing = FrameTiming(presentationTime: 175, deliveredAt: 10, sessionGeneration: 3, capturedAt: time)
        precondition(timing.isCurrent(generation: 3, now: 10.1, maxAge: 0.3))
        precondition(!timing.isCurrent(generation: 4, now: 10.1, maxAge: 0.3))
        precondition(!timing.isCurrent(generation: 3, now: 10.4, maxAge: 0.3))
        precondition(!timing.isCurrent(generation: 3, now: 9.9, maxAge: 0.3))
        precondition(FrameTiming(presentationTime: .nan, deliveredAt: 10, sessionGeneration: 0).presentationTime == nil)

        var storage: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 32, 32, kCVPixelFormatType_32BGRA, nil, &storage) == kCVReturnSuccess)
        let buffer = storage!
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, 100, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let spot = ZoneMeteringReading(cells: [], rawEV100: 10, ev100: 10.2,
                                        cameraID: "wide", isStable: true, time: 10)
        let zones = ZoneMeteringReading.measure(buffer, viewToSensor: .identity, cameraEV: 10,
                                                calibration: 0.2, cameraID: "wide", isStable: true, time: 10)!
        for reading in [spot, zones] {
            let frame = ZoneFrame(reading: reading, buffer: buffer, viewToSensor: .identity, timing: timing)
            precondition(frame.sessionGeneration == 3 && frame.presentationTime == 175)
            precondition(frame.capturedAt == time && frame.reading == reading)
            precondition(frame.snapshot()?.width == 32)
        }
        print("FrameTimingTests passed")
    }
}
