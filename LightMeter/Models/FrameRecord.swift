import Foundation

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
    var method: String?
    var filmKey: String?
    var cameraID: String?
    var zoneDivisions: Int?
    var presentationTime: Double?
    var sessionGeneration: Int?
    var simulationKey: String?
    var filmGrain: Bool?
    var filmHalation: Bool?
    var filmGate: String?
    var finderZoom: Double?
    var sensorTransform: [Double]?
    var sampledEVs: [Double]?
    var sampledAt: [Date]?
}
