#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-invariants.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/MeterTokens.swift \
    LightMeter/Models/FilmPreset.swift \
    LightMeter/Models/ExposureCalculator.swift \
    LightMeter/Models/FrameGeometry.swift \
    tests/DesignAndReleaseInvariantsTests.swift \
    -o "$test_dir/design-invariants"
"$test_dir/design-invariants"

# Release mode: neither DEBUG nor SPEKTRAFILM_BETA defined
swiftc -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/FilmRenderer.swift \
    LightMeter/Models/FrameRecord.swift \
    tests/FilmRendererReleaseTests.swift \
    -o "$test_dir/renderer-release"
"$test_dir/renderer-release" "$test_dir/release-luts"

# Beta mode: SPEKTRAFILM_BETA + FILM_RENDERER_TEST (no DEBUG)
swiftc -D SPEKTRAFILM_BETA -D FILM_RENDERER_TEST -module-cache-path "$test_dir/module-cache" \
    LightMeter/Models/FilmRenderer.swift \
    LightMeter/Models/FrameRecord.swift \
    tests/FilmRendererReleaseTests.swift \
    -o "$test_dir/renderer-beta"
"$test_dir/renderer-beta" "$test_dir/beta-luts"
