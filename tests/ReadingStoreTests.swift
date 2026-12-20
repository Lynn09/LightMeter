import Foundation
import CoreGraphics

@main enum ReadingStoreTests {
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
        let new = record(2)
        var invalid = new
        invalid.filmCorrection = .nan
        do {
            try await store.save(invalid, photo: photo)
            fatalError("Cannot commit invalid metadata")
        } catch is EncodingError {}
        let afterFailure = try await store.load()
        precondition(afterFailure.count == 1 && !fm.fileExists(atPath: root.appendingPathComponent(new.id.uuidString).path))
        let saved = try await store.save(new, photo: photo)
        precondition(saved.hasPhoto == true)
        let full = try await store.image(new.id)
        precondition(full?.width == 512 && full?.height == 384)
        try fm.removeItem(at: root.appendingPathComponent(new.id.uuidString).appendingPathComponent("thumb.jpg"))
        let thumb = try await store.image(new.id, thumbnail: true)
        precondition(thumb?.width == 256 && thumb?.height == 192)
        try await store.updateLabels(new.id, rollName: " Trip ", frameLabel: "12A")
        var bulb = new
        bulb.ndStops = 6
        bulb.simulationKey = "kodak_portra_400"
        try await store.save(bulb)
        let updated = try await store.load()
        precondition(updated[0].simulationKey == nil)
        precondition(updated.count == 2 && updated[0].id == new.id && updated[0].hasPhoto == true)
        precondition(updated[0].ndStops == 6 && updated[0].rollName == "Trip" && updated[0].frameLabel == "12A")
        try await store.updateLabels(legacy.id, rollName: " ", frameLabel: nil)
        let jpeg = try Data(contentsOf: root.appendingPathComponent(new.id.uuidString + "/photo.jpg"))
        do {
            _ = try await store.importScan(new.id, data: Data([1,2,3]))
            fatalError("Corrupt scan accepted")
        } catch is CocoaError {}
        let first = try await store.importScan(new.id, data: jpeg)
        let second = try await store.importScan(new.id, data: jpeg)
        let third = try await store.importScan(legacy.id, data: jpeg)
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
        let scans = try await reopened.scans(new.id)
        precondition(scans.count == 2 && scans.first(where: { $0.id == second.id })?.alignment == adjustment)
        precondition(scans.first(where: { $0.id == first.id })?.alignment == .init())
        let other = try await reopened.scans(legacy.id)
        precondition(other == [third])
        try await reopened.removeScan(new.id, scan: first.id)
        let remaining = try await reopened.scans(new.id)
        let retained = try await reopened.scanImage(new.id, scan: second.id)
        precondition(remaining.count == 1 && retained.width == 512)
        try await reopened.delete(legacy.id)
        do {
            _ = try await reopened.importScan(legacy.id, data: jpeg)
            fatalError("Deleted reading recreated")
        } catch is CocoaError {}
        try await reopened.delete(new.id)
        try await reopened.delete(new.id)
        let deleted = try await ReadingStore(directory: root, defaults: defaults).load()
        precondition(deleted.isEmpty)
        let backup = try JSONDecoder().decode([FrameRecord].self, from: defaults.data(forKey: "meter.records")!)
        precondition(backup.isEmpty && !fm.fileExists(atPath: root.appendingPathComponent(new.id.uuidString).path))
        print("ReadingStoreTests passed")
    }
}
