import Foundation
import CoreVideo

@main
enum PreviewAssistTests {
    static func main() {
        let warnings = PreviewAssist(mode: .warnings, compensation: 0)
        precondition(warnings.pixel(luma: 128, x: 0, y: 0) == 0)
        precondition(warnings.pixel(luma: 242, x: 0, y: 0) == 0)
        precondition(warnings.pixel(luma: 243, x: 0, y: 0) != 0)
        precondition(warnings.pixel(luma: 255, x: 0, y: 0) != warnings.pixel(luma: 255, x: 5, y: 0))
        precondition(warnings.pixel(luma: 12, x: 0, y: 0) != 0)
        precondition(warnings.pixel(luma: 13, x: 0, y: 0) == 0)
        let brighter = PreviewAssist(mode: .warnings, compensation: 1)
        precondition(brighter.pixel(luma: 235, x: 0, y: 0) != 0)
        let darker = PreviewAssist(mode: .warnings, compensation: -1)
        precondition(darker.pixel(luma: 20, x: 0, y: 0) != 0)
        let colors = PreviewAssist(mode: .falseColor, compensation: 0)
        let palette = Set((0...255).map { colors.pixel(luma: $0, x: 0, y: 0) })
        precondition(palette.count == 7 && !palette.contains(0))
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 17, 9, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = buffer!
        CVPixelBufferLockBaseAddress(frame, [])
        let bytes = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        for row in 0..<9 {
            memset(bytes + row * CVPixelBufferGetBytesPerRow(frame), row == 8 ? 0 : 128, 17 * 4)
        }
        CVPixelBufferUnlockBaseAddress(frame, [])
        let image = warnings.render(frame)!
        let storage = image.dataProvider!.data!
        let data = CFDataGetBytePtr(storage)!
        precondition(image.width == 17 && image.height == 9)
        precondition(data[3] == 0 && data[image.bytesPerRow * 8 + 3] > 0)
        withExtendedLifetime(storage) {}
        print("PreviewAssistTests passed")
    }
}
