#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-exposure.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift tests/ExposureAccuracyTests.swift \
    -o "$test_dir/exposure-tests"
"$test_dir/exposure-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/CameraMeteringReading.swift \
    tests/CameraMeteringTests.swift -o "$test_dir/metering-tests"
"$test_dir/metering-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/CameraMeteringReading.swift \
    LightMeter/Models/FilmPreset.swift LightMeter/Models/MeteringPoint.swift \
    LightMeter/Models/PreviewAssist.swift LightMeter/Models/ZoneMeteringReading.swift LightMeter/Models/FrameRecord.swift LightMeter/ViewModels/MeteringViewModel.swift tests/MeteringPipelineTests.swift \
    -o "$test_dir/pipeline-tests"
"$test_dir/pipeline-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/FilmPreset.swift tests/FilmPresetsTests.swift \
    -o "$test_dir/film-tests"
"$test_dir/film-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/PreviewAssist.swift \
    tests/PreviewAssistTests.swift -o "$test_dir/preview-tests"
"$test_dir/preview-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/FilmPreset.swift tests/FilmCalibrationTests.swift \
    -o "$test_dir/calibration-tests"
"$test_dir/calibration-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/PreviewAssist.swift LightMeter/Models/ZoneMeteringReading.swift tests/ZoneMeteringTests.swift \
    -o "$test_dir/zone-tests"
"$test_dir/zone-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/PreviewPhoto.swift LightMeter/Models/FilmRenderer.swift \
    LightMeter/Models/FrameRecord.swift -D DEBUG -D FILM_RENDERER_TEST tests/PreviewPhotoTests.swift -o "$test_dir/photo-tests"
"$test_dir/photo-tests" "$test_dir"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/PreviewAssist.swift \
    LightMeter/Models/ZoneMeteringReading.swift tests/FrameTimingTests.swift -o "$test_dir/timing-tests"
"$test_dir/timing-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/PreviewPhoto.swift LightMeter/Models/FilmRenderer.swift \
    LightMeter/Models/FrameRecord.swift LightMeter/Models/ReadingStore.swift \
    tests/ReadingStoreTests.swift -o "$test_dir/store-tests"
"$test_dir/store-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/FrameGeometry.swift tests/FrameGeometryTests.swift -o "$test_dir/geometry-tests"
"$test_dir/geometry-tests"
swiftc -D DEBUG -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/CameraMetrics.swift tests/CameraMetricsTests.swift -o "$test_dir/metrics-tests"
"$test_dir/metrics-tests"
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/ExposureCalculator.swift LightMeter/Models/ShutterMotion.swift tests/ShutterMotionTests.swift -o "$test_dir/shutter-motion-tests"
"$test_dir/shutter-motion-tests"
