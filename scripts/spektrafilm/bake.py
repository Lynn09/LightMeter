"""Bake local research cubes. Never bundles assets in the iOS project."""
import argparse
import hashlib
import json
from pathlib import Path

import colour
import numpy as np
from scipy.ndimage import map_coordinates

ROOT = Path(__file__).resolve().parents[2]
AUDIT = json.loads((ROOT / "doc/roadmap/spektrafilm/manifest.json").read_text())
SIZE = 33
STOCKS = {p["stock"]: p for p in AUDIT["candidates"]
          if p["stock"] and p["status"] in ("candidate", "confirm_emulsion")}


def check_profile(stock):
    import spektrafilm
    data = Path(spektrafilm.__file__).parent / "data"
    check_blob(data / "luts/spectral_upsampling/irradiance_xy_tc.npy", "7b81b9d23f8f4c599c6b2ae3d949e9a2d6f3c38a")
    check_blob(data / "profiles/kodak_portra_endura.json", "2f007f0ff276da104c4ca1fcb9f355558e64fb9a")
    expected = STOCKS[stock]["gitBlob"]
    return check_blob(data / "profiles" / (stock + ".json"), expected)


def check_blob(path, expected):
    content = path.read_bytes()
    digest = hashlib.sha1(b"blob %d\0" % len(content) + content).hexdigest()
    if digest != expected:
        raise ValueError(f"Unexpected input version: {path}")
    return digest


def lattice():
    b, g, r = np.indices((SIZE,) * 3)
    return np.stack([r, g, b], axis=-1) / (SIZE - 1)


def encode(values):
    if values.shape != (SIZE, SIZE, SIZE, 3) or not np.isfinite(values).all():
        raise ValueError("Invalid RGB table")
    rgba = np.ones((SIZE, SIZE, SIZE, 4), dtype="<f4")
    rgba[..., :3] = np.clip(values, 0, 1)
    return rgba.tobytes()


def sample(raw, inputs):
    cube = np.frombuffer(raw, dtype="<f4").reshape(SIZE, SIZE, SIZE, 4)
    coords = (inputs[:, ::-1] * (SIZE - 1)).T
    return np.stack([map_coordinates(cube[..., i], coords, order=1) for i in range(3)], axis=1)


def chart():
    # Independent off-grid RGB samples plus a neutral ramp, not a camera calibration.
    patches = np.random.default_rng(1234).random((240, 3))
    ramp = np.repeat(np.linspace(0, 1, 16)[:, None], 3, axis=1)
    return np.vstack((patches, ramp))


def validate(raw, expected):
    result = sample(raw, chart())
    def lab(rgb):
        return colour.XYZ_to_Lab(colour.sRGB_to_XYZ(rgb))
    errors = colour.delta_E(lab(result), lab(expected), method="CIE 2000")
    return {"deltaE00_mean": float(errors.mean()), "deltaE00_p95": float(np.percentile(errors, 95)),
            "deltaE00_max": float(errors.max()), "max_srgb_abs": float(np.abs(result - expected).max())}


def render(stock, rgb):
    from spektrafilm import init_params, simulate
    params = init_params(film_profile=stock, print_profile="kodak_portra_endura")
    params.debug.lut_mode = True
    params.camera.auto_exposure = False
    params.io.input_color_space = "sRGB"
    params.io.input_cctf_decoding = True
    params.io.output_color_space = "sRGB"
    params.io.output_cctf_encoding = True
    if params.film.info.type != STOCKS[stock]["expectedType"]:
        raise ValueError(f"Unexpected film type: {stock}")
    params.io.scan_film = params.film.is_positive
    image = simulate(rgb, params)
    if image.shape != rgb.shape or not np.isfinite(image).all():
        raise ValueError(f"Bad spectral reference for {stock}")
    return np.clip(image, 0, 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    output = args.directory.resolve()
    if output.is_relative_to(ROOT):
        parser.error("Use a local directory outside the repository")
    output.mkdir(parents=True, exist_ok=True)
    np.testing.assert_allclose(sample(encode(lattice()), chart()), chart(), atol=1e-6)
    for stock in STOCKS:
        blob = check_profile(stock)
        table = render(stock, lattice().reshape(SIZE, SIZE * SIZE, 3))
        raw = encode(table.reshape(SIZE, SIZE, SIZE, 3))
        reference = render(stock, chart().reshape(16, 16, 3)).reshape(-1, 3)
        report = dict(stock=stock, gitBlob=blob, commit=AUDIT["commit"],
                      approximate=STOCKS[stock]["status"] == "confirm_emulsion",
                      scanFilm=STOCKS[stock]["expectedType"] == "positive",
                      sha256=hashlib.sha256(raw).hexdigest(), **validate(raw, reference))
        if report["deltaE00_p95"] >= 1 or np.ptp(reference) < 0.1:
            raise ValueError(f"Check rendering and interpolation: {report}")
        print(json.dumps(report), flush=True)
        (output / (stock + ".json")).write_text(json.dumps(report, indent=2) + "\n")
        np.save(output / (stock + "-reference.npy"), reference)
        (output / (stock + ".bin")).write_bytes(raw)


if __name__ == "__main__":
    main()
