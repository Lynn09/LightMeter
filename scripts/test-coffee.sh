#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/LightMeter-coffee.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/Tests"
cp tests/Coffee.storekit tests/CoffeeTests.swift LightMeter/Views/{MeterStyleView,CoffeeSupportView}.swift "$work/Tests"
cd "$work"
cat >Host.swift <<'SWIFT'
import SwiftUI
@main struct Host: App {
    var body: some Scene { WindowGroup { Text("Local StoreKit test") } }
}
SWIFT
cat >project.yml <<'YAML'
name: TipTests
targets:
  Host:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources: [Host.swift]
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: local.LightMeter.Host
  TipTests:
    dependencies:
      - target: Host
    type: bundle.unit-test
    platform: iOS
    deploymentTarget: "17.0"
    sources: [Tests]
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: local.LightMeter.TipTests
schemes:
  TipTests:
    build:
      targets:
        TipTests: [test]
    test:
      targets: [TipTests]
YAML
xcodegen generate
xcodebuild -scheme TipTests -project TipTests.xcodeproj -destination "platform=iOS Simulator,id=${1:?Pass simulator UDID}" -derivedDataPath "$work/DerivedData" -parallel-testing-enabled NO test
