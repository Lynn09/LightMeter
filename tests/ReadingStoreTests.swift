import Foundation
import CoreGraphics
import ImageIO

@main enum ReadingStoreTests {
    // White left half becomes the top half with EXIF orientation 6.
    private static func fixture(_ type: String, orientation: Int = 1) -> Data? {
        let context = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 128, height: 64))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, context.makeImage()!,
                                   [kCGImagePropertyOrientation: orientation] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    private static func verifyScans(_ store: ReadingStore, owner: UUID, other: UUID) async throws {
        let png = try await store.importScan(owner, data: fixture("public.png")!)
        let rotated = try await store.importScan(other, data: fixture("public.jpeg", orientation: 6)!)
        let landscape = try await store.scanImage(owner, scan: png.id)
        precondition(landscape.width == 128 && landscape.height == 64)
        do {
            try await store.removeScan(owner, scan: rotated.id)
            fatalError("Removed scan through another record")
        } catch is CocoaError {}
        try await store.removeScan(owner, scan: png.id)
        let portrait = try await store.scanImage(other, scan: rotated.id)
        precondition(portrait.width == 64 && portrait.height == 128)
        let gray = CGContext(data: nil, width: 64, height: 128, bitsPerComponent: 8,
                             bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        gray.draw(portrait, in: CGRect(x: 0, y: 0, width: 64, height: 128))
        let pixels = gray.data!.assumingMemoryBound(to: UInt8.self)
        precondition(pixels[32 * 64 + 32] > 220 && pixels[96 * 64 + 32] < 35)
        try await store.removeScan(other, scan: rotated.id)

        if let data = fixture("public.heic") {
            let heic = try await store.importScan(owner, data: data)
            let image = try await store.scanImage(owner, scan: heic.id)
            precondition(image.width == 128 && image.height == 64)
            try await store.removeScan(owner, scan: heic.id)
            print("HEIC scan import passed")
        } else {
            print("HEIC fixture skipped: platform encoder unavailable")
        }
    }

    static func main() async throws {
        let fm = FileManager.default
        let suite = UUID().uuidString
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            try? fm.removeItem(at: root)
            defaults.removePersistentDomain(forName: suite)
        }
        func record(_ date: Double) -> FrameRecord {
            FrameRecord(id: UUID(), date: Date(timeIntervalSince1970: date), roll: nil, number: nil,
                        film: "Provia", ei: 100, focalLength: 50, aperture: 8, shutter: 0.008,
                        ev: 13, adjustment: 0, distance: nil)
        }
        var legacy = record(1)
        legacy.roll = 7
        legacy.number = 12
        legacy.ndStops = 3
        let legacyData = try JSONEncoder().encode([legacy, legacy])
        defaults.set(legacyData, forKey: "meter.records")
        let store = ReadingStore(directory: root, defaults: defaults)
        let migrated = try await store.load()
        precondition(migrated.count == 1 && migrated[0].roll == 7 && migrated[0].number == 12)
        precondition(migrated[0].ndStops == 3 && migrated[0].hasPhoto == false)
        let source = CGContext(data: nil, width: 512, height: 384, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        let photo = PreviewPhoto(source: source, viewToSensor: .identity, compensation: 0)
        var new = record(2)
        new.presentationTime = 20
        new.hdRequested = true
        var invalid = new
        invalid.filmCorrection = .nan
        do {
            try await store.save(invalid, photo: photo)
            fatalError("Cannot commit invalid metadata")
        } catch is EncodingError {}
        let afterFailure = try await store.load()
        precondition(afterFailure.count == 1 && !fm.fileExists(atPath: root.appendingPathComponent(new.id.uuidString).path))
        let saved = try await store.save(new, photo: photo)
        let originalJPEG = try Data(contentsOf: root.appendingPathComponent(new.id.uuidString + "/photo.jpg"))
        precondition(saved.hasPhoto == true)
        let full = try await store.image(new.id)
        precondition(full?.width == 512 && full?.height == 384)
        try fm.removeItem(at: root.appendingPathComponent(new.id.uuidString).appendingPathComponent("thumb.jpg"))
        let thumb = try await store.image(new.id, thumbnail: true)
        precondition(thumb?.width == 256 && thumb?.height == 192)
        try await store.updateLabels(new.id, rollName: " Trip ", frameLabel: "12A")
        let hd = CGContext(data: nil, width: 1024, height: 768, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpaceCreateDeviceRGB(),
                           bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        do {
            try await store.attachHD(new.id, image: hd, presentationTime: .nan)
            fatalError("Invalid photo timing accepted")
        } catch is CocoaError {}
        do {
            try await store.attachHD(legacy.id, image: hd, presentationTime: 21)
            fatalError("HD attached to a reading without a metering photo")
        } catch is CocoaError {}
        let fallback = try await store.load()
        precondition(fallback[0].hdPhoto == nil && fallback[0].hdRequested == true)
        try await store.attachHD(new.id, image: hd, presentationTime: 20.125)
        do {
            try await store.attachHD(new.id, image: source, presentationTime: 24)
            fatalError("Duplicate HD capture replaced the first")
        } catch let error as CocoaError { precondition(error.code == .fileWriteFileExists) }
        var bulb = new
        bulb.hdRequested = nil
        bulb.presentationTime = nil
        bulb.ndStops = 6
        bulb.simulationKey = "kodak_portra_400"
        try await store.save(bulb)
        try await store.save(bulb)
        let updated = try await store.load()
        precondition(updated[0].simulationKey == nil)
        precondition(updated[0].hdRequested == true && updated[0].presentationTime == 20)
        precondition(updated[0].hdPhoto?.deltaSeconds == 0.125 && updated[0].hdPhoto?.presentationTime == 20.125)
        precondition(updated.count == 2 && updated[0].id == new.id && updated[0].hasPhoto == true)
        precondition(updated[0].ndStops == 6 && updated[0].rollName == "Trip" && updated[0].frameLabel == "12A")
        try await store.updateLabels(legacy.id, rollName: " ", frameLabel: nil)
        let jpeg = try Data(contentsOf: root.appendingPathComponent(new.id.uuidString + "/photo.jpg"))
        precondition(jpeg == originalJPEG)
        do {
            _ = try await store.importScan(new.id, data: Data([1,2,3]))
            fatalError("Corrupt scan accepted")
        } catch is CocoaError {}
        let first = try await store.importScan(new.id, data: jpeg)
        let second = try await store.importScan(new.id, data: jpeg)
        let third = try await store.importScan(legacy.id, data: jpeg)
        let orphan = root.appendingPathComponent(legacy.id.uuidString + "/thumb.jpg")
        try jpeg.write(to: orphan)
        let before = try await store.storageUsage()
        let hdJPEG = try Data(contentsOf: root.appendingPathComponent(new.id.uuidString + "/hd/hd.jpg"))
        precondition(before.photoCount == 2 && before.photoBytes == jpeg.count + hdJPEG.count)
        precondition(before.scanCount == 3 && before.scanBytes == first.bytes + second.bytes + third.bytes)
        precondition(before.cacheBytes > 0 && before.otherBytes > jpeg.count)
        try await store.clearThumbnailCache()
        try await store.clearThumbnailCache()
        let after = try await store.storageUsage()
        precondition(after.cacheBytes == 0 && after.otherBytes == before.otherBytes)
        precondition(after.photoBytes == before.photoBytes && after.scanBytes == before.scanBytes)
        precondition(fm.fileExists(atPath: orphan.path))
        let rebuilt = try await store.image(new.id, thumbnail: true)
        let regenerated = try await store.storageUsage()
        precondition(rebuilt?.width == 256 && regenerated.cacheBytes > 0)
        let adjustment = FilmScan.Alignment(x: 0.12, y: -0.18, scale: 1.35)
        try await store.align(new.id, scan: second.id, to: adjustment)
        try await store.save(bulb)
        let interrupted = root.appendingPathComponent(".pending-interrupted")
        try fm.createDirectory(at: interrupted, withIntermediateDirectories: false)
        try fm.removeItem(at: root.appendingPathComponent(".legacy-imported-v1"))
        let reopened = ReadingStore(directory: root, defaults: defaults)
        let recovered = try await reopened.load()
        precondition(recovered.count == 2 && recovered[1].roll == nil && recovered[1].rollName == nil)
        precondition(!fm.fileExists(atPath: interrupted.path))
        let retainedHD = try await reopened.hdImage(new.id)
        precondition(retainedHD?.width == 1024 && retainedHD?.height == 768)
        precondition(recovered[0].hdPhoto?.width == 1024 && recovered[0].hdPhoto?.height == 768)
        let scans = try await reopened.scans(new.id)
        precondition(scans.count == 2 && scans.first(where: { $0.id == second.id })?.alignment == adjustment)
        precondition(scans.first(where: { $0.id == first.id })?.alignment == .init())
        let other = try await reopened.scans(legacy.id)
        precondition(other == [third])
        try await reopened.removeScan(new.id, scan: first.id)
        let remaining = try await reopened.scans(new.id)
        let retained = try await reopened.scanImage(new.id, scan: second.id)
        precondition(remaining.count == 1 && retained.width == 512)
        try await verifyScans(reopened, owner: new.id, other: legacy.id)
        let currentScans = try await reopened.scans(new.id)
        let legacyScans = try await reopened.scans(legacy.id)
        precondition(currentScans == remaining && legacyScans == other)
        try await reopened.delete(legacy.id)
        do {
            _ = try await reopened.importScan(legacy.id, data: jpeg)
            fatalError("Deleted reading recreated")
        } catch is CocoaError {}
        try Data([0, 1]).write(to: root.appendingPathComponent(new.id.uuidString + "/hd/info.json"))
        let damaged = try await reopened.load()
        let preserved = try await reopened.image(new.id)
        precondition(damaged.count == 1 && damaged[0].hdPhoto == nil && preserved?.width == 512)
        try await reopened.delete(new.id)
        try await reopened.delete(new.id)
        let removedHD = try await reopened.hdImage(new.id)
        precondition(removedHD == nil)
        do {
            try await reopened.attachHD(new.id, image: hd, presentationTime: 21)
            fatalError("Late photo callback recreated a deleted reading")
        } catch is CocoaError {}
        let deleted = try await ReadingStore(directory: root, defaults: defaults).load()
        precondition(deleted.isEmpty)
        let empty = try await reopened.storageUsage()
        precondition(empty.photoCount == 0 && empty.scanCount == 0 && empty.cacheBytes == 0)
        precondition(empty.otherBytes == 0 && empty.photoBytes == 0 && empty.scanBytes == 0)
        let backup = try JSONDecoder().decode([FrameRecord].self, from: defaults.data(forKey: "meter.records")!)
        precondition(backup.isEmpty && !fm.fileExists(atPath: root.appendingPathComponent(new.id.uuidString).path))
        print("ReadingStoreTests passed")
    }
}
