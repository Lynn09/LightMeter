"""Audit upstream git objects without copying any upstream files into LightMeter."""
import argparse
from base64 import b64decode
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha1
import json
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
REPO = "andreavolpato/spektrafilm"
PIN = "3bb2c2d2801ff68b92019cf1dbcbb133d60832bc"
PROFILES = "src/spektrafilm/data/profiles/"


def require(condition, reason):
    if not condition:
        raise SystemExit("FAIL: " + reason)


def fetch(url):
    return subprocess.check_output(["curl", "-q", "--fail", "--silent", "--show-error",
                                    "--max-time", "25", "--retry", "1", url])


def check_upstream(entries, evidence, cached_tree):
    tree = json.loads(cached_tree.read_bytes() if cached_tree else fetch(f"https://api.github.com/repos/{REPO}/git/trees/{PIN}?recursive=1"))
    require(tree["sha"] == PIN and tree["truncated"] is False, "wrong or partial Git tree")
    blobs = {i["path"]: i["sha"] for i in tree["tree"] if i["type"] == "blob"}
    require(not any("velvia" in p.lower() and "50" in p for p in blobs if p.startswith(PROFILES)),
            "review newly found Velvia 50")
    profiles = {PROFILES + row["stock"] + ".json": row for row in entries if row["stock"]}
    objects = dict(evidence)
    objects.update({path: row["gitBlob"] for path, row in profiles.items()})

    for path in objects:
        require(blobs.get(path) == objects[path], path + " does not match Git tree")
    print("Verified 11 pinned Git blob IDs in the upstream tree.")
    if cached_tree:
        return

    def check(path):
        obj = json.loads(fetch(f"https://api.github.com/repos/{REPO}/git/blobs/{objects[path]}"))
        data = b64decode(obj["content"])
        digest = sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
        require(digest == objects[path], path + " content differs")
        if path in profiles:
            obj = json.loads(data)
            info = obj["info"]
            row = profiles[path]
            require(info["stock"] == row["stock"] and info["type"] == row["expectedType"],
                    path + " stock or type mismatch")
            require("CC BY-SA 4.0" in obj["metadata"]["license"], path + " license")
            return info["name"] + " / " + info["type"]
        return path

    with ThreadPoolExecutor(max_workers=4) as executor:
        for value in executor.map(check, objects):
            print("verified:", value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--tree", type=Path, help="check an existing GitHub recursive tree response offline")
    mode.add_argument("--online", action="store_true", help="verify pinned public GitHub blobs")
    args = parser.parse_args()
    manifest = json.loads((HERE / "manifest.json").read_text())
    require(manifest["commit"] == PIN and manifest["upstream"] == "https://github.com/" + REPO,
            "upstream pin")
    require(manifest["distributionApproved"] is False, "this audit cannot grant distribution rights")
    entries = manifest["candidates"]
    swift = (HERE.parents[2] / "LightMeter/Models/FilmPreset.swift").read_text()
    pairs = re.findall(r'iso:\s*(\d+),\s*packagingImageName:\s*"([^"]+)"', swift)
    require(len(entries) == len(pairs) == 8 and
            {e["assetKey"]: e["iso"] for e in entries} == {key: int(iso) for iso, key in pairs},
            "FilmPreset.swift mappings changed")
    present = [e for e in entries if e["stock"]]
    require(len(present) == len({e["stock"] for e in present}) == 7, "expected seven distinct profiles")
    for e in entries:
        name = e["assetKey"].removeprefix("film_pack_")
        if name == "velvia_50":
            require(e["stock"] is None and e["gitBlob"] is None and e["status"] == "not_found", name)
            continue
        model = "fujifilm_" if name.startswith(("velvia", "provia")) else "kodak_"
        require(e["stock"] == model + ("ektachrome_100" if name == "ektachrome" else name), name)
        require(re.fullmatch("[0-9a-f]{40}", e["gitBlob"]), name + " git blob")
    print("Local mappings verified: eight presets, seven candidates, one unavailable.")
    if args.online or args.tree:
        try:
            check_upstream(entries, manifest["evidenceGitBlobs"], args.tree)
        except subprocess.CalledProcessError as error:
            raise SystemExit("Upstream check incomplete: " + str(error)) from error
    print("Distribution remains unapproved.")


if __name__ == "__main__":
    main()
