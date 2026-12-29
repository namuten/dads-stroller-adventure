import json
from pathlib import Path

import numpy as np

from build_terrain import decode, height_at

T = {"cell": 10, "x0": 0, "z0": 0, "nx": 3, "nz": 2, "h": [0, 1, 2, 4, 6, 9]}


def test_decode():
    assert decode(np.array([[[128, 30, 128]]], dtype=np.uint8))[0, 0] == 30.5


def test_height_at_nodes_and_facets():
    assert height_at(T, 0, 0) == 0 and abs(height_at(T, 10, 10) - 6) < 1e-4
    assert height_at(T, 5, 0) == 0.5 and height_at(T, 5, 5) == 2.5  # 대각선 위 = (1+4)/2
    assert abs(height_at(T, -50, -50)) < 1e-9  # 밖은 가장자리 값


def test_terrain_file_is_gentle_on_route():
    root = Path(__file__).resolve().parents[3]
    t = json.loads((root / "data/terrain.json").read_text())
    pts = json.loads((root / "data/course.json").read_text())["points"]
    h = [height_at(t, *p) for p in pts]
    assert abs(h[0]) < 0.02 and len(t["h"]) == t["nx"] * t["nz"]
    assert max(abs(b - a) for a, b in zip(h, h[1:])) < 0.12  # 1m당 12% 미만
