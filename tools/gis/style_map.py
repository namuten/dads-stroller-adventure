"""건물 모습 확인 지도(위에서 본 그림): 외벽 색으로 칠하고, 사진으로 맞춘 건물은 굵은 테두리 + 사진 시각.

실행: tools/gis/.venv/bin/python tools/gis/style_map.py <출력.png>
출발점 주변이 보이므로 그림은 저장소 밖에 둔다(커밋하지 않음).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from shapely.geometry import LineString, Polygon  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
WALL_RGB = {"brick_red": "#8a3b2c", "brick_brown": "#6e4a36", "tile_white": "#e8e6df", "tile_sky": "#bcd8e6",
            "stone_beige": "#d8c9ae", "stone_pink": "#d9aa9c", "paint_blue": "#6f86c9", "panel_terracotta": "#9e452e",
            "concrete_grey": "#9da1a3", "apt_white": "#f2f2ef", "paint_yellow": "#e3c15a"}


def main(out: Path) -> None:
    chunks = json.loads((ROOT / "data" / "osm" / "mesh_input.json").read_text())["chunks"]
    table = {e["id"]: e for e in json.loads((ROOT / "data" / "building_styles.json").read_text())}
    course = json.loads((ROOT / "data" / "course.json").read_text())
    fig, ax = plt.subplots(figsize=(14, 10), dpi=110)
    for c in chunks:
        for b in c["layers"].get("buildings", []):
            st = b.get("style", {})
            poly = Polygon(b["poly"])
            xs, zs = poly.exterior.xy
            photo = st.get("source") == "user-photo"
            ax.fill(xs, [-z for z in zs], color=WALL_RGB.get(st.get("wall"), "#cccccc"),
                    ec="black" if photo else "#777777", lw=2.0 if photo else 0.4)
            g = st.get("ground")
            if g in ("shop", "pilotis"):
                p = poly.representative_point()
                ax.text(p.x, -p.y, "S" if g == "shop" else "P", fontsize=6, ha="center", va="center")
    line = LineString(course["points"])
    ax.plot(*zip(*[(x, -z) for x, z in line.coords]), color="#2f6fe0", lw=2)
    for s in range(0, int(line.length), 50):
        p = line.interpolate(s)
        ax.text(p.x, -p.y, f"s{s}", color="#2f6fe0", fontsize=7)
    ax.set_aspect("equal")
    ax.set_title("건물 모습 (굵은 테두리 = 사진 확인, S = 1층 가게, P = 필로티)", fontname="AppleGothic")
    fig.tight_layout()
    fig.savefig(out)
    print(f"saved {out} (photo matches: {len(table)})")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
