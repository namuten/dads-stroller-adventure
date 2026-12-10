"""data/osm/*.geojson → data/osm/preview.png (경로·건물·횡단보도·은행나무 구간 확인용)."""
from __future__ import annotations

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib import font_manager
from shapely.geometry import shape

ROOT = Path(__file__).resolve().parents[2]
OSM = ROOT / "data" / "osm"
CFG = json.loads(Path(__file__).with_name("config.json").read_text())
GINKGO_DIST = 30.0


def layer(name: str) -> list[tuple]:
    p = OSM / f"{name}.geojson"
    if not p.exists():
        return []
    return [(shape(f["geometry"]), f["properties"]) for f in json.loads(p.read_text())["features"]]


def plot_geom(ax, g, **kw):
    if g.geom_type in ("Polygon", "MultiPolygon"):
        for poly in getattr(g, "geoms", [g]):
            x, z = poly.exterior.xy
            ax.fill(x, [-v for v in z], **kw)
    elif g.geom_type in ("LineString", "MultiLineString"):
        for ln in getattr(g, "geoms", [g]):
            x, z = ln.xy
            ax.plot(x, [-v for v in z], **kw)
    elif g.geom_type == "Point":
        ax.plot(g.x, -g.y, **kw)


def ginkgo_part(route, areas):
    school = [g for g, p in areas if p.get("name") == CFG["school_name"]]
    if not school:
        return None, None
    return school[0], route.intersection(school[0].buffer(GINKGO_DIST))


def main() -> None:
    for f in font_manager.findSystemFonts():
        if "AppleSDGothicNeo" in f or "AppleGothic" in f:
            font_manager.fontManager.addfont(f)
            plt.rcParams["font.family"] = font_manager.FontProperties(fname=f).get_name()
            plt.rcParams["axes.unicode_minus"] = False
            break
    route = layer("route")[0][0]
    areas = layer("areas")
    fig, ax = plt.subplots(figsize=(16, 12), dpi=100)
    for g, p in areas:
        color = {"school": "#f3e3c0", "childcare": "#ffc0cb"}.get(p.get("kind"), "#cfe8c0")
        plot_geom(ax, g, color=color, zorder=1)
    for g, p in layer("roads"):
        plot_geom(ax, g, color="#888888", linewidth=3, zorder=2)
    for g, p in layer("sidewalks"):
        plot_geom(ax, g, color="#c9a27a", linewidth=1.5, linestyle="--", zorder=3)
    for i, (g, p) in enumerate(layer("buildings")):
        has_h = "height" in p or "building:levels" in p
        plot_geom(ax, g, color="#6b8fb5" if has_h else "#b7c4d1", alpha=0.9, zorder=4)
        c = g.centroid
        label = p.get("building:levels", "?") + "F" if has_h else ""
        ax.text(c.x, -c.y, f"B{i}\n{label}", fontsize=6, ha="center", va="center", zorder=5)
    school, gpart = ginkgo_part(route, areas)
    plot_geom(ax, route, color="#d62728", linewidth=2.5, zorder=6)
    if gpart is not None and not gpart.is_empty:
        plot_geom(ax, gpart, color="#ffcc00", linewidth=7, alpha=0.8, zorder=5)
    for g, p in layer("crossings"):
        signal = p.get("highway") == "traffic_signals" or p.get("crossing") in ("traffic_signals",) \
            or p.get("crossing:signals") == "yes"
        if g.geom_type == "Point":
            plot_geom(ax, g, marker="s", markersize=8, color="#e41a1c" if signal else "#ffffff",
                      markeredgecolor="black", zorder=7)
        else:
            plot_geom(ax, g, color="white", linewidth=4, zorder=7)
    sx, sz = route.coords[0]
    ex, ez = route.coords[-1]
    ax.plot(sx, -sz, "o", color="green", markersize=14, zorder=8)
    ax.annotate("출발", (sx, -sz), xytext=(8, 8), textcoords="offset points", fontsize=14, color="green")
    ax.plot(ex, -ez, "*", color="magenta", markersize=22, zorder=8)
    ax.annotate("다솔어린이집", (ex, -ez), xytext=(8, 8), textcoords="offset points", fontsize=14, color="magenta")
    meta = json.loads((OSM / "map_metadata.json").read_text())
    glen = gpart.length if gpart is not None else 0
    ax.set_title(f"등원 경로 {meta['route_length_m']}m  ·  노란색 = 은행나무 구간(학교 {GINKGO_DIST:.0f}m 이내, {glen:.0f}m)  ·  "
                 "■빨강 = 신호 횡단보도, □흰색 = 신호 없음  ·  진한 파랑 = 층수 정보 있음", fontsize=12)
    ax.set_aspect("equal")
    ax.set_xlabel("동쪽 (m)")
    ax.set_ylabel("북쪽 (m)")
    ax.grid(alpha=0.3)
    ax.text(0.99, 0.01, "Map data © OpenStreetMap contributors", transform=ax.transAxes, ha="right", fontsize=9)
    fig.tight_layout()
    fig.savefig(OSM / "preview.png")
    print("ginkgo m:", round(glen, 1))


if __name__ == "__main__":
    main()
