#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
plutil -lint LightMeter/{en,zh-Hans}.lproj/{Localizable,InfoPlist}.strings
python3 - <<'PY'
import json, pathlib, re, subprocess
def strings(lang, name):
    path = pathlib.Path("LightMeter", lang + ".lproj", name + ".strings")
    result = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(path)]))
    assert len(result) == len(re.findall(r'^"', path.read_text(), flags=re.M)), f"Duplicate keys in {path}"
    return result
for table in ("Localizable", "InfoPlist"):
    en, zh = (strings(language, table) for language in ("en", "zh-Hans"))
    assert en.keys() == zh.keys(), en.keys() ^ zh.keys()
    for key, value in en.items():
        assert value and zh[key] and not re.search("[一-龥]", value), key
        pattern = r"%[+0-9.]*(@|lld|d|f|g)"
        assert re.findall(pattern, value) == re.findall(pattern, zh[key]), key
        if table == "Localizable":
            assert key == zh[key], key
    print(f"{table}: {len(en)} entries, matching localizations and placeholders")
PY
if [[ $# == 0 ]]; then exit 0; fi
id="$1"
work="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-localization.XXXXXX")"
trap 'rm -rf "$work"' EXIT
xcrun simctl bootstatus "$id" -b
xcodebuild -project LightMeter.xcodeproj -scheme LightMeter -configuration Debug \
    -destination "platform=iOS Simulator,id=$id" -derivedDataPath "$work/Build" build
xcrun simctl install "$id" "$work/Build/Build/Products/Debug-iphonesimulator/LightMeter.app"
mkdir "$work/Tests"
cp tests/C8Tests.swift "$work/Tests"
cd "$work"
cat >project.yml <<'YAML'
name: MeterQA
targets:
  MeterQA:
    type: bundle.ui-testing
    platform: iOS
    deploymentTarget: "16.0"
    sources: [Tests]
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: dev.local.MeterQA
schemes:
  MeterQA:
    build:
      targets:
        MeterQA: [test]
    test:
      targets: [MeterQA]
YAML
xcodegen generate
xcodebuild -project MeterQA.xcodeproj -scheme MeterQA -destination "platform=iOS Simulator,id=$id" \
    -derivedDataPath "$work/UITests" -parallel-testing-enabled NO test
