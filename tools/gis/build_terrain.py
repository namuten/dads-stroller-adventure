"""공개 지형 자료(AWS Terrain Tiles, 이 지역은 NASA SRTM 약 30m) → data/terrain.json (10m 격자 높이, 출발점 = 0).

SRTM은 건물·나무 높이가 섞인 잡음이 있어 가우시안(SMOOTH_M)으로 다듬는다. 타일은 data/osm/raw/terrain/에 캐시(git 제외).
높이 함수는 격자 칸을 (x+z = 일정) 대각선으로 나눈 삼각형 평면이다. build_map.py와 scripts/terrain.gd가 같은 식을 써야
도로·인도·차선이 서로 파묻히지 않는다.
"""
import json
import math
import urllib.request
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

from geo import Projector

ROOT = Path(__file__).resolve().parents[2]
CACHE = ROOT / "data/osm/raw/terrain"
URL = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
ZOOM = 15
CELL = 10
X0, X1, Z0, Z1 = -360, 830, -560, 400  # CELL의 배수 (원경 고리까지)
SMOOTH_M = 20.0


def decode(rgb: np.ndarray) -> np.ndarray:
    """terrarium PNG → 미터."""
    a = rgb.astype(float)
    return a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768


def pixel(lat: float, lon: float) -> tuple[float, float]:
    n = 2 ** ZOOM * 256
    return (lon + 180) / 360 * n, (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n


def height_at(t: dict, x: float, z: float) -> float:
    """격자 삼각형 평면 높이 (terrain.gd height와 같은 식)."""
    u = min(max((x - t["x0"]) / t["cell"], 0.0), t["nx"] - 1 - 1e-6)
    v = min(max((z - t["z0"]) / t["cell"], 0.0), t["nz"] - 1 - 1e-6)
    i, j = int(u), int(v)
    fx, fz = u - i, v - j
    h, n = t["h"], t["nx"]
    a, b, c, d = h[j * n + i], h[j * n + i + 1], h[(j + 1) * n + i], h[(j + 1) * n + i + 1]
    if fx + fz <= 1.0:
        return a + fx * (b - a) + fz * (c - a)
    return d + (1 - fx) * (c - d) + (1 - fz) * (b - d)


def _tile(x: int, y: int) -> np.ndarray:
    f = CACHE / f"{ZOOM}_{x}_{y}.png"
    if not f.exists():
        f.parent.mkdir(parents=True, exist_ok=True)
        urllib.request.urlretrieve(URL.format(z=ZOOM, x=x, y=y), f)
    return decode(np.asarray(Image.open(f).convert("RGB")))


def main() -> None:
    o = json.loads((ROOT / "data/osm/map_metadata.json").read_text())["origin"]
    proj = Projector(o["lat"], o["lon"])
    xs, zs = np.arange(X0, X1 + 1, CELL), np.arange(Z0, Z1 + 1, CELL)
    uv = np.array([[pixel(*proj.to_latlon(float(x), float(z))) for x in xs] for z in zs]) - 0.5
    lo, hi = np.floor(uv.min((0, 1)) / 256).astype(int), np.floor((uv.max((0, 1)) + 1) / 256).astype(int)
    img = np.vstack([np.hstack([_tile(x, y) for x in range(lo[0], hi[0] + 1)]) for y in range(lo[1], hi[1] + 1)])
    p = uv - lo * 256
    i, j = p[..., 1].astype(int), p[..., 0].astype(int)
    f, g = p[..., 1] - i, p[..., 0] - j
    h = (img[i, j] * (1 - f) + img[i + 1, j] * f) * (1 - g) + (img[i, j + 1] * (1 - f) + img[i + 1, j + 1] * f) * g
    h = gaussian_filter(h, SMOOTH_M / CELL, mode="nearest")
    t = {"cell": CELL, "x0": X0, "z0": Z0, "nx": len(xs), "nz": len(zs), "h": h.ravel().tolist(),
         "source": "AWS Terrain Tiles (NASA SRTM)", "estimated": True}
    base = height_at(t, 0.0, 0.0)
    t["h"] = [round(v - base, 2) for v in t["h"]]
    (ROOT / "data/terrain.json").write_text(json.dumps(t, separators=(",", ":")))
    pts = json.loads((ROOT / "data/course.json").read_text())["points"]
    r = [height_at(t, *q) for q in pts]
    s = [abs(r[k + 10] - r[k]) * 10 for k in range(len(r) - 10)]
    print(json.dumps({"route_min": min(r), "route_max": round(max(r), 1), "route_end": round(r[-1], 1), "max_slope_pct": round(max(s), 1)}))


if __name__ == "__main__":
    main()
