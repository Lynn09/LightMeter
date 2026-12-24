# LightMeter Engineering Guide

## Exposure & Metering
- Scene values are continuous `EV100` (`N²/t = 2^EV100 × ISO/100`); never reconstruct EV from rounded Zone integers.
- Exposure compensation adjusts settings without rewriting scene `EV100`.
- Per-lens calibration uses `rawEV100 + offset` per `cameraID` (never accumulates).
- Film simulation and `ScanCorrection` never feed exposure math.

## Identity & Units
- Use `FilmPreset.packagingImageName` (not runtime `UUID`) as the stable key.
- Store distance/depth in meters; convert for display via `DistanceDisplay(locale:)`.
- Preserve bulb durations >30s without clamping to `30s`.

## Build, Localization & Release
- Register new Swift files directly in `LightMeter.xcodeproj/project.pbxproj`; do NOT run `xcodegen generate` (it strips `Copy Beta Film LUTs`).
- Keep `scripts/test-exposure.sh` file lists synced with host-tested models.
- Localize UI strings in both `en.lproj` and `zh-Hans.lproj`.
- Never commit `.bin` LUTs or ship SpektraFilm assets in `Release`.

## Workflow & Verification
- Run `bash scripts/verify.sh` (`--ios` for app/Xcode changes).
- Commit each feature/fix locally; include commit hash and `git log` in reports.
- Never push or rewrite remote history without approval.

## Domain Docs
- `doc/research/exposure-metering-accuracy.md`
- `doc/features/lidar-rangefinder.md`
- `doc/roadmap/spektrafilm/README.md`
