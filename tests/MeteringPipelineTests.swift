import Foundation

@main
enum MeteringPipelineTests {
    @MainActor static func main() {
        func check(_ value: @autoclosure () -> Bool, _ message: String) {
            guard value() else { fatalError(message) }
        }
        let multi = MeteringViewModel()
        multi.mode = .metering
        let times = (0..<5).map { Date(timeIntervalSince1970: Double($0 + 100)) }
        for i in times.indices {
            multi.addMeteringPoint(x: 0.1, y: 0.2, ev100: Double(i + 8), sampledAt: times[i])
        }
        let five = multi.makeRecord(distance: nil, focalLength: 35)!
        check(five.sampledAt == times && five.sampledEVs == [8, 9, 10, 11, 12], "Five independent sample times")
        multi.remeterPoint(id: multi.meteringPoints[1].id, reading: CameraMeteringReading(
            rawEV100: 14, ev100: 14, cameraID: "test", spreadEV: 0, capturedAt: times[4]))
        multi.deleteMeteringPoint(id: multi.meteringPoints[2].id)
        multi.mode = .spot
        multi.mode = .metering
        let edited = multi.makeRecord(distance: nil, focalLength: 35)!
        let decoded = try! JSONDecoder().decode(FrameRecord.self, from: JSONEncoder().encode(edited))
        check(decoded.sampledAt == [times[0], times[4], times[3], times[4]] && decoded.sampledEVs == [8, 14, 11, 12],
              "Remetering, deletion, mode changes and persistence preserve time/value pairs")
        let model = MeteringViewModel()
        model.addMeteringPoint(x: 0.5, y: 0.5, ev100: 9)
        model.addMeteringPoint(x: 0.5, y: 0.5, ev100: 12)
        check(model.meteringPoints.count == 1 && model.currentExposure.ev == 12, "Center measurement replaces the previous sample")
        model.mode = .metering
        check(model.meteringPoints.isEmpty, "Spot samples do not enter the multi-point average")
        model.lockAperture(8)
        model.addMeteringPoint(x: 0.5, y: 0.5, ev100: 10.25)
        check(model.meteringPoints.count == 1, "Measured EV100 reaches the point model")
        let result = model.currentExposure
        check(abs(result.ev - 10.25) < 1e-9, "Do not reconstruct EV from an integer Zone")
        let iso = model.selectedFilm.iso
        let physicalEV = log2(result.aperture * result.aperture / result.shutterSpeed) - log2(Double(iso) / 100)
        check(abs(physicalEV - result.ev) < 1e-9, "Recommended settings satisfy the physical exposure equation")
        let original = result.shutterSpeed
        model.setManualExposureOffset(1)
        check(abs(model.currentExposure.shutterSpeed / original - 2) < 1e-9, "Manual +1 compensation adds one stop with a locked aperture")
        check(model.currentExposure.ev == 10.25, "Exposure adjustment must not change the measured scene value")
        model.resetToAutoExposure()
        model.endShutterDragWithOffset(1)
        check(model.currentExposure.shutterSpeed < original, "Positive shutter drag must make the shutter faster")
        model.selectFilm(.velvia50)
        check(model.currentExposure.iso == 50, "Film ISO applies to all exposure paths")
        check(model.meteringPoints[0].exposureParams?.iso == 50, "Film change recomputes per-point recommendations")
        model.resetShutterOffset()
        model.addMeteringPoint(x: 0.2, y: 0.2, ev100: 10.75)
        check(abs(model.currentExposure.ev - 10.5) < 1e-9, "Average continuous EV values, not rounded Zones")
        let pointID = model.meteringPoints[0].id
        model.selectPoint(id: pointID)
        check(model.selectedPoint?.id == pointID, "Tap a point to inspect its settings inline")
        model.selectPoint(id: pointID)
        check(model.selectedPoint == nil, "Tap the selected point again to return to average exposure")
        check(model.mode == .metering, "Start in exposure metering mode")
        model.showRangefinder = true
        model.addMeteringPoint(x: 0.3, y: 0.4, ev100: 15)
        check(!model.canAddMeteringPoint && model.meteringPoints.count == 2, "Rangefinding must not add exposure samples")
        model.showRangefinder = false
        check(model.mode == .metering, "Metering tab restores the multi-point method")
        check(model.canAddMeteringPoint && model.lockedAperture == 8 && model.currentExposure.ev == 10.5,
              "Returning from rangefinding preserves the exposure setup")
        model.mode = .spot
        check(model.currentExposure.ev == 12, "Return to the last spot reading")
        model.showRangefinder = true
        model.showRangefinder = false
        check(model.mode == .spot && model.currentExposure.ev == 12, "Metering tab restores the spot method and reading")
        let calibrated = MeteringViewModel()
        calibrated.mode = .metering
        calibrated.addMeteringPoint(x: 0.5, y: 0.5, ev100: 10, rawEV100: 10, cameraID: "wide")
        calibrated.addMeteringPoint(x: 0.6, y: 0.6, ev100: 12, rawEV100: 12, cameraID: "other")
        calibrated.applyCalibration(cameraID: "wide", offset: 0.7)
        calibrated.applyCalibration(cameraID: "wide", offset: 0.7)
        check(abs(calibrated.meteringPoints[0].ev - 10.7) < 1e-9, "Repeated calibration must use raw EV, not accumulate corrections")
        check(calibrated.meteringPoints[1].ev == 12, "Calibration is scoped to the capture lens")
        calibrated.applyCalibration(cameraID: "wide", offset: 0)
        check(calibrated.meteringPoints[0].ev == 10, "Clearing calibration restores raw readings")
        let invalid = MeteringViewModel()
        invalid.addMeteringPoint(x: 0.5, y: 0.5, ev100: .nan)
        check(invalid.meteringPoints.isEmpty, "Failed metering must not create a fake point")
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let camera = MeteringViewModel(defaults: defaults)
        camera.mode = .metering
        camera.selectFilm(.portra400)
        camera.setEI(200)
        camera.lockAperture(8)
        camera.lockShutter(1.0 / 125)
        camera.addMeteringPoint(x: 0.5, y: 0.5, ev100: ExposureCalculator.referenceEV - 1)
        check(camera.lockedAperture == nil && camera.currentExposure.aperture == 8, "Shutter priority respects EI")
        camera.setManualExposureOffset(1)
        check(camera.currentExposure.aperture == 5.6 && camera.currentExposure.shutterSpeed == 1.0 / 125, "Positive compensation opens the lens")
        camera.resetToAutoExposure()
        camera.addMeteringPoint(x: 0.2, y: 0.3, ev100: 17)
        camera.endShutterDragWithOffset(-1)
        check(abs(camera.previewCompensation - 1) < 0.001, "Compensation snaps to EV steps independent of the shutter")
        camera.resetShutterOffset()
        camera.strategy = .highlights
        check(abs(camera.meteringPoints[1].zonePosition! - 9) < 0.001, "Place brightest sample at film limit")
        check(defaults.data(forKey: "meter.records") == nil, "Metering alone never consumes a frame")
        let first = camera.makeRecord(distance: 2.7, focalLength: 50)!
        let restored = MeteringViewModel(defaults: defaults)
        check(restored.selectedFilm == .portra400 && restored.mode == .metering && restored.effectiveISO == 200, "Restore film and method")
        check(restored.lockedShutter == 1.0 / 125 && restored.meteringPoints.isEmpty, "Restore settings without stale readings")
        check(first.distance == 2.7 && first.ei == 200 && first.roll == nil && first.number == nil, "Save frame details locally")
        let bulb = LongExposure(base: 0.25, ndStops: 10, extraStops: 1)!
        let second = camera.makeRecord(distance: nil, focalLength: 50, bulb: bulb)!
        let history = try! JSONDecoder().decode([FrameRecord].self, from: JSONEncoder().encode([first, second]))
        check(history.count == 2 && history[0].ndStops == nil && history[1].shutter == 512 && history[1].ndStops == 10,
              "Normal and long exposures coexist across launches")
        restored.newFrame()
        check(restored.makeRecord(distance: nil, focalLength: 50) == nil && restored.meteringPoints.isEmpty, "Reset only the live readings")
        restored.lockAperture(4)
        check(restored.lockedShutter == nil, "Only one priority at a time")
        let depth = ExposureCalculator.depthOfField(meters: 2.7, focalLength: 50, aperture: 4, circle: 0.03)!
        check(abs(depth.near - 2.395) < 0.01 && abs(depth.far - 3.094) < 0.01, "Depth of field uses consistent units")
        let custom = FilmCalibration(shadowThirds: -7, highlightThirds: 10)
        custom.save(for: .provia100F, defaults: defaults)
        let latitude = MeteringViewModel(defaults: defaults)
        latitude.selectFilm(.provia100F)
        latitude.mode = .metering
        latitude.addMeteringPoint(x: 0, y: 0, ev100: 10)
        latitude.addMeteringPoint(x: 1, y: 1, ev100: 14.4)
        check(latitude.exposureWarning == nil, "Personal latitude accepts a shadow at -2.2 EV")
        latitude.strategy = .highlights
        check(abs(latitude.currentExposure.adjustment - (10.0 / 3 - 2.2)) < 0.001, "Placement retains thirds")
        latitude.strategy = .average
        latitude.filmCalibration = FilmCalibration.load(for: .provia100F, defaults: nil)
        check(latitude.exposureWarning == "暗部超出参考范围", "Changing latitude immediately updates the warning")
        let matrix = MeteringViewModel(defaults: defaults)
        matrix.mode = .spot
        matrix.addMeteringPoint(x: 0.5, y: 0.5, ev100: 11)
        matrix.mode = .metering
        matrix.addMeteringPoint(x: 0, y: 0, ev100: 12)
        matrix.selectPoint(id: matrix.meteringPoints[0].id)
        matrix.mode = .zones
        let cells = (-4...4).map { index in
            ZoneMeteringReading.Cell(ev100: 10 + Double(index), relativeEV: Double(index), isClipped: index == 4)
        }
        let sample = ZoneMeteringReading(cells: cells, rawEV100: 9.5, ev100: 10,
                                         cameraID: "wide", isStable: true, time: 1)
        matrix.strategy = .highlights
        let live = matrix.liveZoneOffsets(sample)
        matrix.lockZones(sample)
        check(matrix.meteringPoints.count == 9 && matrix.currentExposure.ev == 10, "All nine cells share one exposure")
        check(matrix.meteringPoints.last?.isClipped == true, "Keep clipping flags after lock")
        for (index, point) in matrix.meteringPoints.enumerated() {
            check(abs(point.zonePosition! - 5 - live[index]) < 0.001, "Lock preserves live placement")
        }
        matrix.mode = .metering
        check(matrix.selectedPoint?.ev == 12, "Manual point selection survives zone mode")
        matrix.applyCalibration(cameraID: "wide", offset: 1)
        matrix.mode = .spot
        check(matrix.currentExposure.ev == 11, "Spot remains independent")
        matrix.mode = .zones
        matrix.showRangefinder = true
        matrix.showRangefinder = false
        check(matrix.currentExposure.ev == 10.5, "Restore locked zones with revised camera calibration")
        let held = matrix.makeRecord(distance: nil, focalLength: 35)!
        check(held.zoneDivisions == 3 && held.sampledEVs?.count == 9, "Persist locked zone sample context")
        matrix.unlockZones()
        check(matrix.meteringPoints.isEmpty && !matrix.currentExposure.ev.isFinite, "Unlock clears the previous frame")
        for n in 4...5 {
            matrix.cycleZoneDensity()
            matrix.lockZones(sample)
            check(matrix.meteringPoints.isEmpty, "Reject stale density")
            let dense = ZoneMeteringReading(cells: Array(repeating: cells[4], count: n*n),
                rawEV100: 10, ev100: 10, cameraID: "wide", isStable: true, time: 2)
            matrix.lockZones(dense)
            matrix.cycleZoneDensity()
            check(matrix.zoneCount == n*n && matrix.meteringPoints.count == n*n, "Locked density is fixed")
            check(matrix.meteringPoints.last?.x == 1 - 0.5 / CGFloat(n), "Grid centers match the overlay")
            check(MeteringViewModel(defaults: defaults).zoneDivisions == n, "Remember density")
            matrix.unlockZones()
        }
        matrix.cycleZoneDensity()
        check(matrix.zoneCount == 9, "Cycle back to nine")
        matrix.newFrame()
        matrix.mode = .spot
        check(matrix.meteringPoints.isEmpty, "New frame clears all three methods")
        print("MeteringPipelineTests passed")
    }
}
