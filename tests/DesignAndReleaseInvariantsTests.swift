import Foundation

@main
enum DesignAndReleaseInvariantsTests {
    static func main() {
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else {
                fputs("FAIL: \(message)\n", stderr)
                exit(1)
            }
        }

        // 1. MeterTokens geometry & WCAG 2.1 contrast invariants
        require(MeterTokens.target >= 44, "Touch target must be >= 44pt")
        require(MeterTokens.inset == 16, "Standard inset must be 16pt")
        require(MeterTokens.gap == 8, "Standard gap must be 8pt")
        require(MeterTokens.corner > 0, "Corner radius must be positive")

        let bg = MeterTokens.body
        require(MeterTokens.paper.contrastRatio(against: bg) >= 10.0,
                "paper contrast \(MeterTokens.paper.contrastRatio(against: bg)) < 10.0")
        require(MeterTokens.paperWhite.contrastRatio(against: bg) >= 10.0,
                "paperWhite contrast \(MeterTokens.paperWhite.contrastRatio(against: bg)) < 10.0")
        require(MeterTokens.secondary.contrastRatio(against: bg) >= 4.5,
                "secondary contrast \(MeterTokens.secondary.contrastRatio(against: bg)) < 4.5")
        require(MeterTokens.amber.contrastRatio(against: bg) >= 4.5,
                "amber contrast \(MeterTokens.amber.contrastRatio(against: bg)) < 4.5")
        require(MeterTokens.shadow.contrastRatio(against: bg) >= 4.5,
                "shadow contrast \(MeterTokens.shadow.contrastRatio(against: bg)) < 4.5")

        // 2. FilmPreset identity, ranges, Velvia 50 isolation, calibration key stability
        let presets = FilmPreset.allPresets
        require(presets.count == 8, "Expected 8 FilmPresets, got \(presets.count)")
        require(Set(presets.map(\.name)).count == 8, "FilmPreset names must be unique")
        require(Set(presets.map(\.packagingImageName)).count == 8, "FilmPreset packagingImageName values must be unique")
        for preset in presets {
            require(!preset.packagingImageName.isEmpty, "Empty packagingImageName for \(preset.name)")
            require(preset.iso > 0, "ISO must be positive for \(preset.name)")
            require(0 <= preset.minZone && preset.minZone < preset.maxZone && preset.maxZone <= 10,
                    "Invalid zone latitude for \(preset.name): \(preset.minZone)...\(preset.maxZone)")
        }
        require(FilmPreset.velvia50.simulationProfile == nil,
                "Velvia 50 must not alias another stock's simulationProfile")

        let suite = "DesignAndReleaseInvariantsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let savedCalibration = FilmCalibration(shadowThirds: -6, highlightThirds: 9, isCustom: true)
        savedCalibration.save(for: FilmPreset.portra400, defaults: defaults)
        let freshPreset = FilmPreset(
            id: UUID(),
            name: FilmPreset.portra400.name,
            color: FilmPreset.portra400.color,
            zoneRange: FilmPreset.portra400.zoneRange,
            description: FilmPreset.portra400.description,
            minZone: FilmPreset.portra400.minZone,
            maxZone: FilmPreset.portra400.maxZone,
            iso: FilmPreset.portra400.iso,
            packagingImageName: FilmPreset.portra400.packagingImageName
        )
        require(freshPreset.id != FilmPreset.portra400.id, "Test requires a distinct runtime UUID")
        let loaded = FilmCalibration.load(for: freshPreset, defaults: defaults)
        require(loaded == savedCalibration, "FilmCalibration must persist by packagingImageName, not runtime UUID")

        // 3. FilmGate dimensions & FOV invariants across all 5 formats
        require(FilmGate.allCases.count == 5, "Expected 5 FilmGate formats")
        for gate in FilmGate.allCases {
            let d = gate.dimensions
            require(d.width > 0 && d.height > 0 && d.circle > 0, "Invalid FilmGate dimensions for \(gate.rawValue)")
            let l = gate.angles(mm: 50, portrait: false)
            let p = gate.angles(mm: 50, portrait: true)
            require(abs(l.horizontal - p.vertical) < 1e-9 && abs(l.vertical - p.horizontal) < 1e-9,
                    "Portrait angles must swap horizontal/vertical for \(gate.rawValue)")
        }
        let angles135 = FilmGate.small.angles(mm: 50, portrait: false)
        require(abs(angles135.horizontal - 39.6) <= 0.2, "135 50mm H-FOV expected ~39.6, got \(angles135.horizontal)")
        require(abs(angles135.vertical - 27.0) <= 0.2, "135 50mm V-FOV expected ~27.0, got \(angles135.vertical)")
        require(abs(FilmGate.square.aspect(portrait: false) - 1.0) < 1e-9 &&
                abs(FilmGate.square.aspect(portrait: true) - 1.0) < 1e-9,
                "6x6 aspect must equal 1.0")

        // 4. ExposureCalculator.formatShutterSpeed invariants (>30s preserved, invalid -> "—")
        require(ExposureCalculator.formatShutterSpeed(45.0) == "45s", "45s must not clamp to 30s")
        require(ExposureCalculator.formatShutterSpeed(120.0) == "120s", "120s must not clamp to 30s")
        for bad in [Double.nan, 0.0, -1.0, Double.infinity, -Double.infinity] {
            require(ExposureCalculator.formatShutterSpeed(bad) == "—",
                    "Invalid shutter \(bad) must format as —")
        }

        print("DesignAndReleaseInvariantsTests passed")
    }
}
