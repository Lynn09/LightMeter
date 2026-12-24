#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
import json
import pathlib
import plistlib
import re
import subprocess
import sys

ROOT = pathlib.Path.cwd()
errors = []

def check(cond, msg):
    if not cond:
        errors.append(msg)

# 1. Git hygiene: tracked files must not include build/user/LUT/nested-repo artifacts.
tracked = subprocess.check_output(["git", "ls-files"], text=True).splitlines()
bad_tracked = []
for f in tracked:
    parts = pathlib.Path(f).parts
    if (
        f.endswith(".DS_Store")
        or "DerivedData" in parts
        or "xcuserdata" in parts
        or f.endswith(".xcuserstate")
        or f.endswith(".bin")
        or (len(parts) > 1 and parts[-1] == ".git")
    ):
        bad_tracked.append(f)
check(not bad_tracked, f"Forbidden tracked files: {bad_tracked}")

# 2. Xcode project <-> Disk Swift parity
pbx_path = ROOT / "LightMeter.xcodeproj/project.pbxproj"
pbx = pbx_path.read_text()
disk_swift = sorted(p.name for p in (ROOT / "LightMeter").rglob("*.swift"))
# Extract only PBXSourcesBuildPhase files list
sources_match = re.search(
    r'/\* Begin PBXSourcesBuildPhase section \*/(.*?)/\* End PBXSourcesBuildPhase section \*/',
    pbx,
    re.S,
)
check(sources_match is not None, "Missing PBXSourcesBuildPhase section in project.pbxproj")
if sources_match:
    files_block = re.search(r'files = \((.*?)\);', sources_match.group(1), re.S)
    check(files_block is not None, "Missing files list in PBXSourcesBuildPhase")
    pbx_swift = sorted(set(re.findall(r'/\* ([^/*]+\.swift) in Sources \*/', files_block.group(1)))) if files_block else []
    disk_only = sorted(set(disk_swift) - set(pbx_swift))
    pbx_only = sorted(set(pbx_swift) - set(disk_swift))
    check(not disk_only, f"Swift files on disk missing from pbxproj Sources: {disk_only}")
    check(not pbx_only, f"Swift files in pbxproj Sources missing on disk: {pbx_only}")

# 3. Config / Info.plist parity
info = plistlib.loads((ROOT / "LightMeter/Info.plist").read_bytes())
project_yml = (ROOT / "project.yml").read_text()

yml_display = re.search(r'CFBundleDisplayName:\s*"?([^"\n]+)"?', project_yml)
yml_short = re.search(r'CFBundleShortVersionString:\s*"?([^"\n]+)"?', project_yml)
yml_ver = re.search(r'CFBundleVersion:\s*"?([^"\n]+)"?', project_yml)
yml_bundle = re.search(r'PRODUCT_BUNDLE_IDENTIFIER:\s*([^\s\n]+)', project_yml)
yml_team = re.search(r'DEVELOPMENT_TEAM:\s*([^\s\n]+)', project_yml)
yml_target = re.search(r'deploymentTarget:\s*"?([^"\n]+)"?', project_yml)

check(info.get("CFBundleDisplayName") == "latent", f"Info.plist CFBundleDisplayName != latent: {info.get('CFBundleDisplayName')}")
check(bool(info.get("NSCameraUsageDescription", "").strip()), "Info.plist NSCameraUsageDescription is empty")
if yml_display:
    check(info.get("CFBundleDisplayName") == yml_display.group(1).strip(), "DisplayName mismatch between Info.plist and project.yml")
if yml_short:
    check(str(info.get("CFBundleShortVersionString")) == yml_short.group(1).strip(), "CFBundleShortVersionString mismatch between Info.plist and project.yml")
if yml_ver:
    check(str(info.get("CFBundleVersion")) == yml_ver.group(1).strip(), "CFBundleVersion mismatch between Info.plist and project.yml")

pbx_bundles = set(re.findall(r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);', pbx))
pbx_teams = set(re.findall(r'DEVELOPMENT_TEAM = ([^;]+);', pbx))
pbx_targets = set(re.findall(r'IPHONEOS_DEPLOYMENT_TARGET = ([^;]+);', pbx))
if yml_bundle:
    check(pbx_bundles == {yml_bundle.group(1).strip()}, f"PRODUCT_BUNDLE_IDENTIFIER mismatch: pbx={pbx_bundles}, yml={yml_bundle.group(1).strip()}")
if yml_team:
    check(pbx_teams == {yml_team.group(1).strip()}, f"DEVELOPMENT_TEAM mismatch: pbx={pbx_teams}, yml={yml_team.group(1).strip()}")
if yml_target:
    check(yml_target.group(1).strip() == "16.0", f"project.yml deploymentTarget != 16.0: {yml_target.group(1).strip()}")
check(pbx_targets == {"16.0"}, f"pbxproj IPHONEOS_DEPLOYMENT_TARGET != {{'16.0'}}: {pbx_targets}")

# 4. Dark mode & camera preview invariants
app_src = (ROOT / "LightMeter/LightMeterApp.swift").read_text()
style_src = (ROOT / "LightMeter/Views/MeterStyleView.swift").read_text()
preview_src = (ROOT / "LightMeter/Views/CameraPreviewView.swift").read_text()
cam_src = (ROOT / "LightMeter/Managers/CameraManager.swift").read_text()
check(".preferredColorScheme(.dark)" in app_src, "LightMeterApp.swift missing .preferredColorScheme(.dark)")
check(".preferredColorScheme(.dark)" in style_src, "MeterStyleView.swift missing .preferredColorScheme(.dark)")
check("videoGravity = .resizeAspectFill" in preview_src, "CameraPreviewView.swift missing videoGravity = .resizeAspectFill")
check("captureDevicePointConverted(fromLayerPoint:" in (preview_src + cam_src), "Missing captureDevicePointConverted(fromLayerPoint:) in camera preview/manager")

# 5. Metering / simulation isolation
for rel in [
    "LightMeter/Models/ExposureCalculator.swift",
    "LightMeter/Models/CameraMeteringReading.swift",
    "LightMeter/Models/ZoneMeteringReading.swift",
    "LightMeter/ViewModels/MeteringViewModel.swift",
]:
    src = (ROOT / rel).read_text()
    check("FilmRenderer" not in src and "ScanCorrection" not in src, f"Metering isolation violated in {rel}")

# 6. SpektraFilm Beta/Release & license compliance
lightmeter_forbidden = [
    str(p.relative_to(ROOT))
    for p in (ROOT / "LightMeter").rglob("*")
    if p.is_file() and p.suffix in {".bin", ".py"}
]
check(not lightmeter_forbidden, f"Forbidden .bin/.py files inside LightMeter/: {lightmeter_forbidden}")

# Parse XCBuildConfiguration blocks in project.pbxproj
config_blocks = re.findall(
    r'[0-9A-F]{24} /\* (Debug|Beta|Release) \*/ = \{\s*isa = XCBuildConfiguration;\s*buildSettings = \{(.*?)\};\s*name = \1;\s*\};',
    pbx,
    re.S,
)
release_blocks = [settings for name, settings in config_blocks if name == "Release"]
beta_blocks = [settings for name, settings in config_blocks if name == "Beta"]
check(len(release_blocks) >= 2, "Expected project and target Release build configurations")
check(len(beta_blocks) >= 2, "Expected project and target Beta build configurations")
for settings in release_blocks:
    check("SPEKTRAFILM_BETA" not in settings, "Release buildSettings must not contain SPEKTRAFILM_BETA")
check(
    any(
        re.search(r'SWIFT_ACTIVE_COMPILATION_CONDITIONS = .*SPEKTRAFILM_BETA', s)
        and re.search(r'SPEKTRAFILM_BETA_LUT_DIR = "";', s)
        for s in beta_blocks
    ),
    "Beta target buildSettings must define SPEKTRAFILM_BETA and SPEKTRAFILM_BETA_LUT_DIR = \"\"",
)

phase_match = re.search(
    r'name = "Copy Beta Film LUTs";(.*?)\};',
    pbx,
    re.S,
)
check(phase_match is not None, "Missing 'Copy Beta Film LUTs' build phase in project.pbxproj")
if phase_match:
    script = phase_match.group(1)
    check('rm -rf \\"$dest\\"' in script, "Copy Beta Film LUTs must always run rm -rf \"$dest\"")
    check('\\"$CONFIGURATION\\" != \\"Beta\\"' in script, "Copy Beta Film LUTs must guard CONFIGURATION != Beta")
    check("33 * 33 * 33 * 4 * 4" in script, "Copy Beta Film LUTs must validate 33^3 RGBA float32 byte size")
    check("SPEKTRAFILM_BETA_INCLUDE_APPROXIMATE" in script, "Copy Beta Film LUTs must gate approximate kodak_ektachrome_100 behind SPEKTRAFILM_BETA_INCLUDE_APPROXIMATE")

# Guard checks in MainMeteringView.swift
main_lines = (ROOT / "LightMeter/Views/MainMeteringView.swift").read_text().splitlines()
active_conds = []
for idx, line in enumerate(main_lines, 1):
    s = line.strip()
    if s.startswith("#if "):
        active_conds.append(s[4:].strip())
    elif s.startswith("#elseif "):
        if active_conds:
            active_conds[-1] = s[8:].strip()
    elif s.startswith("#else"):
        if active_conds:
            active_conds[-1] = f"not({active_conds[-1]})"
    elif s.startswith("#endif"):
        if active_conds:
            active_conds.pop()
    else:
        if "FilmSimulationLicenseView" in s or "胶片模拟与许可" in s:
            check(any("SPEKTRAFILM_BETA" in c for c in active_conds), f"MainMeteringView.swift:{idx} must be guarded by #if SPEKTRAFILM_BETA (got {active_conds})")
        if "DiagnosticsView(" in s:
            check(any(c == "DEBUG" for c in active_conds), f"MainMeteringView.swift:{idx} DiagnosticsView must be guarded by #if DEBUG (got {active_conds})")

# 7. StoreKit Coffee Tip contract
coffee_src = (ROOT / "LightMeter/Views/CoffeeSupportView.swift").read_text()
m_pid = re.search(r'productID\s*=\s*"([^"]+)"', coffee_src)
storekit = json.loads((ROOT / "tests/Coffee.storekit").read_text())
products = storekit.get("products", [])
check(m_pid is not None, "Missing productID in CoffeeSupportView.swift")
check(not storekit.get("subscriptionGroups"), "Coffee.storekit must have no subscriptionGroups")
check(len(products) == 1, f"Expected 1 product in Coffee.storekit, got {len(products)}")
if m_pid and products:
    check(products[0].get("productID") == m_pid.group(1), f"Coffee productID mismatch: code={m_pid.group(1)} storekit={products[0].get('productID')}")
    check(products[0].get("type") == "Consumable", f"Coffee product must be Consumable, got {products[0].get('type')}")

# 8. project.pbxproj structural integrity (catches duplicate 24-hex object IDs & dangling refs)
pbx_lint = subprocess.run(["plutil", "-lint", str(pbx_path)], capture_output=True, text=True)
check(pbx_lint.returncode == 0, f"plutil -lint failed on project.pbxproj: {pbx_lint.stderr.strip() or pbx_lint.stdout.strip()}")
from collections import Counter
obj_defs = re.findall(r'^\t\t([0-9A-F]{24})(?: /\*.*?\*/)? = \{', pbx, re.M)
dup_ids = sorted(k for k, v in Counter(obj_defs).items() if v > 1)
check(not dup_ids, f"Duplicate 24-hex object IDs in project.pbxproj: {dup_ids}")
defined_ids = set(obj_defs)
build_file_ids = set(re.findall(r'^\t\t([0-9A-F]{24})(?: /\*.*?\*/)? = \{isa = PBXBuildFile;', pbx, re.M))
for ref in re.findall(r'fileRef = ([0-9A-F]{24})', pbx):
    check(ref in defined_ids, f"Dangling fileRef in project.pbxproj: {ref}")
if sources_match:
    files_block = re.search(r'files = \((.*?)\);', sources_match.group(1), re.S)
    if files_block:
        for bid in re.findall(r'([0-9A-F]{24})\s*/\*', files_block.group(1)):
            check(bid in build_file_ids, f"Dangling PBXSourcesBuildPhase build file ID in project.pbxproj: {bid}")

# 9. Local Markdown link integrity in README.md and AGENTS.md
for md_name in ("README.md", "AGENTS.md"):
    md_path = ROOT / md_name
    if not md_path.exists():
        continue
    md_text = md_path.read_text()
    for target in re.findall(r'\]\(([^)#]+)(?:#[^)]*)?\)', md_text):
        target = target.strip()
        if target.startswith(("http://", "https://", "mailto:", "file://")):
            continue
        check((ROOT / target).exists(), f"Broken local link in {md_name}: {target}")

# 10. Forbid release-stripped bare assert() calls in host test suites (use precondition/fatalError)
for test_file in sorted((ROOT / "tests").glob("*.swift")):
    for idx, line in enumerate(test_file.read_text().splitlines(), 1):
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        if re.search(r'(?<![A-Za-z0-9_.])assert\(', line):
            errors.append(f"Bare assert() stripped in -O builds found at {test_file.relative_to(ROOT)}:{idx}")

if errors:
    for err in errors:
        print(f"LINT FAIL: {err}", file=sys.stderr)
    sys.exit(1)

print("lint-repo checks passed")
PY

python3 doc/roadmap/spektrafilm/audit.py
bash scripts/test-localization.sh
