import Foundation
import CoreGraphics
import ImageIO

/// One writer per library. Each UUID directory is published in a single rename so a
/// crash cannot expose a new metadata file without its corresponding photograph.
actor ReadingStore {
    private let directory: URL
    private let defaults: UserDefaults
    private let files = FileManager.default
    private let legacyKey = "meter.records"
    private var ready = false

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.directory = directory ?? URL.applicationSupportDirectory.appendingPathComponent("Readings")
        self.defaults = defaults
    }

    func load() throws -> [FrameRecord] {
        try prepare()
        let folders = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        return try folders.compactMap { folder -> FrameRecord? in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            return try read(id)
        }.sorted {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
        }
    }

    @discardableResult
    func save(_ record: FrameRecord, photo: PreviewPhoto? = nil) throws -> FrameRecord {
        try prepare()
        let folder = location(record.id)
        guard files.fileExists(atPath: folder.path) else {
            return try insert(record, photo: photo)
        }
        // A repeated request can update exposure parameters, never the stored image or notes.
        let existing = try read(record.id)
        var updated = record
        updated.hasPhoto = existing.hasPhoto
        updated.hdRequested = existing.hdRequested
        updated.hdPhoto = existing.hdPhoto
        updated.presentationTime = existing.presentationTime
        updated.sessionGeneration = existing.sessionGeneration
        updated.simulationKey = existing.simulationKey
        updated.scanCorrection = existing.scanCorrection
        updated.filmGrain = existing.filmGrain
        updated.filmHalation = existing.filmHalation
        updated.rollName = existing.rollName
        updated.frameLabel = existing.frameLabel
        try write(updated, to: folder)
        return updated
    }

    @discardableResult
    func updateLabels(_ id: UUID, rollName: String?, frameLabel: String?) throws -> FrameRecord {
        try prepare()
        var record = try read(id)
        func normalized(_ text: String?) -> String? {
            guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value
        }
        record.rollName = normalized(rollName)
        record.frameLabel = normalized(frameLabel)
        // Explicit edits supersede the old automatically generated roll and frame numbers.
        record.roll = nil
        record.number = nil
        try write(record, to: location(id))
        return record
    }

    func image(_ id: UUID, thumbnail: Bool = false) throws -> CGImage? {
        try prepare()
        let folder = location(id)
        let original = folder.appendingPathComponent("photo.jpg")
        let small = folder.appendingPathComponent("thumb.jpg")
        guard files.fileExists(atPath: original.path) else { return nil }
        if thumbnail, let image = try? decode(small) { return image }
        if !thumbnail { return try decode(original) }
        let rebuilt = try decode(original, reduced: true)
        // The cached thumbnail is expendable, including when the disk is full.
        try? encode(rebuilt, to: small)
        return rebuilt
    }

    // Publish the rendered photo and its timing together. A late capture can never
    // recreate a deleted reading, replace its metering frame or overwrite another HD shot.
    func attachHD(_ id: UUID, image: CGImage, presentationTime: Double) throws {
        try prepare()
        let record = try read(id)
        let folder = location(id)
        guard record.hasPhoto == true, let frameTime = record.presentationTime,
              (presentationTime - frameTime).isFinite,
              files.fileExists(atPath: folder.appendingPathComponent("photo.jpg").path)
        else { throw CocoaError(.fileWriteUnknown) }
        let target = folder.appendingPathComponent("hd")
        guard !files.fileExists(atPath: target.path) else { throw CocoaError(.fileWriteFileExists) }
        let info = HDPhotoInfo(width: image.width, height: image.height, presentationTime: presentationTime,
                               deltaSeconds: presentationTime - frameTime)
        try Task.checkCancellation()
        let stage = temporary()
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        do {
            try encode(image, to: stage.appendingPathComponent("hd.jpg"))
            try JSONEncoder().encode(info).write(to: stage.appendingPathComponent("info.json"))
            try Task.checkCancellation()
            try files.moveItem(at: stage, to: target)
        } catch {
            try? files.removeItem(at: stage)
            throw error
        }
    }

    func hdImage(_ id: UUID) throws -> CGImage? {
        try prepare()
        let url = location(id).appendingPathComponent("hd/hd.jpg")
        guard files.fileExists(atPath: url.path) else { return nil }
        return try decode(url)
    }

    func delete(_ id: UUID) throws {
        try prepare()
        if let data = defaults.data(forKey: legacyKey) {
            let legacy = try JSONDecoder().decode([FrameRecord].self, from: data)
            if legacy.contains(where: { $0.id == id }) {
                let rest = legacy.filter { $0.id != id }
                defaults.set(try JSONEncoder().encode(rest), forKey: legacyKey)
            }
        }
        let folder = location(id)
        if files.fileExists(atPath: folder.path) {
            let trash = temporary()
            try files.moveItem(at: folder, to: trash)
            try files.removeItem(at: trash)
        }
    }

    private func location(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString)
    }

    private func temporary() -> URL {
        directory.appendingPathComponent(".pending-" + UUID().uuidString)
    }

    private func prepare() throws {
        guard !ready else { return }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        for url in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where url.lastPathComponent.hasPrefix(".pending-") {
            try files.removeItem(at: url)
        }
        let marker = directory.appendingPathComponent(".legacy-imported-v1")
        if !files.fileExists(atPath: marker.path) {
            if let data = defaults.data(forKey: legacyKey) {
                let records = try JSONDecoder().decode([FrameRecord].self, from: data)
                for record in records where !files.fileExists(atPath: location(record.id).path) {
                    _ = try insert(record, photo: nil)
                }
                // Read each unique ID back before committing migration. A retry skips completed IDs.
                for id in Set(records.map(\.id)) { _ = try read(id) }
            }
            try Data().write(to: marker, options: .atomic)
        }
        ready = true
    }

    private func read(_ id: UUID) throws -> FrameRecord {
        let data = try Data(contentsOf: location(id).appendingPathComponent("record.json"))
        var record = try JSONDecoder().decode(FrameRecord.self, from: data)
        guard record.id == id else { throw CocoaError(.fileReadCorruptFile) }
        // An unavailable or damaged attachment must not block the rest of the library.
        let hd = location(id).appendingPathComponent("hd")
        if files.fileExists(atPath: hd.appendingPathComponent("hd.jpg").path) {
            record.hdPhoto = try? JSONDecoder().decode(HDPhotoInfo.self,
                from: Data(contentsOf: hd.appendingPathComponent("info.json")))
        }
        return record
    }

    private func write(_ record: FrameRecord, to folder: URL) throws {
        var metadata = record
        metadata.hdPhoto = nil // The authoritative metadata lives with the attachment.
        let data = try JSONEncoder().encode(metadata)
        try data.write(to: folder.appendingPathComponent("record.json"), options: .atomic)
    }

    private func insert(_ input: FrameRecord, photo: PreviewPhoto?) throws -> FrameRecord {
        let staging = temporary()
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        var record = input
        record.hdPhoto = nil
        do {
            if let photo {
                let original = staging.appendingPathComponent("photo.jpg")
                try encode(photo.render(), to: original)
                try encode(decode(original, reduced: true), to: staging.appendingPathComponent("thumb.jpg"))
            }
            record.hasPhoto = photo != nil
            record.simulationKey = photo?.simulationKey
            if record.simulationKey != nil {
                record.scanCorrection = photo?.effects.correction
                record.filmGrain = photo?.effects.grain
                record.filmHalation = photo?.effects.halation
            }
            try write(record, to: staging)
            try files.moveItem(at: staging, to: location(record.id))
            return record
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    private func encode(_ image: CGImage, to url: URL) throws {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
        try (data as Data).write(to: url, options: .atomic)
    }

    private func decode(_ url: URL, reduced: Bool = false) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary
        let image = reduced ? CGImageSourceCreateThumbnailAtIndex(source, 0, options)
                            : CGImageSourceCreateImageAtIndex(source, 0, nil)
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        return image
    }
}

struct FilmScan: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let imported: Date
    let bytes: Int64
    var alignment = Alignment()

    struct Alignment: Codable, Sendable, Equatable {
        // Fractions of the comparison canvas survive screen size changes.
        var x = 0.0
        var y = 0.0
        var scale = 1.0
    }
}

extension ReadingStore {
    private func scanFolder(_ record: UUID, _ scan: UUID) -> URL {
        location(record).appendingPathComponent("scan-" + scan.uuidString)
    }

    func scans(_ id: UUID) throws -> [FilmScan] {
        try prepare()
        let folders = try files.contentsOfDirectory(at: location(id), includingPropertiesForKeys: nil)
        return try folders.filter { $0.lastPathComponent.hasPrefix("scan-") }.map { folder in
            let data = try Data(contentsOf: folder.appendingPathComponent("scan.json"))
            let scan = try JSONDecoder().decode(FilmScan.self, from: data)
            guard scanFolder(id, scan.id).lastPathComponent == folder.lastPathComponent else { throw CocoaError(.fileReadCorruptFile) }
            return scan
        }.sorted { $0.imported < $1.imported }
    }

    func importScan(_ id: UUID, data: Data) throws -> FilmScan {
        try prepare()
        _ = try read(id)
        try Task.checkCancellation()
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              ["public.jpeg", "public.png", "public.heic", "public.heif"].contains(type),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { throw CocoaError(.fileReadCorruptFile) }
        let stage = temporary()
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        do {
            let photo = stage.appendingPathComponent("scan.jpg")
            try encode(image, to: photo)
            let bytes = try photo.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let scan = FilmScan(id: UUID(), imported: Date(), bytes: Int64(bytes))
            try JSONEncoder().encode(scan).write(to: stage.appendingPathComponent("scan.json"))
            try Task.checkCancellation()
            try files.moveItem(at: stage, to: scanFolder(id, scan.id))
            return scan
        } catch {
            try? files.removeItem(at: stage)
            throw error
        }
    }

    func scanImage(_ id: UUID, scan: UUID) throws -> CGImage {
        try prepare()
        return try decode(scanFolder(id, scan).appendingPathComponent("scan.jpg"))
    }

    func align(_ id: UUID, scan: UUID, to value: FilmScan.Alignment) throws {
        guard abs(value.x) <= 1, abs(value.y) <= 1, (0.5...4).contains(value.scale),
              var item = try scans(id).first(where: { $0.id == scan })
        else { throw CocoaError(.fileWriteInvalidFileName) }
        item.alignment = value
        try JSONEncoder().encode(item).write(to: scanFolder(id, scan).appendingPathComponent("scan.json"), options: .atomic)
    }

    func removeScan(_ id: UUID, scan: UUID) throws {
        try prepare()
        let trash = temporary()
        try files.moveItem(at: scanFolder(id, scan), to: trash)
        try files.removeItem(at: trash)
    }
}

struct StorageUsage: Sendable {
    var photoBytes: Int64 = 0
    var scanBytes: Int64 = 0
    var cacheBytes: Int64 = 0
    var otherBytes: Int64 = 0
    var photoCount = 0
    var scanCount = 0
}

extension ReadingStore {
    /// Logical file sizes inside the readings library, excluding filesystem overhead.
    func storageUsage() throws -> StorageUsage {
        try prepare()
        var usage = StorageUsage()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        func visit(_ folder: URL, record: Bool = false, scan: Bool = false) throws {
            let entries = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
            for url in entries {
                let info = try url.resourceValues(forKeys: keys)
                guard info.isSymbolicLink != true else { continue }
                let name = url.lastPathComponent
                if info.isDirectory == true {
                    let isRecord = folder == directory && UUID(uuidString: name) != nil
                    let isScan = record && name.hasPrefix("scan-") && UUID(uuidString: String(name.dropFirst(5))) != nil
                    try visit(url, record: isRecord, scan: isScan)
                    continue
                }
                guard info.isRegularFile == true, let size = info.fileSize else { continue }
                let bytes = Int64(size)
                switch name {
                case "photo.jpg" where record, "hd.jpg" where folder.lastPathComponent == "hd":
                    usage.photoCount += 1
                    usage.photoBytes += bytes
                case "scan.jpg" where scan:
                    usage.scanCount += 1
                    usage.scanBytes += bytes
                case "thumb.jpg" where record && files.fileExists(atPath: folder.appendingPathComponent("photo.jpg").path):
                    usage.cacheBytes += bytes
                default:
                    usage.otherBytes += bytes
                }
            }
        }
        try visit(directory)
        return usage
    }

    func clearThumbnailCache() throws {
        try prepare()
        for folder in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) {
            guard UUID(uuidString: folder.lastPathComponent) != nil,
                  try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { continue }
            let thumb = folder.appendingPathComponent("thumb.jpg")
            let original = folder.appendingPathComponent("photo.jpg")
            // Preserve a potentially unique preview when its source is missing or damaged.
            guard files.fileExists(atPath: thumb.path), files.fileExists(atPath: original.path),
                  try thumb.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                  try original.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
                  autoreleasepool(invoking: { (try? decode(original, reduced: true)) != nil }) else { continue }
            try files.removeItem(at: thumb)
        }
    }
}
