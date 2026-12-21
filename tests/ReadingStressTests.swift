import Foundation
import CoreGraphics

@main enum ReadingStressTests {
    private static let count = 100

    // Eight wide black/white bars encode the frame number even after JPEG and downsampling.
    private static func photo(_ index: Int, scale: Int = 1) -> PreviewPhoto {
        let context = CGContext(data: nil, width: 1920 * scale, height: 1080 * scale, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for bit in 0..<8 {
            context.setFillColor(gray: index & (1 << bit) == 0 ? 0 : 1, alpha: 1)
            context.fill(CGRect(x: bit * 240 * scale, y: 0, width: 240 * scale, height: 1080 * scale))
        }
        return PreviewPhoto(source: context.makeImage()!, viewToSensor: .identity, compensation: 0)
    }

    private static func verify(_ image: CGImage, index: Int, thumbnail: Bool, scale: Int = 1) {
        precondition(image.width == (thumbnail ? 256 : 1920 * scale) && image.height == (thumbnail ? 144 : 1080 * scale))
        let context = CGContext(data: nil, width: 8, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: 8, height: 1))
        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        var number = 0
        for bit in 0..<8 where pixels[bit] > 127 { number |= 1 << bit }
        precondition(number == index, "Expected frame \(index), got \(number), thumbnail=\(thumbnail)")
    }

    static func main() async throws {
        let work = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        precondition(work.lastPathComponent.hasPrefix("LightMeter-reading-stress."))
        let suite = "LightMeterStress." + work.lastPathComponent
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReadingStore(directory: work.appendingPathComponent("records"), defaults: defaults)
        let manifest = work.appendingPathComponent("ids.json")
        let start = ProcessInfo.processInfo.systemUptime
        let phase = CommandLine.arguments[1]
        switch phase {
        case "save":
            var ids: [UUID] = []
            var durations: [Double] = []
            var attachments: [Double] = []
            let replacement = photo(255)
            for i in 0..<count {
                let record = FrameRecord(id: UUID(), date: Date(timeIntervalSince1970: Double(i)),
                                         roll: nil, number: nil, film: "Stress", ei: 100, focalLength: 50,
                                         aperture: 8, shutter: 0.008, ev: 13, adjustment: 0, distance: nil,
                                         hdRequested: true, presentationTime: Double(i))
                let input = photo(i)
                let before = ProcessInfo.processInfo.systemUptime
                try await store.save(record, photo: input)
                durations.append(ProcessInfo.processInfo.systemUptime - before)
                let hd = photo(255 - i, scale: 2)
                let capture = ProcessInfo.processInfo.systemUptime
                try await store.attachHD(record.id, image: hd.source, presentationTime: Double(i) + 0.125)
                attachments.append(ProcessInfo.processInfo.systemUptime - capture)
                ids.append(record.id)
                // A repeated ID must not replace the first image with a later camera frame.
                try await store.save(record, photo: replacement)
            }
            try JSONEncoder().encode(ids).write(to: manifest)
            durations.sort()
            attachments.sort()
            print(String(format: "100 HD attachments at 3840x2160: median %.1f ms, P95 %.1f ms",
                         500 * (attachments[49] + attachments[50]), 1000 * attachments[94]))
            print(String(format: "100 initial saves at 1920x1080: median %.1f ms, P95 %.1f ms",
                         500 * (durations[49] + durations[50]), 1000 * durations[94]))
        case "verify":
            let records = try await store.load()
            let ids = try JSONDecoder().decode([UUID].self, from: Data(contentsOf: manifest))
            precondition(records.count == count && records.map(\.id).elementsEqual(ids.reversed()))
            for (i, id) in ids.enumerated() {
                for thumbnail in [false, true] {
                    guard let image = try await store.image(id, thumbnail: thumbnail) else {
                        fatalError("Missing frame \(i), thumbnail=\(thumbnail)")
                    }
                    verify(image, index: i, thumbnail: thumbnail)
                }
                guard let hd = try await store.hdImage(id) else { fatalError("Missing HD") }
                verify(hd, index: 255 - i, thumbnail: false, scale: 2)
                precondition(records[count - i - 1].hdPhoto?.deltaSeconds == 0.125)
                try await store.delete(id)
            }
        case "empty":
            let records = try await store.load()
            let usage = try await store.storageUsage()
            precondition(records.isEmpty && usage.photoCount == 0 && usage.photoBytes == 0 &&
                         usage.cacheBytes == 0 && usage.otherBytes == 0)
        default:
            fatalError("Unknown stress phase")
        }
        print(String(format: "ReadingStressTests \(phase) passed in %.3f s", ProcessInfo.processInfo.systemUptime - start))
    }
}
