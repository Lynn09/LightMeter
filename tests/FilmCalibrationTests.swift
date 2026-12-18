import Foundation

@main enum FilmCalibrationTests {
    static func main() {
        let suite = "FilmCalibrationTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        for film in FilmPreset.allPresets {
            let preset = FilmCalibration.load(for: film, defaults: defaults)
            precondition(!preset.isCustom && preset.displayRange(for: film) == film.zoneRange)
            precondition(preset.minZone == Double(film.minZone) && preset.maxZone == Double(film.maxZone))
            precondition(preset.risk(relativeEV: preset.shadowEV) == .safe)
            precondition(preset.risk(relativeEV: preset.highlightEV) == .safe)
            precondition(preset.risk(relativeEV: preset.shadowEV - 0.1) == .shadow)
            precondition(preset.risk(relativeEV: preset.highlightEV + 0.1) == .highlight)
        }

        let film = FilmPreset.provia100F
        let preset = FilmCalibration.load(for: film, defaults: nil)
        let custom = FilmCalibration(shadowThirds: -7, highlightThirds: 10)
        custom.save(for: film, defaults: defaults)
        let loaded = FilmCalibration.load(for: film, defaults: defaults)
        precondition(loaded == custom && loaded.isCustom)
        precondition(loaded.displayRange(for: film) == "−2.3…+3.3 EV")
        precondition(loaded.risk(relativeEV: -2.2) == .safe && preset.risk(relativeEV: -2.2) == .shadow)
        precondition(loaded.risk(relativeEV: 3.2) == .safe && preset.risk(relativeEV: 3.2) == .highlight)
        precondition(FilmCalibration.load(for: film, defaults: nil) == preset)
        precondition(!FilmCalibration.load(for: .velvia100, defaults: defaults).isCustom)
        preset.save(for: film, defaults: defaults)
        precondition(FilmCalibration.load(for: film, defaults: defaults) == preset)
        print("FilmCalibrationTests passed")
    }
}
