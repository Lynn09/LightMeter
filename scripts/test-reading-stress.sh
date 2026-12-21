#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-reading-stress.XXXXXX")"
trap 'rm -rf "$work"' EXIT
swiftc -O -module-cache-path "$work/cache" \
    LightMeter/Models/{ExposureCalculator,PreviewPhoto,FilmRenderer,FrameRecord,ReadingStore}.swift \
    tests/ReadingStressTests.swift -o "$work/stress"
# Each invocation starts a new process with no retained images or in-memory index.
for phase in save verify empty; do
    "$work/stress" "$phase" "$work"
done
