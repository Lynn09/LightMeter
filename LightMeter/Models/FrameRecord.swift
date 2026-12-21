import Foundation

/// Display-only correction after the film transform. Never feeds exposure calibration.
struct ScanCorrection: Codable, Equatable, Sendable {
    var version = 1
    var warmth = 0
    var tint = 0
    var saturation = 0

    var summary: String {
        String(format: NSLocalizedString("冷暖 %+.0f · 色调 %+.0f · 饱和度 %+.0f", comment: ""), locale: .current, Double(warmth), Double(tint), Double(saturation))
    }
}

struct HDPhotoInfo: Codable, Sendable {
    let width: Int
    let height: Int
    let presentationTime: Double
    let deltaSeconds: Double
}

struct FrameRecord: Codable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    var roll: Int?
    var number: Int?
    let film: String
    let ei: Int
    let focalLength: Int
    let aperture: Double
    let shutter: Double
    let ev: Double
    let adjustment: Double
    let distance: Double?
    var ndStops: Int?
    var filmCorrection: Double?
    var rollName: String?
    var frameLabel: String?
    var hasPhoto: Bool?
    var hdRequested: Bool?
    var hdPhoto: HDPhotoInfo?
    var method: String?
    var filmKey: String?
    var cameraID: String?
    var zoneDivisions: Int?
    var presentationTime: Double?
    var sessionGeneration: Int?
    var simulationKey: String?
    var scanCorrection: ScanCorrection?
    var filmGrain: Bool?
    var filmHalation: Bool?
    var filmGate: String?
    var finderZoom: Double?
    var sensorTransform: [Double]?
    var sampledEVs: [Double]?
    var sampledAt: [Date]?
}
