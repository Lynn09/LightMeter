#!/bin/bash
set -euo pipefail
dir="${1:?Pass the directory containing both local LUTs}"
dir="$(cd "$dir" && pwd)"
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-films.XXXXXX")"
trap 'rm -rf "$work"' EXIT
ln -s "$dir" "$work/LocalLUT"
swiftc -D DEBUG -D FILM_RENDERER_TEST -module-cache-path "$work/cache" \
  LightMeter/Models/{ExposureCalculator,PreviewPhoto,FilmRenderer,FrameRecord}.swift \
  tests/LocalFilmTests.swift -o "$work/verify"
"$work/verify" "$work"
