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
        updated.simulationKey = existing.simulationKey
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
        let record = try JSONDecoder().decode(FrameRecord.self, from: data)
        guard record.id == id else { throw CocoaError(.fileReadCorruptFile) }
        return record
    }

    private func write(_ record: FrameRecord, to folder: URL) throws {
        let data = try JSONEncoder().encode(record)
        try data.write(to: folder.appendingPathComponent("record.json"), options: .atomic)
    }

    private func insert(_ input: FrameRecord, photo: PreviewPhoto?) throws -> FrameRecord {
        let staging = temporary()
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        var record = input
        do {
            if let photo {
                let original = staging.appendingPathComponent("photo.jpg")
                try encode(photo.render(), to: original)
                try encode(decode(original, reduced: true), to: staging.appendingPathComponent("thumb.jpg"))
            }
            record.hasPhoto = photo != nil
            record.simulationKey = photo?.simulationKey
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
