#!/bin/bash
# Side-load local research tables into an already installed Debug app, never a bundle.
set -euo pipefail
if [[ $# != 4 || ( "$1" != simulator && "$1" != device ) ]]; then
  echo "Usage: $0 simulator|device UDID bundle-id table-directory" >&2
  exit 2
fi
kind="$1"
id="$2"
bundle="$3"
source_dir="$4"
stage="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-local.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/LocalLUT"
profiles=(kodak_portra_400 fujifilm_velvia_100)
for extra in fujifilm_provia_100f kodak_ektachrome_100 kodak_portra_160 kodak_gold_200 kodak_ultramax_400; do
  if [[ -f "$source_dir/$extra.bin" ]]; then profiles+=("$extra"); fi
done
for profile in "${profiles[@]}"; do
  file="$source_dir/$profile.bin"
  if [[ ! -f "$file" || $(stat -f %z "$file") != $((33 * 33 * 33 * 4 * 4)) ]]; then
    echo "Missing or invalid 33³ RGBA float table: $file" >&2
    exit 1
  fi
  cp "$file" "$stage/LocalLUT/"
done
if [[ "$kind" == simulator ]]; then
  container="$(xcrun simctl get_app_container "$id" "$bundle" data)"
  mkdir -p "$container/Documents/LocalLUT"
  cp "$stage"/LocalLUT/*.bin "$container/Documents/LocalLUT/"
else
  xcrun devicectl device copy to --timeout 30 --device "$id" --domain-type appDataContainer \
    --domain-identifier "$bundle" --source "$stage/LocalLUT" --destination Documents/LocalLUT
fi
echo "Copied ${#profiles[@]} profiles. Relaunch the Debug app to load the local profiles."
