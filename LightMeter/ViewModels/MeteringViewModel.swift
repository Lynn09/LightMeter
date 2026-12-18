import Foundation
import Combine

enum ViewfinderMode: String { case spot, metering, zones, rangefinder }

enum ExposureStrategy: String, CaseIterable {
    case average = "平均"
    case balanced = "平衡"
    case highlights = "保护高光"
    case shadows = "保留暗部"
}

struct FrameRecord: Codable, Identifiable {
    let id: UUID
    let date: Date
    let roll: Int
    let number: Int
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
}

@MainActor
class MeteringViewModel: ObservableObject {
    private let defaults: UserDefaults?
    @Published private(set) var records: [FrameRecord] = []
    @Published private(set) var roll = 1
    var frameCount: Int { records.last(where: { $0.roll == roll })?.number ?? 0 }

    func recordFrame(distance: Double?, focalLength: Int, bulb: LongExposure? = nil) {
        guard currentExposure.ev.isFinite else { return }
        let point = selectedPoint?.exposureParams
        let record = FrameRecord(id: UUID(), date: Date(), roll: roll, number: frameCount + 1,
                                 film: selectedFilm.name, ei: effectiveISO, focalLength: focalLength,
                                 aperture: point?.aperture ?? currentExposure.aperture,
                                 shutter: bulb?.seconds ?? point?.shutterSpeed ?? currentExposure.shutterSpeed,
                                 ev: point?.ev ?? currentExposure.ev, adjustment: currentExposure.adjustment,
                                 distance: distance, ndStops: bulb?.ndStops, filmCorrection: bulb?.extraStops)
        records.append(record)
        if let data = try? JSONEncoder().encode(records) { defaults?.set(data, forKey: "meter.records") }
    }

    func startRoll() {
        if frameCount > 0 { roll += 1 }
        defaults?.set(roll, forKey: "meter.roll")
        newFrame()
    }

    func newFrame() {
        savedMethods.removeAll()
        selectedPointId = nil
        meteringPoints.removeAll()
        clearShutterAdjustment()
        resetToAutoExposure()
    }

    @Published private(set) var lockedShutter: Double?
    @Published private(set) var effectiveISO = FilmPreset.provia100F.iso
    @Published private(set) var fullStops = false
    @Published var strategy: ExposureStrategy = .average {
        didSet { updateExposureParameters() }
    }
    var apertures: [Double] { fullStops ? ExposureCalculator.fullApertures : ExposureCalculator.standardApertures }
    var shutters: [Double] { fullStops ? ExposureCalculator.fullShutters : ExposureCalculator.standardShutterSpeeds }

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        guard let defaults else { return }
        if let film = FilmPreset.allPresets.first(where: { $0.packagingImageName == defaults.string(forKey: "meter.film") }) {
            selectedFilm = film
        }
        filmCalibration = FilmCalibration.load(for: selectedFilm, defaults: defaults)
        if let data = defaults.data(forKey: "meter.records"),
           let saved = try? JSONDecoder().decode([FrameRecord].self, from: data) {
            records = saved
        }
        roll = max(1, defaults.integer(forKey: "meter.roll"), records.last?.roll ?? 1)
        let divisions = defaults.integer(forKey: "meter.divisions")
        if (3...5).contains(divisions) { zoneDivisions = divisions }
        let ei = defaults.integer(forKey: "meter.ei")
        effectiveISO = (1...25600).contains(ei) ? ei : selectedFilm.iso
        fullStops = defaults.bool(forKey: "meter.wholeStops")
        let aperture = defaults.double(forKey: "meter.aperture")
        let time = defaults.double(forKey: "meter.shutter")
        if apertures.contains(aperture) { lockedAperture = aperture }
        else if shutters.contains(time) { lockedShutter = time }
        let previous = defaults.string(forKey: "meter.method").flatMap(ViewfinderMode.init(rawValue:))
        let method = previous ?? (defaults.bool(forKey: "meter.multi") ? .metering : .spot)
        if method != .rangefinder {
            mode = method
            activeMethod = method
        }
        updateExposureParameters()
    }

    private func saveSettings() {
        defaults?.set(selectedFilm.packagingImageName, forKey: "meter.film")
        defaults?.set(effectiveISO, forKey: "meter.ei")
        defaults?.set(lockedAperture, forKey: "meter.aperture")
        defaults?.set(lockedShutter, forKey: "meter.shutter")
        defaults?.set(fullStops, forKey: "meter.wholeStops")
    }

    func setEI(_ value: Int) {
        guard (1...25600).contains(value) else { return }
        effectiveISO = value
        saveSettings()
        updateExposureParameters()
    }

    func setFullStops(_ enabled: Bool) {
        fullStops = enabled
        if let value = lockedAperture { lockedAperture = nearest(value, in: apertures) }
        if let time = lockedShutter { lockedShutter = nearest(time, in: shutters) }
        saveSettings()
        updateExposureParameters()
    }

    private func nearest(_ value: Double, in stops: [Double]) -> Double {
        stops.min { abs(log2($0 / value)) < abs(log2($1 / value)) } ?? value
    }

    func lockShutter(_ time: Double) {
        guard shutters.contains(time) else { return }
        lockedAperture = nil
        lockedShutter = time
        saveSettings()
        updateExposureParameters()
    }

    func unlockShutter() {
        lockedShutter = nil
        saveSettings()
        updateExposureParameters()
    }

    private var savedMethods: [ViewfinderMode: (points: [MeteringPoint], selection: UUID?)] = [:]
    private(set) var activeMethod: ViewfinderMode = .spot
    @Published var mode: ViewfinderMode = .spot {
        didSet {
            guard mode != .rangefinder, activeMethod != mode else { return }
            savedMethods[activeMethod] = (meteringPoints, selectedPointId)
            activeMethod = mode
            defaults?.set(mode.rawValue, forKey: "meter.method")
            let saved = savedMethods.removeValue(forKey: mode)
            meteringPoints = saved?.points ?? []
            selectedPointId = saved?.selection
            updateExposureParameters()
        }
    }
    var showRangefinder: Bool {
        get { mode == .rangefinder }
        set { mode = newValue ? .rangefinder : activeMethod }
    }
    @Published private(set) var selectedFilm: FilmPreset = .provia100F
    @Published var filmCalibration = FilmCalibration.load(for: .provia100F, defaults: nil) {
        didSet { updateExposureParameters() }
    }
    @Published var meteringPoints: [MeteringPoint] = []
    @Published var selectedPointId: UUID?
    @Published var currentExposure = ExposureResult.default
    @Published var manualExposureOffset = 0.0
    @Published var isManualExposure = false
    @Published var lockedAperture: Double?
    @Published var shutterSpeedOffset = 0.0
    @Published var dragShutterOffset = 0.0
    @Published var baseShutterSpeed = ExposureCalculator.baseShutterSpeed
    @Published var isManualShutterAdjusted = false
    let maxMeteringPoints = 5

    var canAddMeteringPoint: Bool { mode == .spot || (mode == .metering && meteringPoints.count < maxMeteringPoints) }
    var selectedPoint: MeteringPoint? { meteringPoints.first { $0.id == selectedPointId } }
    var isApertureLocked: Bool { lockedAperture != nil }
    var effectiveShutterSpeed: Double { baseShutterSpeed / pow(2, shutterSpeedOffset + dragShutterOffset) }

    var previewCompensation: Double {
        guard !showRangefinder else { return 0 }
        let manualOffset = isManualExposure ? manualExposureOffset : 0
        return manualOffset - shutterSpeedOffset - dragShutterOffset
    }

    func setManualExposureOffset(_ offset: Double) {
        guard offset.isFinite else { return }
        manualExposureOffset = min(5, max(-5, offset))
        isManualExposure = true
        updateExposureParameters()
    }
    func resetToAutoExposure() {
        isManualExposure = false
        manualExposureOffset = 0
        updateExposureParameters()
    }
    func lockAperture(_ aperture: Double) {
        guard aperture > 0, aperture.isFinite else { return }
        lockedShutter = nil
        lockedAperture = aperture
        saveSettings()
        updateExposureParameters()
    }
    func unlockAperture() {
        lockedAperture = nil
        saveSettings()
        updateExposureParameters()
    }
    func updateShutterDragOffset(_ offset: Double) {
        guard offset.isFinite else { return }
        dragShutterOffset = min(5, max(-5, offset + shutterSpeedOffset)) - shutterSpeedOffset
        updateExposureParameters()
    }
    func endShutterDragWithOffset(_ offset: Double) {
        guard offset.isFinite else { return }
        let total = min(5, max(-5, shutterSpeedOffset + offset))
        let steps = fullStops ? 1.0 : 3.0
        shutterSpeedOffset = (total * steps).rounded() / steps
        dragShutterOffset = 0
        isManualShutterAdjusted = true
        updateExposureParameters()
    }
    private func clearShutterAdjustment() {
        shutterSpeedOffset = 0
        dragShutterOffset = 0
        isManualShutterAdjusted = false
    }

    func resetShutterOffset() {
        clearShutterAdjustment()
        updateExposureParameters()
    }
    func selectFilm(_ film: FilmPreset) {
        if film != selectedFilm && frameCount > 0 { startRoll() }
        selectedFilm = film
        filmCalibration = FilmCalibration.load(for: film, defaults: defaults)
        effectiveISO = film.iso
        saveSettings()
        clearShutterAdjustment()
        resetToAutoExposure()
    }
    func addMeteringPoint(x: Double, y: Double, ev100: Double, rawEV100: Double? = nil, cameraID: String? = nil) {
        guard canAddMeteringPoint, ev100.isFinite else { return }
        if mode == .spot { meteringPoints.removeAll() }
        var point = MeteringPoint(x: x, y: y, color: MeteringPoint.nextColor(for: meteringPoints.count), ev: ev100)
        point.rawEV100 = rawEV100 ?? ev100
        point.cameraID = cameraID
        meteringPoints.append(point)
        updateExposureParameters()
    }
    @Published private(set) var zoneDivisions = 3
    var zoneCount: Int { zoneDivisions * zoneDivisions }

    func cycleZoneDensity() {
        guard mode == .zones, meteringPoints.isEmpty else { return }
        zoneDivisions = zoneDivisions == 5 ? 3 : zoneDivisions + 1
        defaults?.set(zoneDivisions, forKey: "meter.divisions")
    }

    func lockZones(_ reading: ZoneMeteringReading) {
        guard mode == .zones, reading.isStable, reading.cells.count == zoneCount,
              reading.cells.allSatisfy({ $0.ev100.isFinite }) else { return }
        selectedPointId = nil
        meteringPoints = reading.cells.enumerated().map { index, cell in
            var point = MeteringPoint(x: (CGFloat(index % zoneDivisions) + 0.5) / CGFloat(zoneDivisions),
                                      y: (CGFloat(index / zoneDivisions) + 0.5) / CGFloat(zoneDivisions),
                                      color: MeteringPoint.nextColor(for: index), ev: cell.ev100)
            point.cameraID = reading.cameraID
            point.rawEV100 = reading.rawEV100 + cell.relativeEV
            point.isClipped = cell.isClipped
            return point
        }
        updateExposureParameters()
    }

    func unlockZones() {
        guard mode == .zones else { return }
        meteringPoints.removeAll()
        updateExposureParameters()
    }

    func remeterPoint(id: UUID, reading: CameraMeteringReading) {
        guard let index = meteringPoints.firstIndex(where: { $0.id == id }), reading.ev100.isFinite else { return }
        meteringPoints[index].ev = reading.ev100
        meteringPoints[index].rawEV100 = reading.rawEV100
        meteringPoints[index].cameraID = reading.cameraID
        updateExposureParameters()
    }
    func applyCalibration(cameraID: String, offset: Double) {
        func apply(to points: inout [MeteringPoint]) {
            for index in points.indices where points[index].cameraID == cameraID {
                if let raw = points[index].rawEV100 { points[index].ev = raw + offset }
            }
        }
        apply(to: &meteringPoints)
        for method in savedMethods.keys {
            apply(to: &savedMethods[method]!.points)
        }
        updateExposureParameters()
    }
    func deleteMeteringPoint(id: UUID) {
        meteringPoints.removeAll { $0.id == id }
        if selectedPointId == id { selectedPointId = nil }
        updateExposureParameters()
    }
    func selectPoint(id: UUID) {
        selectedPointId = selectedPointId == id ? nil : id
        updateExposureParameters()
    }

    private func settings(ev: Double, adjustment: Double) -> (aperture: Double, shutterSpeed: Double) {
        let scaledEV = pow(2, ev - adjustment) * Double(effectiveISO) / 100
        if let lockedShutter {
            return (nearest(sqrt(scaledEV * lockedShutter), in: apertures), lockedShutter)
        }
        let base = pow(2, ev) * Double(effectiveISO) / 100 * ExposureCalculator.baseShutterSpeed
        let aperture = lockedAperture ?? nearest(sqrt(base), in: apertures)
        let time = aperture * aperture / scaledEV
        if fullStops && time >= shutters[0] && time <= 30 { return (aperture, nearest(time, in: shutters)) }
        return (aperture, time)
    }

    var exposureWarning: String? {
        guard currentExposure.ev.isFinite else { return nil }
        let ev = selectedPoint?.ev ?? currentExposure.ev
        let settings = self.settings(ev: ev, adjustment: currentExposure.adjustment)
        if settings.shutterSpeed < shutters[0] { return "超出快门范围" }
        if settings.shutterSpeed > 30 { return "请使用 B 门" }
        if let actual = ExposureCalculator.ev100(aperture: settings.aperture, duration: settings.shutterSpeed, iso: Double(effectiveISO)),
           abs(actual - ev + currentExposure.adjustment) > 0.56 { return "超出光圈范围" }
        let risks = meteringPoints.map { filmCalibration.risk(relativeEV: $0.ev - ev + currentExposure.adjustment) }
        let high = risks.contains(.highlight)
        let low = risks.contains(.shadow)
        if high && low { return "高光和暗部超出参考范围" }
        if high { return "高光超出参考范围" }
        if low { return "暗部超出参考范围" }
        if meteringPoints.contains(where: { $0.isClipped }) { return "预览有亮暗截断 · 分区读数为估算" }
        return nil
    }

    func liveZoneOffsets(_ reading: ZoneMeteringReading) -> [Double] {
        let placement = strategyPlacement(evs: reading.cells.map(\.ev100), meanEV: reading.ev100)
        return reading.cells.map { $0.relativeEV + placement + previewCompensation }
    }

    private func strategyPlacement(evs: [Double], meanEV: Double) -> Double {
        // Zone placement is relative to this scene; absolute EV is never clipped to Zone 0...X.
        let zones = evs.map { 5 + $0 - meanEV }
        let placement: Double
        switch activeMethod == .spot || selectedPoint != nil || evs.count == 1 ? .average : strategy {
        case .average: placement = 0
        case .balanced:
            placement = ExposureCalculator.optimalPlacement(zones: zones, minZone: filmCalibration.minZone, maxZone: filmCalibration.maxZone)
        case .highlights: placement = filmCalibration.maxZone - (zones.max() ?? 5)
        case .shadows: placement = filmCalibration.minZone - (zones.min() ?? 5)
        }
        return placement
    }

    private func updateExposureParameters() {
        guard !meteringPoints.isEmpty else {
            currentExposure = ExposureResult(aperture: lockedAperture ?? 8, shutterSpeed: .nan,
                                             iso: effectiveISO, ev: .nan, adjustment: 0, compensation: 0)
            return
        }
        let evs = meteringPoints.map(\.ev)
        let meanEV = evs.reduce(0, +) / Double(evs.count)
        let placement = strategyPlacement(evs: evs, meanEV: meanEV)
        let compensation = placement + (isManualExposure ? manualExposureOffset : 0) - shutterSpeedOffset - dragShutterOffset
        baseShutterSpeed = settings(ev: meanEV, adjustment: placement).shutterSpeed
        let result = settings(ev: meanEV, adjustment: compensation)
        currentExposure = ExposureResult(aperture: result.aperture, shutterSpeed: result.shutterSpeed,
                                         iso: effectiveISO, ev: meanEV, adjustment: compensation,
                                         compensation: isManualExposure ? manualExposureOffset : 0)
        let settingsEV100 = (selectedPoint?.ev ?? meanEV) - compensation
        for index in meteringPoints.indices {
            let ev = meteringPoints[index].ev
            let zone = ExposureCalculator.evToZone(ev: ev, referenceEV: settingsEV100)
            meteringPoints[index].zone = zone
            meteringPoints[index].zonePosition = 5 + ev - settingsEV100
            let individual = settings(ev: ev, adjustment: compensation)
            meteringPoints[index].exposureParams = ExposureParams(aperture: individual.aperture,
                shutterSpeed: individual.shutterSpeed, iso: effectiveISO, ev: ev, zone: zone)
        }
    }
}

// MARK: - ExposureResult

/// 曝光计算结果
struct ExposureResult: Equatable {
    let aperture: Double
    let shutterSpeed: Double
    let iso: Int
    let ev: Double
    let adjustment: Double
    let compensation: Double  // 手动补偿值（用于显示）

    /// 默认曝光结果
    static let `default` = ExposureResult(
        aperture: ExposureCalculator.baseAperture,
        shutterSpeed: ExposureCalculator.baseShutterSpeed,
        iso: 100,
        ev: .nan,
        adjustment: 0,
        compensation: 0
    )

    // MARK: - 格式化输出

    var formattedAperture: String {
        ExposureCalculator.formatAperture(aperture)
    }

    var formattedShutterSpeed: String {
        ExposureCalculator.formatShutterSpeed(shutterSpeed)
    }
}
