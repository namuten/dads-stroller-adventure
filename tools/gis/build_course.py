"""data/osm/*.geojson → data/course.json (게임이 읽는 코스 데이터).

실행: tools/gis/.venv/bin/python tools/gis/build_course.py
OSM에 없는 값(도로 폭, 인도 유무 등)은 기본값을 쓰고 map_metadata.json의 estimated에 남긴다.
"""
from __future__ import annotations

import json
import math
from pathlib import Path

from shapely.geometry import LineString, Point, shape

from course import (CROSSWALK_W, add_blends, cross_path, cross_section, crosswalk_section, resample, round_corners,
                    sections_from)

ROOT = Path(__file__).resolve().parents[2]
OSM = ROOT / "data" / "osm"
OUT = ROOT / "data" / "course.json"
CONFIG = Path(__file__).with_name("config.json")

ROAD_W = {"residential": 6.0, "service": 4.0, "living_street": 4.5, "tertiary": 9.0, "secondary": 14.0,
          "unclassified": 6.0, "primary": 18.0}
BIG_ROADS = {"tertiary", "secondary", "primary", "trunk"}
# 인도를 기본으로 두는 길 (service = 단지 진입로 등은 제외)
SIDEWALK_ROADS = BIG_ROADS | {"residential", "living_street", "unclassified"}
SIDEWALK_W = 3.5      # 게임용 기본 인도 폭 (레인 3개가 들어갈 최소)
ALONG_MIN = 8.0       # 경로와 이만큼 겹쳐야 "따라 걷는 길"
MIN_RUN = 5.0
BLEND = 6.0           # 레인 위치가 바뀔 때 옮겨 가는 거리 (m)


def load(name: str) -> list[dict]:
    p = OSM / f"{name}.geojson"
    return json.loads(p.read_text())["features"] if p.exists() else []


def osm_ref(f: dict) -> str:
    return f"{f['properties']['osm_type']}/{f['properties']['osm_id']}"


def road_width(props: dict, estimated: list, label: str) -> float:
    for key in ("width",):
        try:
            return float(str(props.get(key)).split()[0])
        except (TypeError, ValueError):
            pass
    try:
        return float(props["lanes"]) * 3.0
    except (KeyError, TypeError, ValueError):
        pass
    w = ROAD_W.get(props.get("highway"), 6.0)
    estimated.append(f"{label}: 도로 폭 {w}m (등급 {props.get('highway')} 기본값)")
    return w


def sidewalk_of(props: dict, estimated: list, label: str) -> tuple[str, float]:
    tag = props.get("sidewalk")
    if tag in ("no", "none"):
        return "none", 0.0
    try:
        sw = float(props["sidewalk:width"])
    except (KeyError, TypeError, ValueError):
        sw = SIDEWALK_W
    if tag in ("right", "left", "both"):
        return tag, sw
    if props.get("highway") in SIDEWALK_ROADS:
        # 걷는 길은 인도 위에서 시작·진행 (사용자 요청 2026-12-10). 태그가 없으니 추정값
        estimated.append(f"{label}: 인도 {sw}m (태그 없음, 기본값)")
        return "right", sw
    return "none", 0.0


def map_context(route: LineString, roads: list[dict], school, school_name: str, radius: float = 120.0) -> dict:
    """미니맵용 주변 도로(중심선+폭)와 랜드마크(학교 외곽선)."""
    area = route.buffer(radius)
    out_roads = []
    for f in roads:
        g = shape(f["geometry"]).intersection(area)
        for part in getattr(g, "geoms", [g]):
            if part.is_empty or part.geom_type != "LineString" or part.length < 3.0:
                continue
            pts = [[round(x, 1), round(z, 1)] for x, z in part.simplify(1.0).coords]
            out_roads.append({"pts": pts, "w": road_width(f["properties"], [], "")})
    marks = []
    if school is not None:
        ring = school.simplify(1.0).exterior.coords
        marks.append({"name": school_name, "poly": [[round(x, 1), round(z, 1)] for x, z in list(ring)[:-1]]})
    return {"roads": out_roads, "landmarks": marks}


def main() -> None:
    cfg = json.loads(CONFIG.read_text())
    meta_path = OSM / "map_metadata.json"
    meta = json.loads(meta_path.read_text())
    estimated: list[str] = []

    raw = LineString(load("route")[0]["geometry"]["coordinates"]).simplify(0.3)
    roads = load("roads")
    walks = load("sidewalks")
    crossings = load("crossings")
    areas = load("areas")
    buildings = load("buildings")

    # 1) 경로 1m마다 따라 걷는 길 찾기
    buf = raw.buffer(2.0)
    along = [f for f in roads if shape(f["geometry"]).intersection(buf).length >= ALONG_MIN]
    along_walk = [f for f in walks if shape(f["geometry"]).intersection(buf).length >= ALONG_MIN]
    runs: list[dict] = []
    s = 0.0
    while s <= raw.length:
        p = raw.interpolate(s)
        cand = [(shape(f["geometry"]).distance(p), "road", f) for f in along]
        cand += [(shape(f["geometry"]).distance(p), "walk", f) for f in along_walk]
        cand = [c for c in cand if c[0] < 1.5]
        key = ("walk", None) if not cand else (min(cand, key=lambda c: c[0])[1], min(cand, key=lambda c: c[0])[2])
        ref = osm_ref(key[1]) if key[1] else None
        if runs and runs[-1]["ref"] == ref:
            runs[-1]["to"] = s
        else:
            runs.append({"from": s, "to": s, "ref": ref, "kind": key[0], "f": key[1]})
        s += 1.0
    runs[-1]["to"] = raw.length
    for a, b in zip(runs[:-1], runs[1:]):
        b["from"] = a["to"] = (a["to"] + b["from"]) / 2
    merged: list[dict] = []
    for r in runs:
        if merged and r["to"] - r["from"] < MIN_RUN:
            merged[-1]["to"] = r["to"]
        else:
            merged.append(r)
    runs = merged

    def run_at(s_raw: float) -> dict:
        s_raw = min(max(s_raw, 0.0), raw.length)
        return next((r for r in runs if r["from"] <= s_raw <= r["to"]), runs[-1])

    # 2) 횡단보도 (OSM crossing + 사용자 확인 신호). 걷던 길을 건너면 "건너편으로 옮김"(switch)
    confirmed = set(cfg.get("signals_user_confirmed", {}).get("osm", []))
    along_refs = {osm_ref(f) for f in along}
    cws: list[dict] = []
    for f in crossings:
        g = shape(f["geometry"])
        if raw.distance(g) > 3.0:
            continue
        c_pt = g.centroid
        s_c = raw.project(c_pt)
        props = f["properties"]
        signal = (props.get("crossing") == "traffic_signals" or props.get("crossing:signals") == "yes"
                  or osm_ref(f) in confirmed)
        dup = next((c for c in cws if abs(c["s"] - s_c) < 5.0), None)
        if dup:
            dup["signal"] = dup["signal"] or signal
            continue
        near = sorted((r for r in roads if shape(r["geometry"]).distance(c_pt) < 6.0),
                      key=lambda r: shape(r["geometry"]).distance(c_pt))
        crossed = near[0] if near else None
        ref = osm_ref(crossed) if crossed else None
        switch = ref is not None and run_at(s_c - 5)["ref"] == ref == run_at(s_c + 5)["ref"]
        if switch:
            w = CROSSWALK_W + 2.0
        elif crossed:
            w = road_width(crossed["properties"], [], "")
        else:
            w = max(g.length, CROSSWALK_W) if g.geom_type == "LineString" else CROSSWALK_W
        cws.append({"s": s_c, "road_w": w, "signal": signal, "inferred": False, "switch": switch,
                    "pt": (c_pt.x, c_pt.y), "road_line": shape(crossed["geometry"]) if crossed else None,
                    "source": "user" if osm_ref(f) in confirmed else "osm"})
    # 태그 없이 큰 도로를 가로지르는 곳 → 추정 횡단보도
    for r in roads:
        if osm_ref(r) in along_refs or r["properties"].get("highway") not in BIG_ROADS:
            continue
        inter = shape(r["geometry"]).intersection(raw)
        for p in getattr(inter, "geoms", [inter]):
            if p.is_empty or p.geom_type != "Point":
                continue
            s_c = raw.project(p)
            if any(abs(c["s"] - s_c) < 10.0 for c in cws):
                continue
            cws.append({"s": s_c, "road_w": road_width(r["properties"], [], ""), "signal": False,
                        "inferred": True, "switch": False, "pt": (p.x, p.y),
                        "road_line": shape(r["geometry"]), "source": "inferred"})
            estimated.append(f"횡단보도 추정 s={s_c:.0f} ({osm_ref(r)} 교차, 태그 없음)")
    cws.sort(key=lambda c: c["s"])

    # 3) 걷는 쪽: switch 횡단보도마다 바뀜. 은행나무 길에서는 학교 쪽이 되도록 맞춘다
    school = next((shape(a["geometry"]) for a in areas if a["properties"].get("name") == cfg["school_name"]), None)
    flips = [c["s"] for c in cws if c["switch"]]
    def side_at(s_raw: float, first: str) -> str:
        n = sum(f < s_raw for f in flips)
        return first if n % 2 == 0 else ("left" if first == "right" else "right")

    first = "right"
    if school is not None:
        gk = [x for x in sections_from(raw, school, []) if x["type"] == "ginkgo"]
        if gk:
            g0 = max(gk, key=lambda x: x["to"] - x["from"])
            sm = (g0["from"] + g0["to"]) / 2
            p, q = raw.interpolate(sm), raw.interpolate(min(sm + 1.0, raw.length))
            fx, fz = q.x - p.x, q.y - p.y
            near = school.exterior.interpolate(school.exterior.project(p))
            school_right = (near.x - p.x) * (-fz) + (near.y - p.y) * fx > 0
            want = "right" if school_right else "left"
            if side_at(sm, "right") != want:
                first = "left"

    # 4) 조각(길 구간을 switch 지점에서 자른 것)마다 단면
    pieces: list[dict] = []
    seen_est: set[str] = set()
    for r in runs:
        cuts = [r["from"]] + [f for f in flips if r["from"] < f < r["to"]] + [r["to"]]
        props = r["f"]["properties"] if r["f"] else {}
        label = f"{props.get('name') or props.get('highway') or 'footway'} ({r['ref']})"
        for a, b in zip(cuts[:-1], cuts[1:]):
            side = side_at((a + b) / 2, first)
            est: list[str] = []
            if r["kind"] == "road":
                w = road_width(props, est, label)
                has_walk, sw = sidewalk_of(props, est, label)
                cs = cross_section(w, side if has_walk != "none" else ("left" if side == "left" else "none"),
                                   sw if has_walk != "none" else 0.0)
            else:
                cs = cross_section(0.0, "none", 2.0)
            for e in est:
                if e not in seen_est:
                    seen_est.add(e)
                    estimated.append(e)
            pieces.append({"from": a, "to": b, "cs": cs, "side": side, "ref": r["ref"]})

    # 5) 모퉁이 둥글게 → 1m 간격 중심선, s를 새 중심선 기준으로
    radius = max(max(abs(o) for o in pc["cs"]["lanes"] + [c["offset"] for c in pc["cs"]["car_lanes"]])
                 for pc in pieces) + 0.5
    pts = resample(LineString(round_corners(list(raw.coords), radius)), 1.0)
    route = LineString(pts)
    to_s = lambda s_raw: route.project(raw.interpolate(s_raw))  # noqa: E731
    for pc in pieces:
        pc["from"], pc["to"] = to_s(pc["from"]), to_s(pc["to"])
    pieces[0]["from"], pieces[-1]["to"] = 0.0, route.length
    for c in cws:
        c["s"] = to_s(c["s"])

    # 6) 구간
    sections = sections_from(route, school, cws)
    cw_of = dict(zip([i for i, x in enumerate(sections) if x["type"] == "crosswalk"], cws))

    # 7) 단면 목록
    def piece_at(sv: float) -> dict:
        return next((pc for pc in pieces if pc["from"] <= sv <= pc["to"]), pieces[-1])

    cw_ranges = [(x["from"], x["to"]) for x in sections if x["type"] == "crosswalk"]
    inside_cw = lambda v: any(a < v < b for a, b in cw_ranges)  # noqa: E731
    cuts = sorted({0.0, route.length} | {round(pc["from"], 2) for pc in pieces if not inside_cw(pc["from"])}
                  | {x for rng in cw_ranges for x in rng})
    cross: list[dict] = []
    for a, b in zip(cuts[:-1], cuts[1:]):
        if b - a < 1e-6:
            continue
        mid = (a + b) / 2
        si = next(i for i, x in enumerate(sections) if x["from"] <= mid <= x["to"])
        if sections[si]["type"] == "crosswalk":
            c = cw_of[si]
            before, after = piece_at(max(0.0, a - 0.5))["cs"], piece_at(min(route.length, b + 0.5))["cs"]
            if c["switch"]:
                entry = {"lanes": before["lanes"], "lanes_to": after["lanes"], "road": before["road"],
                         "sidewalk": None, "car_lanes": before["car_lanes"]}
            else:
                entry = {**crosswalk_section(), "lanes": before["lanes"], "keep": True}
        else:
            entry = dict(piece_at(mid)["cs"])
        cross.append({"from": round(a, 2), "to": round(b, 2), **entry})
    # 레인이 바뀌는 경계는 바뀌는 폭에 비례한 거리(최소 6m)에 걸쳐 부드럽게 옮겨 간다
    cross = add_blends(cross, BLEND, 2.0)

    # 8) 교차 차량 경로 (switch면 걷던 길의 차들이 지나간다)
    cross_paths = []
    for i, c in cw_of.items():
        if c["road_line"] is None:
            continue
        for d in (1, -1):
            cross_paths.append({"crosswalk": i, **cross_path(c["road_line"], c["pt"], d)})

    # 7) 어린이집
    end = route.coords[-1]
    kids = [b for b in buildings if b["properties"].get("amenity") in ("childcare", "kindergarten")]
    kid = min(kids, key=lambda b: shape(b["geometry"]).distance(Point(end))) if kids else None
    if kid:
        c = shape(kid["geometry"]).centroid
        look = route.interpolate(max(0.0, route.length - 15.0))
        kindergarten = {"x": round(c.x, 2), "z": round(c.y, 2),
                        "yaw": round(math.atan2(look.x - c.x, look.y - c.y), 4), "osm": osm_ref(kid)}
    else:
        kindergarten = {"x": end[0], "z": end[1], "yaw": 0.0, "osm": None}

    course = {
        "version": 1,
        "length": round(route.length, 2),
        "points": [[round(x, 3), round(z, 3)] for x, z in pts],
        "cross": cross,
        "sections": [{**sec, **({"source": cw_of[i]["source"], "switch": cw_of[i]["switch"]}
                                 if i in cw_of else {})} for i, sec in enumerate(sections)],
        "cross_paths": cross_paths,
        "kindergarten": kindergarten,
        "map": map_context(route, roads, school, cfg["school_name"]),
        "source": meta["source"],
    }
    OUT.write_text(json.dumps(course, ensure_ascii=False, separators=(",", ":")))
    meta["estimated"] = estimated
    meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2))
    print(json.dumps({"length": course["length"], "radius": round(radius, 2), "first_side": first,
                      "pieces": [(round(pc["from"]), round(pc["to"]), pc["ref"], pc["side"]) for pc in pieces],
                      "sections": [(x["type"], x["from"], x["to"], x["signal"]) for x in course["sections"]],
                      "cross": len(cross), "cross_paths": len(cross_paths), "kindergarten": kindergarten,
                      "estimated": estimated}, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
