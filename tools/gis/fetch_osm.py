"""OSM에서 등원 경로와 주변 지도 데이터를 받아 로컬 좌표 GeoJSON으로 저장한다.

실행: tools/gis/.venv/bin/python tools/gis/fetch_osm.py [--refresh]
출력: data/osm/{route,roads,sidewalks,buildings,crossings,areas}.geojson, map_metadata.json
원본 응답은 data/osm/raw/ 에 캐시되어 --refresh 없이는 다시 받지 않는다 (타일 서버 미사용).
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import shutil
from pathlib import Path

import osmnx as ox
import shapely
from shapely.geometry import LineString, mapping

from geo import Projector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "data" / "osm"
CONFIG = Path(__file__).with_name("config.json")

CAR_HIGHWAYS = {"motorway", "trunk", "primary", "secondary", "tertiary", "unclassified",
                "residential", "living_street", "service",
                "primary_link", "secondary_link", "tertiary_link"}
WALK_HIGHWAYS = {"footway", "pedestrian", "path", "steps", "cycleway"}
ROAD_TAGS = ["name", "highway", "width", "lanes", "sidewalk", "sidewalk:width", "oneway", "service"]
BUILDING_TAGS = ["name", "building", "height", "building:levels", "amenity"]
CROSSING_TAGS = ["highway", "footway", "crossing", "crossing:signals", "crossing_ref"]
POI_TAGS = {
    "shop": True, "office": True, "healthcare": True, "craft": True,
    "amenity": ["cafe", "restaurant", "fast_food", "bank", "pharmacy", "clinic", "dentist", "doctors", "hospital",
                "post_office", "police", "fire_station", "library", "community_centre", "place_of_worship",
                "kindergarten", "childcare", "school", "fuel", "bar", "pub", "ice_cream", "social_facility",
                "veterinary", "bicycle_rental", "parking"],
    "leisure": ["fitness_centre", "sports_centre"],
}
POI_KEYS = ["name", "shop", "amenity", "office", "healthcare", "craft", "leisure", "brand"]
FEATURE_TAGS = {
    "highway": True, "building": True, "footway": True,
    "leisure": ["park", "playground", "pitch", "garden"],
    "landuse": ["grass", "recreation_ground", "village_green"],
    "amenity": ["school", "childcare", "kindergarten"],
    "natural": ["tree", "tree_row", "wood", "scrub"],
}


def find_start_node(G, spec: str) -> int:
    """'auto:A×B' → A, B 이름을 가진 길이 만나는 노드."""
    a, b = spec.removeprefix("auto:").split("×")
    for n in G.nodes:
        names: set[str] = set()
        for _, _, d in list(G.in_edges(n, data=True)) + list(G.out_edges(n, data=True)):
            nm = d.get("name")
            names.update(nm if isinstance(nm, list) else [nm] if nm else [])
        if a in names and b in names:
            return n
    raise SystemExit(f"start corner not found: {spec}")


def route_line(G, nodes: list[int]) -> LineString:
    coords: list[tuple[float, float]] = []
    for u, v in zip(nodes[:-1], nodes[1:]):
        data = min(G.get_edge_data(u, v).values(), key=lambda d: d["length"])
        if "geometry" in data:
            pts = list(data["geometry"].coords)
        else:
            pts = [(G.nodes[u]["x"], G.nodes[u]["y"]), (G.nodes[v]["x"], G.nodes[v]["y"])]
        # 간선 방향이 u→v가 아니면 뒤집는다
        ux, uy = G.nodes[u]["x"], G.nodes[u]["y"]
        if (pts[0][0] - ux) ** 2 + (pts[0][1] - uy) ** 2 > (pts[-1][0] - ux) ** 2 + (pts[-1][1] - uy) ** 2:
            pts.reverse()
        coords.extend(pts if not coords else pts[1:])
    return LineString(coords)  # (lon, lat)


def clean(v):
    if v is None:
        return None
    if isinstance(v, float) and v != v:  # NaN
        return None
    if isinstance(v, list):
        return ";".join(str(x) for x in v)
    return v


def write_layer(name: str, features: list[dict], written: list[str]) -> None:
    path = OUT / f"{name}.geojson"
    if not features:
        path.unlink(missing_ok=True)
        return
    path.write_text(json.dumps({"type": "FeatureCollection", "features": features}, ensure_ascii=False))
    written.append(path.name)


def feature(geom, props: dict) -> dict:
    return {"type": "Feature", "geometry": mapping(geom), "properties": {k: v for k, v in props.items() if v is not None}}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--refresh", action="store_true", help="캐시를 지우고 다시 받기")
    args = ap.parse_args()
    cfg = json.loads(CONFIG.read_text())

    raw = OUT / "raw"
    if args.refresh and raw.exists():
        shutil.rmtree(raw)
    raw.mkdir(parents=True, exist_ok=True)
    ox.settings.cache_folder = str(raw)
    ox.settings.use_cache = True
    ox.settings.requests_timeout = 120

    G = ox.graph_from_point(tuple(cfg["center"]), dist=cfg["graph_dist_m"], network_type="walk")
    start = find_start_node(G, cfg["start"])
    end_lat, end_lon = cfg["end"]
    end = ox.distance.nearest_nodes(G, end_lon, end_lat)
    nodes = ox.routing.shortest_path(G, start, end, weight="length")
    # 실제 등원 경로(사용자 지도 캡처)는 첫 꺾임점에서 시작한다 — 그 앞 구간은 잘라낸다
    trim = cfg.get("start_trim_m", 0)
    if trim > 0:
        acc = 0.0
        for i, (u, v) in enumerate(zip(nodes[:-1], nodes[1:])):
            if acc >= trim - 5:
                break
            acc += min(d["length"] for d in G.get_edge_data(u, v).values())
        nodes = nodes[i:]
        start = nodes[0]
    line_ll = route_line(G, nodes)
    # 도착점(어린이집 좌표)까지 마지막 한 걸음
    line_ll = LineString(list(line_ll.coords) + [(end_lon, end_lat)])

    s_lat, s_lon = G.nodes[start]["y"], G.nodes[start]["x"]
    proj = Projector(s_lat, s_lon)
    to_local = lambda geom: shapely.transform(geom, proj.lonlat_array_to_local)  # noqa: E731

    route = to_local(line_ll)
    buffer_local = route.buffer(cfg["buffer_m"])
    buffer_ll = shapely.transform(buffer_local, proj.local_array_to_lonlat)

    gdf = ox.features_from_polygon(buffer_ll, FEATURE_TAGS)
    gdf = gdf.reset_index()
    # 가게·기관 (이름 있는 것만) — 간판용
    pois = []
    try:
        pg = ox.features_from_polygon(buffer_ll, POI_TAGS).reset_index()
    except Exception as e:  # noqa: BLE001  (결과 없음 등)
        print("poi fetch skipped:", e)
        pg = None
    if pg is not None:
        for _, row in pg.iterrows():
            name = clean(row.get("name"))
            if not name:
                continue
            g = to_local(row.geometry)
            pt = g if g.geom_type == "Point" else g.representative_point()
            pois.append(feature(pt, {"osm_type": row["element"], "osm_id": int(row["id"]),
                                     **{k: clean(row.get(k)) for k in POI_KEYS},
                                     "on_building": g.geom_type != "Point"}))

    roads, walks, buildings, crossings, areas = [], [], [], [], []
    for _, row in gdf.iterrows():
        geom = to_local(row.geometry)
        g = lambda k: clean(row.get(k))  # noqa: E731
        hw = g("highway")
        props_id = {"osm_type": row["element"], "osm_id": int(row["id"])}
        if geom.geom_type in ("Polygon", "MultiPolygon"):
            if g("building"):
                buildings.append(feature(geom, {**props_id, **{k: g(k) for k in BUILDING_TAGS}}))
                continue
            kind = g("amenity") or g("leisure") or g("landuse") or g("natural")
            if kind:
                areas.append(feature(geom, {**props_id, "kind": kind, "name": g("name")}))
            continue
        if geom.geom_type == "Point":
            if hw in ("crossing", "traffic_signals") or g("crossing"):
                crossings.append(feature(geom, {**props_id, **{k: g(k) for k in CROSSING_TAGS}}))
            elif g("natural") == "tree":
                areas.append(feature(geom, {**props_id, "kind": "tree"}))
            continue
        if geom.geom_type in ("LineString", "MultiLineString"):
            if g("footway") == "crossing":
                crossings.append(feature(geom, {**props_id, **{k: g(k) for k in CROSSING_TAGS}}))
            elif hw in CAR_HIGHWAYS:
                roads.append(feature(geom, {**props_id, **{k: g(k) for k in ROAD_TAGS}}))
            elif hw in WALK_HIGHWAYS:
                walks.append(feature(geom, {**props_id, **{k: g(k) for k in ROAD_TAGS + ["footway"]}}))
            elif g("natural") == "tree_row":
                areas.append(feature(geom, {**props_id, "kind": "tree_row"}))

    OUT.mkdir(parents=True, exist_ok=True)
    written: list[str] = []
    write_layer("route", [feature(route, {"length_m": round(route.length, 1)})], written)
    write_layer("roads", roads, written)
    write_layer("sidewalks", walks, written)
    write_layer("buildings", buildings, written)
    write_layer("crossings", crossings, written)
    write_layer("areas", areas, written)
    write_layer("pois", pois, written)

    meta = {
        "origin": {"lat": s_lat, "lon": s_lon},
        "local_crs": proj.crs,
        "data_crs": cfg["crs"],
        "axes": "x = east (m), z = -north (m); Godot coordinates",
        "fetched_at": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "source": "© OpenStreetMap contributors, ODbL 1.0 — https://www.openstreetmap.org/copyright",
        "start_node": int(start),
        "start_rule": cfg["start"],
        "end": {"lat": end_lat, "lon": end_lon},
        "route_length_m": round(route.length, 1),
        "buffer_m": cfg["buffer_m"],
        "files": written,
        "counts": {"roads": len(roads), "sidewalks": len(walks), "buildings": len(buildings),
                   "crossings": len(crossings), "areas": len(areas), "pois": len(pois)},
        "estimated": [],
    }
    (OUT / "map_metadata.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2))
    print(json.dumps({k: meta[k] for k in ("route_length_m", "counts", "files")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
