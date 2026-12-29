"""OSM GeoJSON + course.json → Blender 입력(mesh_input.json)과 소품 위치(props.json).

실행: tools/gis/.venv/bin/python tools/gis/mesh_input.py
좌표: x = 동, z = −북 (Godot). 폴리곤은 구멍 없는 단순 다각형, (x, z) 평면에서 반시계.
OSM에 없는 것(은행나무, 가로등, 빈 블록의 채움 건물)은 source "game"으로 표시한다.
"""
from __future__ import annotations

import json
import math
import random
import statistics
from pathlib import Path

from shapely import affinity
from shapely.geometry import LineString, MultiPolygon, Point, Polygon, box, shape
from shapely.geometry.polygon import orient
from shapely.ops import unary_union
from shapely.validation import make_valid

ROOT = Path(__file__).resolve().parents[2]
OSM = ROOT / "data" / "osm"

HEIGHT_DEFAULT = {"apartment": 45.0, "school": 15.0, "commercial": 9.0, "house": 7.0, "other": 6.0}
KIND_OF = {"apartments": "apartment", "school": "school", "kindergarten": "school", "university": "school",
           "commercial": "commercial", "retail": "commercial", "office": "commercial",
           "house": "house", "detached": "house", "residential": "house", "semidetached_house": "house"}
GREEN_KINDS = {"park", "garden", "grass", "village_green", "recreation_ground", "wood", "scrub"}
DIRT_KINDS = {"pitch", "playground"}
CHILDCARE = {"childcare", "kindergarten"}
CROSSWALK_W = 4.0
GINKGO_STEP = 7.5
LAMP_STEP = 30.0
SIDEWALK_W = 3.5


# ---------- 코스 보조 ----------

class CourseGeom:
    def __init__(self, course: dict):
        self.c = course
        self.line = LineString(course["points"])

    def pos(self, s: float, off: float = 0.0) -> tuple[float, float]:
        s = min(max(s, 0.0), self.line.length)
        p = self.line.interpolate(s)
        fx, fz = self.fwd(s)
        return (p.x - fz * off, p.y + fx * off)

    def fwd(self, s: float) -> tuple[float, float]:
        a = self.line.interpolate(max(0.0, s - 0.5))
        b = self.line.interpolate(min(self.line.length, s + 0.5))
        dx, dz = b.x - a.x, b.y - a.y
        n = math.hypot(dx, dz) or 1.0
        return (dx / n, dz / n)

    def clear_of_lanes(self, p, s: float, margin: float = 0.6, window: float = 20.0) -> bool:
        """p가 s 근처 플레이어 레인(보간 포함)에서 margin 이상 떨어져 있나 — 모퉁이 안쪽 확인용."""
        t = max(0.0, s - window)
        while t <= min(self.line.length, s + window):
            e = self.cross(t)
            for o in e["lanes"] + e.get("lanes_to", []):
                if math.dist(p, self.pos(t, o)) < margin:
                    return False
            t += 0.5
        return True

    def cross(self, s: float) -> dict:
        for e in self.c["cross"]:
            if e["from"] <= s <= e["to"]:
                return e
        return self.c["cross"][-1]


def _walk_sign(e: dict) -> float:
    if e.get("sidewalk"):
        return 1.0 if sum(e["sidewalk"]) > 0 else -1.0
    return 1.0 if e["lanes"][0] > 0 else -1.0


def _yaw_to(src, dst) -> float:
    """Godot: 앞(+Z)이 dst를 보게 하는 Y 회전."""
    return round(math.atan2(dst[0] - src[0], dst[1] - src[1]), 4)


def _prop(kind, p, yaw, source, **extra) -> dict:
    return {"kind": kind, "x": round(p[0], 3), "z": round(p[1], 3), "yaw": yaw, "source": source, **extra}


def edge_offsets(e: dict) -> tuple[float, float]:
    """(걷는 쪽 소품 오프셋, 반대쪽 소품 오프셋): 걷는 쪽은 인도 바깥 끝 너머, 반대쪽은 차도 가장자리 길가."""
    w = _walk_sign(e)
    half = e["road"][1] if e.get("road") else 1.5
    walk_edge = max(abs(v) for v in e["sidewalk"]) if e.get("sidewalk") else half + 0.7
    return (w * (walk_edge + 0.3), -w * (half + 0.6))


# ---------- 소품 ----------

def ginkgo_props(course: dict) -> list[dict]:
    cg = CourseGeom(course)
    out = []
    for sec in course["sections"]:
        if sec["type"] != "ginkgo":
            continue
        s = sec["from"] + 1.0
        while s <= sec["to"] - 1.0 + 1e-9:
            e = cg.cross(s)
            if e.get("road"):
                for off in edge_offsets(e):
                    p = cg.pos(s, off)
                    if cg.clear_of_lanes(p, s):
                        out.append(_prop("ginkgo", p, round((s * 1.7) % (2 * math.pi), 3), "game"))
            s += GINKGO_STEP
    return out


def signal_props(course: dict) -> list[dict]:
    cg = CourseGeom(course)
    out = []
    for i, sec in enumerate(course["sections"]):
        if sec["type"] != "crosswalk" or not sec.get("signal"):
            continue
        e = cg.cross(sec["from"] + 0.01)
        if sec.get("switch") and e.get("road"):
            a = 1.0 if e["lanes"][0] > 0 else -1.0
            half = e["road"][1] + 0.4
            # 출발 쪽 기둥은 횡단보도 뒤, 도착 쪽 기둥은 앞 → 기다리는 레인과 겹치지 않음
            p1 = cg.pos(sec["to"] + 1.5, a * half)
            p2 = cg.pos(sec["from"] - 1.5, -a * half)
        else:
            o = e["lanes"][0] + (1.0 if e["lanes"][0] > 0 else -1.0)
            p1 = cg.pos(sec["from"] - 1.0, o)
            p2 = cg.pos(sec["to"] + 1.0, o)
        out.append(_prop("signal", p1, _yaw_to(p1, p2), "game", crosswalk=i))
        out.append(_prop("signal", p2, _yaw_to(p2, p1), "game", crosswalk=i))
    return out


def lamp_props(course: dict, avoid: list[dict]) -> list[dict]:
    cg = CourseGeom(course)
    out = []
    for sec in course["sections"]:
        if sec["type"] != "street":
            continue
        s = sec["from"] + 5.0
        while s <= sec["to"] - 5.0:
            e = cg.cross(s)
            if e.get("road") and e["road"][1] >= 3.5 and "lanes_to" not in e:
                for off in edge_offsets(e):
                    p = cg.pos(s, off)
                    if cg.clear_of_lanes(p, s) and all(math.dist(p, (a["x"], a["z"])) > 4.0 for a in avoid):
                        out.append(_prop("lamp", p, _yaw_to(p, cg.pos(s, 0.0)), "game"))
            s += LAMP_STEP
    return out


# ---------- 간판 ----------

SIGN_CATS = {
    "mart": {"convenience", "supermarket", "grocery", "department_store", "greengrocer", "butcher"},
    "food": {"restaurant", "fast_food", "cafe", "bar", "pub", "ice_cream", "bakery", "coffee"},
    "beauty": {"hairdresser", "beauty", "nail_salon", "cosmetics"},
    "church": {"place_of_worship"},
    "public": {"fire_station", "police", "post_office", "library", "community_centre"},
    "health": {"pharmacy", "clinic", "dentist", "doctors", "hospital"},
}
SIGN_SKIP = {"school", "kindergarten", "childcare", "bicycle_rental", "parking", "fuel"}
SIGN_MAX_DIST = 50.0   # 길에서 이보다 먼 가게는 간판 안 붙임
SIGN_BUILDING = 12.0   # 이 안에 건물이 있으면 그 벽에 붙임
SIGN_H = 3.2           # 1층 간판 높이 (m)


def _sign_cat(p: dict) -> str | None:
    vals = {p.get(k) for k in ("shop", "amenity", "office", "healthcare", "craft", "leisure") if p.get(k)}
    if vals & SIGN_SKIP:
        return None
    for cat, keys in SIGN_CATS.items():
        if vals & keys:
            return cat
    return "etc"


def _sign_width(text: str) -> float:
    return round(min(6.0, max(1.8, 0.45 * len(text) + 0.8)), 2)


def poi_signs(pois: list[dict], buildings: list, course: dict) -> list[dict]:
    """가게(OSM 이름 있는 POI)마다 간판: 가까운 건물의 길 쪽 벽에, 없으면 기둥 간판."""
    cg = CourseGeom(course)
    out: list[dict] = []
    seen: list[tuple[str, tuple]] = []
    for f in pois:
        p = f["properties"]
        name = (p.get("name") or "").strip()
        cat = _sign_cat(p)
        if not name or cat is None:
            continue
        pt = shape(f["geometry"])
        pt = pt if pt.geom_type == "Point" else pt.representative_point()
        if cg.line.distance(pt) > SIGN_MAX_DIST:
            continue
        if any(n == name and math.dist(xy, (pt.x, pt.y)) < 10.0 for n, xy in seen):
            continue
        seen.append((name, (pt.x, pt.y)))
        q = cg.line.interpolate(cg.line.project(pt))
        w = _sign_width(name)
        near = sorted((b for b in buildings if b.distance(pt) <= SIGN_BUILDING), key=lambda b: b.distance(pt))
        if near:
            ring = near[0].exterior
            d = ring.project(q)
            for _ in range(8):  # 같은 벽의 다른 간판과 겹치면 벽을 따라 옮긴다
                e = ring.interpolate(d)
                if all(math.dist((e.x, e.y), (o["x"], o["z"])) >= (w + o["w"]) / 2 + 0.3 for o in out):
                    break
                d = (d + w * 0.6 + 0.3) % ring.length
            # 바깥쪽(길 쪽) 법선: 벽 방향에 수직, 길 쪽을 향하게
            a, b = ring.interpolate(max(0.0, d - 0.3)), ring.interpolate(min(ring.length, d + 0.3))
            tx, tz = b.x - a.x, b.y - a.y
            n = math.hypot(tx, tz) or 1.0
            nx, nz = -tz / n, tx / n
            if (q.x - e.x) * nx + (q.y - e.y) * nz < 0:
                nx, nz = -nx, -nz
            pos = (e.x + nx * 0.15, e.y + nz * 0.15)
            out.append({"kind": "sign", "text": name, "cat": cat, "x": round(pos[0], 3), "z": round(pos[1], 3),
                        "yaw": round(math.atan2(nx, nz), 4), "h": SIGN_H, "w": w, "pole": False, "source": "osm"})
        else:
            out.append({"kind": "sign", "text": name, "cat": cat, "x": round(pt.x, 3), "z": round(pt.y, 3),
                        "yaw": _yaw_to((pt.x, pt.y), (q.x, q.y)), "h": 2.6, "w": w, "pole": True, "source": "osm"})
    return out


# ---------- 도로명 표지판 ----------

STREET_SIGN_START_SKIP = 20.0  # 출발 교차로(집 근처)에는 세우지 않음 (사용자 결정 2026-12-14)
STREET_SIGN_REACH = 15.0       # 경로에서 이 안의 도로 교점만 교차로로 봄. 이 안의 교점끼리는 한 교차로
STREET_SIGN_ALONG = 8.0        # 경로와 이만큼 겹치면 "걷는 도로"
STREET_SIGN_CLEAR = 1.5        # 가로등·신호등·은행나무·간판과 떨어질 최소 거리
STREET_SIGN_VIEW_BACK = 24.0   # 이만큼 앞(다가오는 쪽)에서 판이 보여야 함
STREET_SIGN_CROWN = 1.8        # 은행나무 잎 반지름(시선 가림 판정)
STREET_SIGN_ROOM = 3.5         # 이만큼까지는 다른 소품과 멀수록 좋은 자리 (은행나무 잎이 판을 덜 가림)
STREET_SIGN_WALK_OUT = 0.6     # 걷는 쪽 기둥을 소품 줄(인도 끝 +0.3m)보다 더 바깥으로
STREET_SIGN_H = 2.5            # 맨 아래 판의 아래 끝 높이 (m, 추정)


def _plate_w(text: str) -> float:
    return round(0.26 * len(text) + 0.95, 2)


def street_name_signs(course: dict, roads: list[dict], road_area, buildings=(), avoid=()) -> list[dict]:
    """buildings: 기둥이 0.5m 안에 들어가면 안 되는 도형(건물·담장 선). avoid: 다른 소품(x, z, kind — "ginkgo"는 시선 가림 판정에도 씀).

    경로를 따라 걷는 도로와 이름이 다른 도로가 만나는 교차로마다 도로명판 기둥 하나.

    이름 없는 도로, 출발 교차로(s < STREET_SIGN_START_SKIP)는 뺀다. 판 글자는 OSM name 그대로(건물번호 없음).
    판은 도로마다 1장, 그 도로와 나란히. 위 판 = 새로 만나는 길, 아래 판 = 지금 걷는 길.
    """
    cg = CourseGeom(course)
    line = cg.line
    buf = line.buffer(2.0)
    named = [(f, shape(f["geometry"])) for f in roads if (f["properties"].get("name") or "").strip()]
    walked = [(f, g) for f, g in named if g.intersection(buf).length >= STREET_SIGN_ALONG]
    hits = []
    for fa, ga in walked:
        na = fa["properties"]["name"].strip()
        for fb, gb in named:
            if fb["properties"]["name"].strip() == na:
                continue
            inter = ga.intersection(gb)
            for q in getattr(inter, "geoms", [inter]):
                if q.is_empty:
                    continue
                q = q if q.geom_type == "Point" else q.representative_point()
                if line.distance(q) <= STREET_SIGN_REACH:
                    hits.append((line.project(q), q, [(fa, ga), (fb, gb)]))
    hits.sort(key=lambda h: h[0])
    groups: list[list] = []
    for h in hits:
        if groups and h[0] - groups[-1][0][0] <= STREET_SIGN_REACH:
            groups[-1].append(h)
        else:
            groups.append([h])

    out: list[dict] = []
    for grp in groups:
        s_j = sum(h[0] for h in grp) / len(grp)
        if s_j < STREET_SIGN_START_SKIP:
            continue
        jx = sum(h[1].x for h in grp) / len(grp)
        jz = sum(h[1].y for h in grp) / len(grp)
        J = Point(jx, jz)
        by_name: dict[str, tuple] = {}
        refs: set[str] = set()
        for h in grp:
            for f, g in h[2]:
                nm = f["properties"]["name"].strip()
                refs.add(f"{f['properties']['osm_type']}/{f['properties']['osm_id']}")
                if nm not in by_name or g.distance(J) < by_name[nm].distance(J):
                    by_name[nm] = g
        before = line.interpolate(max(0.0, s_j - 8.0))
        cur = min(walked, key=lambda w: w[1].distance(before))[0]["properties"]["name"].strip()
        order = sorted(n for n in by_name if n != cur) + ([cur] if cur in by_name else [])
        approach = line.interpolate(max(0.0, s_j - 15.0))
        plates = []
        for nm in order:
            g = by_name[nm]
            d = g.project(J)
            a, b = g.interpolate(max(0.0, d - 1.0)), g.interpolate(min(g.length, d + 1.0))
            tx, tz = b.x - a.x, b.y - a.y
            n = math.hypot(tx, tz) or 1.0
            nx, nz = -tz / n, tx / n
            if (approach.x - jx) * nx + (approach.y - jz) * nz < 0:  # 앞면이 다가오는 쪽을 보게
                nx, nz = -nx, -nz
            plates.append({"text": nm, "yaw": round(math.atan2(nx, nz), 4), "w": _plate_w(nm)})

        steps = [4.0 + i for i in range(13)]  # 4~16m, 1m 간격
        # 다가오면서 보이도록 교차로 앞(걷는 쪽 → 건너편 길가)을 먼저, 그다음 교차로 뒤.
        # 교차로 VIEW_BACK m 앞 가운데 레인에서 본 시선이 은행나무 잎에 가리는 자리는 뺀다.
        # 한 묶음 안에서는 다른 소품과 가장 먼 자리(최대 STREET_SIGN_ROOM까지)
        tiers = [[(s_j - d, 0) for d in steps], [(s_j - d, 1) for d in steps],
                 [(s_j + d, 0) for d in steps], [(s_j + d, 1) for d in steps]]
        sv = max(0.0, s_j - STREET_SIGN_VIEW_BACK)
        viewer = cg.pos(sv, cg.cross(sv)["lanes"][1])
        trees = [Point(o["x"], o["z"]) for o in avoid if o.get("kind") == "ginkgo"]
        spot = None
        for need_view in (True, False):
            for tier in tiers:
                best = None
                for s, side in tier:
                    if not 0.0 <= s <= line.length:
                        continue
                    off = edge_offsets(cg.cross(s))[side]
                    if side == 0:  # 걷는 쪽: 인도 바깥 끝 +0.9m (학교 담장 선 +0.3m과 겹치지 않게)
                        off += math.copysign(STREET_SIGN_WALK_OUT, off)
                    p = cg.pos(s, off)
                    pt = Point(p)
                    room = min((math.dist(p, (o["x"], o["z"])) for o in avoid), default=STREET_SIGN_ROOM)
                    if need_view:
                        sight = LineString([viewer, p])
                        if any(sight.distance(tr) < STREET_SIGN_CROWN for tr in trees):
                            continue
                    if (room >= STREET_SIGN_CLEAR and cg.clear_of_lanes(p, s, margin=0.8)
                            and road_area.distance(pt) >= 0.3 and all(bg.distance(pt) >= 0.5 for bg in buildings)):
                        score = round(min(room, STREET_SIGN_ROOM), 1)
                        if best is None or score > best[0]:
                            best = (score, p)
                if best is not None:
                    spot = best[1]
                    break
            if spot is not None:
                break
            print(f"경고: s={s_j:.0f} 도로명판이 은행나무에 안 가리는 자리가 없어 가려도 세움")
        if spot is None:
            print(f"경고: s={s_j:.0f} 도로명판 자리를 못 찾음 ({', '.join(order)})")
            continue
        out.append({"kind": "street_sign", "x": round(spot[0], 3), "z": round(spot[1], 3), "yaw": 0.0,
                    "s": round(s_j, 1), "h": STREET_SIGN_H, "plates": plates, "osm": sorted(refs),
                    "name_source": "osm", "source": "game", "estimated": True})
    return out


# ---------- 학교 ----------

ELEMENTARY_H = 14.0  # 4층


def style_school(records: list[dict], school_poly) -> list[dict]:
    """초등학교 부지 안 건물 → kind "elementary"(크림색 벽·초록 창틀), 높이 태그 없으면 4층."""
    out = []
    for r in records:
        if school_poly is not None and r["geom"].representative_point().within(school_poly):
            r = {**r, "kind": "elementary", "height": ELEMENTARY_H if r["estimated"] else r["height"]}
        out.append(r)
    return out


FENCE_CLEAR = 0.3  # 담장은 인도 바깥 끝에서 이만큼 더 밖에


def _band_edge(e: dict, side: float) -> float:
    """s 단면에서 side(+1 오른쪽/−1 왼쪽) 쪽 걷는 길 띠(차도·인도·레인)의 바깥 끝 |offset|."""
    edge = e["road"][1] if e.get("road") else 1.5
    same = lambda vs: [abs(v) for v in vs if v * side > 0]  # noqa: E731
    sw = e.get("sidewalk") or []
    # 지도 메시는 간선도로 양쪽에 인도를 깔므로, 걷지 않는 쪽도 같은 폭의 인도가 있다고 본다
    edge = max([edge] + same(sw) + ([edge + abs(abs(sw[1]) - abs(sw[0]))] if sw else []))
    lanes = same(e["lanes"] + (e.get("lanes_to") or []))
    return max([edge] + [v + 0.5 for v in lanes])


def push_out_of_band(line: LineString, cg: "CourseGeom", clear: float = FENCE_CLEAR, step: float = 0.5) -> LineString:
    """추정 도로 폭·인도 안으로 들어온 선의 점을 그 띠 바깥 끝 + clear로 옮긴다 (건물 clipped와 같은 이유)."""
    out = []
    n = max(1, int(math.ceil(line.length / step)))
    for i in range(n + 1):
        p = line.interpolate(line.length * i / n)
        s = cg.line.project(p)
        if 0.0 < s < cg.line.length:
            c = cg.line.interpolate(s)
            fx, fz = cg.fwd(s)
            off = (p.x - c.x) * -fz + (p.y - c.y) * fx
            side = 1.0 if off >= 0 else -1.0
            edge = _band_edge(cg.cross(s), side) + clear
            if abs(off) < edge:
                p = Point(cg.pos(s, side * edge))
        out.append((p.x, p.y))
    return LineString(out).simplify(0.05)


def school_fence(school_poly, course: dict, gate_s: float, gap: float = 6.0, reach: float = 25.0):
    """길에서 reach 안의 학교 경계 = 담장(선 목록), gate_s에서 가장 가까운 경계점 = 교문(gap만큼 비움).
    경계가 걷는 길 띠(추정 차도·인도) 안이면 띠 바깥으로 밀어낸 선을 쓴다 — 교문도 같은 선 기준."""
    from shapely.ops import linemerge, nearest_points
    cg = CourseGeom(course)
    near = school_poly.exterior.intersection(cg.line.buffer(reach))
    parts = [ln for ln in getattr(near, "geoms", [near]) if ln.geom_type == "LineString"]
    if not parts:
        return [], None
    merged = linemerge(parts)
    pushed = unary_union([push_out_of_band(ln, cg) for ln in getattr(merged, "geoms", [merged])])
    g = cg.pos(gate_s)
    e = nearest_points(pushed, Point(g))[0]
    fence_geom = pushed.difference(e.buffer(gap / 2))
    fence = [ln for ln in getattr(fence_geom, "geoms", [fence_geom]) if ln.geom_type == "LineString" and ln.length > 0.5]
    gate = {"x": round(e.x, 3), "z": round(e.y, 3), "yaw": _yaw_to((e.x, e.y), g), "w": gap}
    return fence, gate


# ---------- 건물 ----------

def building_height(props: dict) -> tuple[float, str, bool]:
    kind = KIND_OF.get(props.get("building"), "other")
    try:
        return float(str(props["height"]).split()[0]), kind, False
    except (KeyError, TypeError, ValueError):
        pass
    try:
        return float(props["building:levels"]) * 3.0, kind, False
    except (KeyError, TypeError, ValueError):
        pass
    return HEIGHT_DEFAULT[kind], kind, True


def building_records(features: list[dict]) -> list[dict]:
    out = []
    for f in features:
        p = f["properties"]
        if p.get("amenity") in CHILDCARE:
            continue  # 도착 어린이집은 Godot에서 따로 세운다
        h, kind, est = building_height(p)
        try:
            floors = int(float(p.get("building:levels")))
        except (TypeError, ValueError):
            floors = 0
        name = (p.get("name") or "").strip()
        out.append({"geom": shape(f["geometry"]), "height": h, "kind": kind, "estimated": est, "source": "osm",
                    "id": f"osm:{p.get('osm_id')}", "floors": floors, "name": name, "use_code": None,
                    "structure": None, "year": None, "is_apt": kind == "apartment"})
    return out


def walking_corridor(course: dict, margin: float = 1.0, step: float = 0.5):
    """플레이어 레인(보간 포함)이 지나는 띠 + margin."""
    cg = CourseGeom(course)
    pts = []
    s = 0.0
    while s <= cg.line.length:
        e = cg.cross(s)
        span = e["to"] - e["from"]
        t = (s - e["from"]) / span if span > 0 else 0.0
        for i, o in enumerate(e["lanes"]):
            if e.get("lanes_to"):
                o = o + (e["lanes_to"][i] - o) * min(max(t, 0.0), 1.0)
            pts.append(cg.pos(s, o))
        s += step
    from shapely.geometry import MultiPoint
    return MultiPoint(pts).buffer(margin)


def clip_buildings(records: list[dict], corridor) -> list[dict]:
    """추정 도로 폭 때문에 걷는 길에 걸친 실제 건물은 그 부분만 잘라낸다 (clipped: true)."""
    out = []
    for r in records:
        g = r["geom"]
        if g.intersects(corridor):
            g = g.difference(corridor)
            if g.is_empty:
                continue
            r = {**r, "geom": g, "clipped": True}
        out.append(r)
    return out


# ---------- 국토부 GIS건물통합정보 (data/buildings_kr, extract_buildings.py) ----------

# 건축물 용도 코드 → kind. 5자리 먼저, 없으면 앞 2자리
USE_KIND = {"02001": "apartment", "01": "house", "02": "house", "03": "commercial", "04": "commercial",
            "07": "commercial", "14": "commercial", "10": "school"}
OVERLAP = 0.3


def _use_kind(code: str | None) -> str:
    if not code:
        return "other"
    return USE_KIND.get(code[:5]) or USE_KIND.get(code[:2]) or "other"


def molit_records(features: list[dict]) -> list[dict]:
    """국토부 건물 → 레코드. 높이 = 지상층수 × 3m, 층수 없으면 종류 기본값(estimated)."""
    out = []
    for f in features:
        p = f["properties"]
        kind = _use_kind(p.get("use_code"))
        floors = int(p.get("floors") or 0)
        h, est = (floors * 3.0, False) if floors > 0 else (HEIGHT_DEFAULT[kind], True)
        out.append({"geom": make_valid(shape(f["geometry"])), "height": h, "kind": kind, "estimated": est,
                    "source": "molit", "floors": floors, "id": p.get("id"), "use_code": p.get("use_code"),
                    "structure": p.get("structure"), "year": p.get("year"), "is_apt": bool(p.get("is_apt")),
                    "name": p.get("name")})
    return out


def _overlap(a, b) -> float:
    return a.intersection(b).area if a.intersects(b) else 0.0


def merge_osm(vw: list[dict], osm: list[dict], overlap: float = OVERLAP) -> list[dict]:
    """국토부 건물 + 어떤 국토부 건물과도 (겹친 면적 / OSM 면적) < overlap인 OSM 건물."""
    keep = [o for o in osm if o["geom"].area > 0
            and sum(_overlap(o["geom"], v["geom"]) for v in vw) / o["geom"].area < overlap]
    return vw + keep


def drop_daycare(records: list[dict], kid_geoms: list, overlap: float = OVERLAP) -> list[dict]:
    """도착 어린이집과 (겹친 면적 / 건물 면적) ≥ overlap인 건물을 뺀다 — 어린이집은 Godot이 따로 세운다."""
    return [r for r in records
            if r["geom"].area == 0 or sum(_overlap(r["geom"], k) for k in kid_geoms) / r["geom"].area < overlap]


def alignment_offsets(vw: list[dict], osm: list[dict], iou: float = 0.7) -> list[float]:
    """같은 건물로 볼 만한(IoU ≥ iou) 국토부–OSM 쌍의 중심 거리. 한 덩어리가 여러 동을 덮는 쌍은 뺀다."""
    out = []
    for o in osm:
        for v in vw:
            a = _overlap(o["geom"], v["geom"])
            if a > 0 and a / o["geom"].union(v["geom"]).area >= iou:
                out.append(o["geom"].centroid.distance(v["geom"].centroid))
    return out


def apply_styles(records: list[dict], table: dict) -> list[dict]:
    """건물마다 모습(style)을 붙인다: 사진 표(building_styles.json)가 먼저, 없으면 데이터 규칙.
    OSM 아파트 이름이 숫자(동 번호)면 규칙으로 label을 붙인다. 표의 id가 데이터에 없으면 경고만."""
    from building_style import style_for
    ids = {str(r.get("id")) for r in records}
    for k in table:
        if k not in ids:
            print(f"경고: building_styles.json의 id {k}가 건물 데이터에 없음 — 무시")
    out = []
    for r in records:
        s = style_for(r, table)
        name = r.get("name") or ""
        if "label" not in s and r.get("source") == "osm" and r.get("kind") == "apartment" and name.isdigit():
            s["label"] = name
        out.append({**r, "style": s})
    return out


def label_props(records: list[dict], course: dict) -> list[dict]:
    """style.label(동 번호 등) → 길 쪽 벽 맨 위 2m 아래 글자 소품."""
    cg = CourseGeom(course)
    out = []
    for r in records:
        text = r.get("style", {}).get("label")
        if not text:
            continue
        g = max(_polys(r["geom"]), key=lambda q: q.area)
        ring = g.exterior
        q = cg.line.interpolate(cg.line.project(g.centroid))
        d = ring.project(q)
        e = ring.interpolate(d)
        a, b = ring.interpolate(max(0.0, d - 0.3)), ring.interpolate(min(ring.length, d + 0.3))
        tx, tz = b.x - a.x, b.y - a.y
        n = math.hypot(tx, tz) or 1.0
        nx, nz = -tz / n, tx / n
        if (q.x - e.x) * nx + (q.y - e.y) * nz < 0:
            nx, nz = -nx, -nz
        out.append({"kind": "label", "text": text, "x": round(e.x + nx * 0.2, 3), "z": round(e.y + nz * 0.2, 3),
                    "yaw": round(math.atan2(nx, nz), 4), "h": round(float(r["height"]) - 2.0, 2),
                    "source": r["style"]["source"]})
    return out


def write_credit(data_dir: Path, credit: str | None) -> None:
    """Godot이 OSM 출처 다음에 그릴 추가 출처(data/map_credit.json). 국토부 건물을 안 쓰면 지운다."""
    f = data_dir / "map_credit.json"
    if credit:
        f.write_text(json.dumps({"extra": credit}, ensure_ascii=False))
    else:
        f.unlink(missing_ok=True)


def alignment_shift(vw: list[dict], osm: list[dict], iou: float = 0.7) -> tuple[float, float]:
    """같은 건물 쌍(alignment_offsets와 같은 기준)에서 국토부→OSM 평균 이동 (dx, dz)."""
    d = []
    for o in osm:
        for v in vw:
            a = _overlap(o["geom"], v["geom"])
            if a > 0 and a / o["geom"].union(v["geom"]).area >= iou:
                oc, vc = o["geom"].centroid, v["geom"].centroid
                d.append((oc.x - vc.x, oc.y - vc.y))
    if not d:
        return (0.0, 0.0)
    return (sum(x for x, _ in d) / len(d), sum(z for _, z in d) / len(d))


def load_molit(data_dir: Path) -> tuple[list[dict] | None, str | None]:
    """data/buildings_kr의 (건물 피처, 출처 문구). 파일이 없으면 (None, None) — 대체 경로.
    건물이 있는데 metadata·출처가 없거나, 건물이 0건이면 멈춘다(출처 없는 건물·조용한 대체 방지)."""
    f = data_dir / "buildings.geojson"
    if not f.exists():
        return None, None
    feats = json.loads(f.read_text())["features"]
    if not feats:
        raise SystemExit(f"{f}에 건물이 0건입니다 — extract_buildings.py를 다시 돌리거나 파일을 지우세요")
    m = data_dir / "metadata.json"
    credit = json.loads(m.read_text()).get("credit") if m.exists() else None
    if not credit:
        raise SystemExit(f"{m}(출처 credit)가 없습니다 — extract_buildings.py를 다시 돌리세요")
    return feats, credit


def select_buildings(osm_feats: list[dict], molit_feats: list[dict] | None) -> tuple[list[dict], bool]:
    """(건물 레코드, 채움 건물 필요 여부). 국토부 데이터가 없으면 예전처럼 OSM + 채움."""
    osm = building_records(osm_feats)
    if not molit_feats:
        return osm, True
    return merge_osm(molit_records(molit_feats), osm), False


def filler_buildings(course: dict, blocked: list, seed: int = 7, rows: int = 2, step: float = 14.0) -> list[dict]:
    """OSM에 건물이 비어 있는 길가 블록을 낮은 빌라로 채운다 (source: game, estimated)."""
    rng = random.Random(seed)
    cg = CourseGeom(course)
    block = unary_union(blocked) if blocked else Polygon()
    placed: list[Polygon] = []
    out = []
    s = 4.0
    while s < cg.line.length - 4.0:
        e = cg.cross(s)
        fx, fz = cg.fwd(s)
        ang = math.degrees(math.atan2(fz, fx))
        half = e["road"][1] if e.get("road") else 1.5
        for side in (-1.0, 1.0):
            walk = e.get("sidewalk") and (sum(e["sidewalk"]) > 0) == (side > 0)
            base = max(abs(v) for v in e["sidewalk"]) if walk else half + (SIDEWALK_W if half >= 3.5 else 0.5)
            off = base + 1.5
            for _ in range(rows):
                wid, dep = rng.uniform(8.0, 12.0), rng.uniform(8.0, 13.0)
                c = cg.pos(s, side * (off + dep / 2))
                poly = affinity.rotate(box(-wid / 2, -dep / 2, wid / 2, dep / 2), ang, origin=(0, 0))
                poly = affinity.translate(poly, c[0], c[1])
                if not poly.intersects(block) and all(not poly.intersects(q.buffer(1.0)) for q in placed):
                    placed.append(poly)
                    poly = orient(poly, 1.0)
                    out.append({"poly": [[round(x, 3), round(z, 3)] for x, z in list(poly.exterior.coords)[:-1]],
                                "height": round(rng.choice([9.0, 12.0, 12.0, 15.0]), 1), "kind": "house",
                                "estimated": True, "source": "game"})
                off += dep + 3.0
        s += step
    return out


# ---------- 폴리곤 정리 / 청크 ----------

def _polys(g) -> list[Polygon]:
    if g.is_empty:
        return []
    if isinstance(g, Polygon):
        return [g]
    if isinstance(g, MultiPolygon):
        return list(g.geoms)
    return [p for p in getattr(g, "geoms", []) if isinstance(p, Polygon)]


def split_holes(poly: Polygon) -> list[Polygon]:
    if not poly.interiors:
        return [poly]
    cx = Polygon(poly.interiors[0]).centroid.x
    minx, miny, maxx, maxy = poly.bounds
    out = []
    for half in (box(minx - 1, miny - 1, cx, maxy + 1), box(cx, miny - 1, maxx + 1, maxy + 1)):
        for p in _polys(poly.intersection(half)):
            if p.area > 1e-6:
                out.extend(split_holes(p))
    return out


def _ring(p: Polygon) -> list[list[float]]:
    """단순·반시계·유효한 링 (소수 셋째 자리). 반올림으로 생긴 자기 교차는 고쳐서 다시 반올림."""
    q = p.simplify(0.05)
    if not (isinstance(q, Polygon) and q.is_valid and not q.is_empty):
        q = p
    for _ in range(4):
        q = orient(q, 1.0)
        coords = [[round(x, 3), round(z, 3)] for x, z in list(q.exterior.coords)[:-1]]
        r = Polygon(coords)
        if r.is_valid:
            return coords
        q = max(_polys(make_valid(r).buffer(0)), key=lambda g: g.area)
        q = Polygon(q.exterior)
    return coords


def build_chunks(layers: dict, buildings: list[dict], route: LineString, size: float = 100.0,
                 grid: float = 25.0, lines: dict | None = None) -> list[dict]:
    n_chunks = int(route.length // size) + 1
    cid = lambda g: min(int(route.project(g.representative_point()) // size), n_chunks - 1)  # noqa: E731
    chunks: dict[int, dict] = {}

    def chunk(i):
        if i not in chunks:
            c = route.interpolate(min(i * size + size / 2, route.length))
            chunks[i] = {"id": i, "center": [round(c.x, 2), round(c.y, 2)],
                         "layers": {**{k: [] for k in layers}, "buildings": []}}
        return chunks[i]

    for name, geoms in layers.items():
        merged = unary_union([g for g in geoms if not g.is_empty])
        if merged.is_empty:
            continue
        minx, miny, maxx, maxy = merged.bounds
        per: dict[int, list] = {}
        x = minx
        while x < maxx:
            z = miny
            while z < maxy:
                piece = merged.intersection(box(x, z, x + grid, z + grid))
                for p in _polys(piece):
                    if p.area > 1e-4:
                        per.setdefault(cid(p), []).append(p)
                z += grid
            x += grid
        for i, ps in per.items():
            out = chunk(i)["layers"].setdefault(name, [])
            for p in _polys(unary_union(ps)):
                out.extend(_ring(q) for q in split_holes(p) if q.area > 1e-4)
    # 선 층(담장 철망): grid 이하 조각으로 잘라 조각 가운데가 속한 청크에 꺾은선 [[x, z], ...]로
    from shapely.ops import substring
    for name, geoms in (lines or {}).items():
        for ln in geoms:
            if ln.is_empty or ln.length < 1e-3:
                continue
            n = max(1, int(math.ceil(ln.length / grid)))
            for k in range(n):
                part = substring(ln, ln.length * k / n, ln.length * (k + 1) / n)
                if part.geom_type != "LineString" or part.length < 1e-3:
                    continue
                coords = [[round(x, 3), round(z, 3)] for x, z in part.coords]
                chunk(cid(part.interpolate(0.5, normalized=True)))["layers"].setdefault(name, []).append(coords)
    for b in buildings:
        g = b["geom"] if "geom" in b else Polygon(b["poly"])
        for p in _polys(g):
            for q in split_holes(p):
                chunk(cid(q))["layers"].setdefault("buildings", []).append(
                    {"poly": _ring(q), "height": b["height"], "kind": b["kind"],
                     "estimated": b["estimated"], "source": b.get("source", "osm"),
                     **({"style": {k: v for k, v in b["style"].items() if k != "label"}} if b.get("style") else {}),
                     "front": [round(c, 2) for c in route.interpolate(route.project(q.centroid)).coords[0]],
                     **({"clipped": True} if b.get("clipped") else {})})
    return [chunks[i] for i in sorted(chunks)]


# ---------- 실행 ----------

def _load(name):
    p = OSM / f"{name}.geojson"
    return json.loads(p.read_text())["features"] if p.exists() else []


def _in_zone(s: float, zones: list[dict] | None) -> bool:
    return any(z["from"] <= s <= z["to"] for z in (zones or []))


def crosswalk_stripes(course: dict, zones: list[dict] | None = None) -> tuple[list[Polygon], list[Polygon]]:
    """(흰 줄, 노란 줄). 어린이보호구역(zones) 안 횡단보도는 줄을 노랑·흰 번갈아(짝수 번째 노랑), 밖은 모두 흰색."""
    cg = CourseGeom(course)
    white, yellow = [], []
    for sec in course["sections"]:
        if sec["type"] != "crosswalk":
            continue
        e = cg.cross(sec["from"] + 0.01)
        zone = _in_zone((sec["from"] + sec["to"]) / 2, zones)
        lines = []
        if sec.get("switch") and e.get("road"):
            mid = (sec["from"] + sec["to"]) / 2
            half = e["road"][1]
            o = -half + 0.5
            while o <= half - 0.5 + 1e-9:
                lines.append(LineString([cg.pos(mid - CROSSWALK_W / 2, o), cg.pos(mid + CROSSWALK_W / 2, o)]))
                o += 1.0
        else:
            center = sum(e["lanes"]) / len(e["lanes"])
            s = sec["from"] + 0.5
            while s <= sec["to"] - 0.25:
                lines.append(LineString([cg.pos(s, center - CROSSWALK_W / 2), cg.pos(s, center + CROSSWALK_W / 2)]))
                s += 1.0
        for i, ln in enumerate(lines):
            (yellow if zone and i % 2 == 0 else white).append(ln.buffer(0.25, cap_style="flat"))
    return white, yellow


def _strip(left: list, right: list):
    """단면 점 목록 → 조각 사각형들의 합집합 (한 다각형으로 이으면 꺾이는 곳 안쪽에서 꼬여 구멍이 생김)."""
    quads = []
    for i in range(len(left) - 1):
        q = make_valid(Polygon([left[i], left[i + 1], right[i + 1], right[i]])).buffer(0.01)
        if not q.is_empty:
            quads.append(q)
    return unary_union(quads).buffer(-0.01) if quads else Polygon()


def zone_band(course: dict, zones: list[dict], pad: float = 1.0, step: float = 0.5):
    """어린이보호구역 구간마다 코스를 따라가는 띠(폭 = 차도 반폭 + pad). 코스 길이를 넘는 구간은 자른다."""
    cg = CourseGeom(course)
    L = cg.line.length
    parts = []
    for z in zones or []:
        a, b = max(0.0, float(z["from"])), min(L, float(z["to"]))
        if b - a < step:
            continue
        left, right = [], []
        s = a
        while s <= b + 1e-9:
            e = cg.cross(min(s, L)) or {}
            half = (e.get("road") or [-1.5, 1.5])[1] + pad
            left.append(cg.pos(s, -half))
            right.append(cg.pos(s, half))
            s += step
        if s - step < b - 1e-6:  # 마지막 표본이 구간 끝에 못 미치면 끝점을 더함
            e = cg.cross(b) or {}
            half = (e.get("road") or [-1.5, 1.5])[1] + pad
            left.append(cg.pos(b, -half))
            right.append(cg.pos(b, half))
        parts.append(_strip(left, right))
    return unary_union(parts) if parts else Polygon()


def course_road_band(course: dict, step: float = 0.5):
    """게임 코스 단면의 차도(road 오프셋) 띠 — 차가 다니는 자리. OSM 도로선과 어긋난 곳도 차도 면이 깔리게."""
    cg = CourseGeom(course)
    L = cg.line.length
    left, right = [], []
    s = 0.0
    while s <= L + 1e-9:
        e = cg.cross(min(s, L)) or {}
        r = e.get("road")
        if r:
            left.append(cg.pos(s, r[0]))
            right.append(cg.pos(s, r[1]))
        s += step
    if len(left) < 2:
        return Polygon()
    return _strip(left, right)


def forecourt_band(course: dict, fc: dict | None, step: float = 0.5):
    """어린이집 앞마당 포장: 코스 마지막 last_m 미터를 따라 폭 ±half_width 띠. 설정이 없으면 빈 다각형."""
    if not fc:
        return Polygon()
    cg = CourseGeom(course)
    L = cg.line.length
    a, half = max(0.0, L - float(fc["last_m"])), float(fc["half_width"])
    left, right = [], []
    s = a
    while s < L:
        left.append(cg.pos(s, -half))
        right.append(cg.pos(s, half))
        s += step
    fx, fz = cg.fwd(L)
    for d in (0.0, float(fc.get("past_m", 0.0))):  # 코스 끝 너머 건물 앞까지 곧게 연장
        for side, out in ((-half, left), (half, right)):
            x, z = cg.pos(L, side)
            out.append((x + fx * d, z + fz * d))
    return _strip(left, right) if len(left) >= 2 else Polygon()


def double_center(lines) -> "Polygon":
    """중앙선 노란 두 줄: 원래 선을 ±0.1m 평행 이동한 두 선(폭 0.1m, 끝은 평평). 끝에서 고리로 닫히지 않게."""
    parts = []
    for ln in lines:
        for g in getattr(ln, "geoms", [ln]):
            if g.length <= 0:
                continue
            for d in (-0.1, 0.1):
                parts.append(g.offset_curve(d).buffer(0.05, cap_style="flat"))
    return unary_union(parts) if parts else Polygon()


def zone_marks(course: dict, zones: list[dict]) -> list[dict]:
    """구간 진입 쪽 노면 표시: 빨간 원 "30"(s+8), "어린이 보호구역" 글자(s+12). 횡단보도 ±5m 안이면 그 뒤 6m로.
    위치는 걷는 쪽 반대 차선 가운데. 출처는 사용자 사진, 위치는 추정."""
    cg = CourseGeom(course)
    L = cg.line.length
    xw = [(x["from"], x["to"]) for x in course["sections"] if x["type"] == "crosswalk"]

    def clear(s):
        for f, t in xw:
            if f - 5.0 <= s <= t + 5.0:
                return clear(t + 6.0)
        return s

    out = []
    for z in zones or []:
        s30 = clear(max(0.0, float(z["from"])) + 8.0)
        for mark, s in (("30", s30), ("zone_text", clear(s30 + 4.0))):
            if s > min(L, float(z["to"])) - 1.0:
                continue
            e = cg.cross(s) or {}
            half = (e.get("road") or [-1.5, 1.5])[1]
            sw = e.get("sidewalk") or [-1.0]
            walk_side = 1.0 if sum(sw) > 0 else -1.0
            x, zz = cg.pos(s, -walk_side * half / 2)
            fx, fz = cg.fwd(s)
            out.append({"kind": "road_mark", "mark": mark, "x": round(x, 3), "z": round(zz, 3), "lane_w": round(half, 2),
                        "yaw": round(math.atan2(fx, fz), 4), "source": "user-photo", "estimated": True})
    return out


def surface_layers(extent, road, walk, curb, green_src, dirt_src) -> dict:
    """잔디·흙(운동장·놀이터)·맨땅. 흙이 잔디보다 낮으므로(0.03 < 0.12) 겹치는 부분은 잔디에서 뺀다."""
    paved = unary_union([road, walk, curb])
    dirt = dirt_src.intersection(extent).difference(paved)
    green = green_src.intersection(extent).difference(paved).difference(dirt)
    ground = extent.difference(unary_union([paved, green, dirt]))
    return {"green": green, "dirt": dirt, "ground": ground}


def main() -> None:
    import sys
    sys.path.insert(0, str(Path(__file__).parent))
    from build_course import BIG_ROADS, SIDEWALK_ROADS, road_width

    course = json.loads((ROOT / "data" / "course.json").read_text())
    route = LineString(course["points"])
    extent = route.buffer(100.0)

    road_geoms, walk_geoms, marks, center_lines = [], [], [], []
    route_buf = route.buffer(2.0)
    for f in _load("roads"):
        line = shape(f["geometry"])
        w = road_width(f["properties"], [], "")
        road_geoms.append(line.buffer(w / 2, cap_style="flat", join_style="round"))
        hw = f["properties"].get("highway")
        # 간선도로 + 등원길이 따라 걷는 골목에는 인도 (게임 코스와 같은 규칙)
        on_route = line.intersection(route_buf).length >= 8.0
        if hw in BIG_ROADS or (on_route and hw in SIDEWALK_ROADS):
            walk_geoms.append(line.buffer(w / 2 + SIDEWALK_W, cap_style="flat"))
        if hw in BIG_ROADS:
            marks.append(line.buffer(0.1, cap_style="flat"))
            center_lines.append(line)
    for f in _load("sidewalks"):
        walk_geoms.append(shape(f["geometry"]).buffer(1.0, cap_style="flat"))
    cfg = json.loads((Path(__file__).with_name("config.json")).read_text())
    zones = cfg.get("school_zones", [])
    court = forecourt_band(course, cfg.get("forecourt"))
    if not court.is_empty and walk_geoms:  # 넓힌 앞마당이 길가 인도를 덮지 않게
        court = court.difference(unary_union(walk_geoms))
    road = unary_union(road_geoms + [course_road_band(course), court]).intersection(extent)
    white_st, yellow_st = crosswalk_stripes(course, zones)
    stripes = unary_union(white_st + yellow_st)
    band = zone_band(course, zones, pad=2.5)  # OSM 도로가 코스 차도보다 넓거나 비켜 있는 곳까지 덮게
    if not court.is_empty:  # 앞마당은 어린이보호구역 안(사진 3) — 빨간 포장
        band = unary_union([band, court.buffer(0.5)])
    road_zone = road.intersection(band) if not band.is_empty else Polygon()
    road_plain = road.difference(band) if not band.is_empty else road
    walk = unary_union(walk_geoms).intersection(extent).difference(road)
    curb = walk.intersection(road.buffer(0.2))
    walk = walk.difference(curb)
    marking = unary_union(marks).intersection(road).difference(stripes.buffer(1.5))
    if not band.is_empty:  # 보호구역 안 중앙선은 노란 두 줄
        double = double_center(center_lines)
        marking = unary_union([marking.difference(band), double.intersection(band).intersection(road)]).difference(stripes.buffer(1.5))

    areas = _load("areas")
    green_src = unary_union([shape(a["geometry"]) for a in areas if a["properties"].get("kind") in GREEN_KINDS
                             and shape(a["geometry"]).geom_type in ("Polygon", "MultiPolygon")])
    dirt_src = unary_union([shape(a["geometry"]) for a in areas if a["properties"].get("kind") in DIRT_KINDS])
    surf = surface_layers(extent, road, walk, curb, green_src, dirt_src)
    green, dirt, ground = surf["green"], surf["dirt"], surf["ground"]

    bfeats = _load("buildings")
    school_name = json.loads((Path(__file__).with_name("config.json")).read_text())["school_name"]
    school = next((shape(a["geometry"]) for a in areas if a["properties"].get("name") == school_name), None)
    kid_geoms = [shape(f["geometry"]) for f in bfeats if f["properties"].get("amenity") in CHILDCARE]
    molit_feats, credit = load_molit(ROOT / "data" / "buildings_kr")
    align = None
    if molit_feats:
        offs = alignment_offsets(molit_records(molit_feats), building_records(bfeats))
        if len(offs) < 3:
            print(f"경고: 위치 비교할 OSM–국토부 건물 쌍이 {len(offs)}개뿐")
        else:
            align = round(statistics.median(offs), 2)
            if align > 2.0:
                dx, dz = alignment_shift(molit_records(molit_feats), building_records(bfeats))
                raise SystemExit(f"국토부 건물과 OSM 건물 위치가 어긋남: 중심 거리 중앙값 {align}m ({len(offs)}쌍), "
                                 f"국토부→OSM 평균 이동 동쪽 {dx:+.2f}m, 북쪽 {-dz:+.2f}m")
    picked, need_filler = select_buildings(bfeats, molit_feats)
    osm_bld = drop_daycare(style_school(clip_buildings(picked, walking_corridor(course, margin=1.0)), school), kid_geoms)
    school_like = [shape(a["geometry"]) for a in areas if a["properties"].get("kind") in ("school", *GREEN_KINDS, *DIRT_KINDS)
                   and shape(a["geometry"]).geom_type in ("Polygon", "MultiPolygon")]
    blocked = ([road.buffer(1.0), walk.buffer(1.0)] + [b["geom"].buffer(2.0) for b in osm_bld]
               + [g.buffer(15.0) for g in kid_geoms] + school_like + [extent.exterior.buffer(5.0)])
    fill = [b for b in filler_buildings(course, blocked) if extent.contains(Polygon(b["poly"]))] if need_filler else []

    # 학교: 길 쪽 담장 + 교문(가장 긴 은행나무 구간 가운데), 교명 간판·시계, 운동장 골대
    school_props, fence_polys, fence_lines = [], [], []
    if school is not None:
        gk = max((x for x in course["sections"] if x["type"] == "ginkgo"), key=lambda x: x["to"] - x["from"], default=None)
        gate_s = (gk["from"] + gk["to"]) / 2 if gk else course["length"] / 2
        fence, gate = school_fence(school, course, gate_s)
        fence_polys = [ln.buffer(0.1, cap_style="flat") for ln in fence]  # 0.5m 콘크리트 턱 (폭 0.2m)
        fence_lines = fence                                                # 철망: 선 위 한 장짜리 판
        if gate is not None:
            school_props.append({"kind": "gate", "text": school_name, **gate, "source": "game"})
        mains = sorted((b for b in osm_bld if b["kind"] == "elementary"), key=lambda b: b["geom"].distance(route))
        if mains:
            m = mains[0]
            near_pt = m["geom"].exterior.interpolate(m["geom"].exterior.project(route.interpolate(route.project(m["geom"].centroid))))
            sg = poi_signs([{"geometry": {"type": "Point", "coordinates": [near_pt.x, near_pt.y]},
                             "properties": {"name": school_name, "office": "school_sign"}}], [m["geom"]], course)
            if sg:
                sg = {**sg[0], "cat": "school", "h": m["height"] - 2.0, "w": 7.5, "source": "game"}
                school_props.append(sg)
                school_props.append({**sg, "kind": "clock", "h": m["height"] - 4.2, "text": ""})
        for a in areas:
            g = shape(a["geometry"])
            if a["properties"].get("kind") == "pitch" and g.geom_type == "Polygon" and g.intersects(school):
                rect = list(g.minimum_rotated_rectangle.exterior.coords)[:4]
                sides = [(rect[i], rect[(i + 1) % 4]) for i in range(4)]
                short = sorted(sides, key=lambda e: math.dist(*e))[:2]
                c = g.centroid
                for e in short:
                    mid = ((e[0][0] + e[1][0]) / 2, (e[0][1] + e[1][1]) / 2)
                    pos = (mid[0] + (c.x - mid[0]) * 0.08, mid[1] + (c.y - mid[1]) * 0.08)
                    school_props.append({"kind": "goal", "x": round(pos[0], 3), "z": round(pos[1], 3),
                                         "yaw": _yaw_to(pos, (c.x, c.y)), "source": "game"})

    layers = {"road": [road_plain], "road_zone": [road_zone], "sidewalk": [walk], "curb": [curb],
              "crosswalk_stripe": [unary_union(white_st)], "crosswalk_stripe_yellow": [unary_union(yellow_st)],
              "marking": [marking], "green": [green], "dirt": [dirt], "ground": [ground], "fence": fence_polys}
    from building_style import load_styles
    fill = [{**b, "id": f"game:{i}"} for i, b in enumerate(fill)]
    styled = apply_styles(osm_bld + fill, load_styles(ROOT / "data" / "building_styles.json"))
    chunks = build_chunks(layers, styled, route, lines={"fence_line": fence_lines})
    (OSM / "mesh_input.json").write_text(json.dumps({"chunks": chunks, "source": course["source"],
                                                     # 담장 선 = OSM 학교 경계, 걷는 길 띠 안쪽은 바깥으로 밀어냄
                                                     "fence": {"source": "game", "estimated": True}},
                                                    ensure_ascii=False, separators=(",", ":")))

    sig = signal_props(course)
    gk = ginkgo_props(course)
    signs = poi_signs(_load("pois"), [b["geom"] for b in osm_bld] + [Polygon(f["poly"]) for f in fill], course)
    lamps = lamp_props(course, sig + gk)
    street = street_name_signs(course, _load("roads"), road,
                               [b["geom"] for b in osm_bld] + [Polygon(f["poly"]) for f in fill] + list(fence_lines),
                               avoid=gk + sig + lamps + signs)
    props = gk + sig + lamps + signs + school_props + label_props(styled, course) + zone_marks(course, zones) + street
    terrain = "지형: NASA SRTM" if (ROOT / "data/terrain.json").exists() else None
    write_credit(ROOT / "data", " / ".join(c for c in (credit, terrain) if c) or None)
    (ROOT / "data" / "props.json").write_text(json.dumps(props, ensure_ascii=False, separators=(",", ":")))
    n_b = sum(len(c["layers"].get("buildings", [])) for c in chunks)
    print(json.dumps({"chunks": len(chunks), "buildings": n_b, "osm_buildings": len(osm_bld), "filler": len(fill),
                      "clipped": sum(1 for b in osm_bld if b.get("clipped")),
                      "props": {k: sum(p["kind"] == k for p in props) for k in ("ginkgo", "signal", "lamp", "sign", "gate", "clock", "goal", "street_sign")},
                      "elementary": sum(b["kind"] == "elementary" for b in osm_bld),
                      "molit_buildings": sum(b["source"] == "molit" for b in osm_bld),
                      "osm_kept": sum(b["source"] == "osm" for b in osm_bld),
                      "estimated_height": sum(bool(b["estimated"]) for b in osm_bld), "align_median_m": align,
                      "stripes": len(white_st) + len(yellow_st), "yellow_stripes": len(yellow_st),
                      "zone_area_m2": round(road_zone.area, 1), "road_marks": sum(p["kind"] == "road_mark" for p in props),
                      "street_signs": [(p["s"], [q["text"] for q in p["plates"]]) for p in street]},
                     ensure_ascii=False))


if __name__ == "__main__":
    main()
