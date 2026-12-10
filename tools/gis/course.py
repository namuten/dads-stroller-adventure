"""코스 데이터 계산용 순수 기하 함수 (좌표: x = 동, z = −북, Godot 기준).

오프셋 부호: 진행 방향의 오른쪽이 +. 진행 방향 (fx, fz)의 오른쪽 = (−fz, fx).
"""
from __future__ import annotations

import math

from shapely.geometry import LineString, Point
from shapely.ops import substring

CROSSWALK_W = 4.0          # 횡단보도 줄무늬 폭 (m)
GINKGO_DIST = 30.0         # 학교에서 이 거리 안이면 은행나무 길
LANE_CAR_CLEARANCE = 1.55  # 레인 0과 차선 중심의 최소 간격
CROSSWALK_LANES = [1.2, 0.4, -0.4, -1.2]


def offset_point(p, fwd, off: float) -> tuple[float, float]:
    return (p[0] - fwd[1] * off, p[1] + fwd[0] * off)


def resample(line: LineString, step: float = 1.0) -> list[tuple[float, float]]:
    n = int(line.length // step)
    pts = [line.interpolate(i * step).coords[0] for i in range(n + 1)]
    end = line.coords[-1]
    if math.dist(pts[-1], end) > 1e-6:
        pts.append(tuple(end))
    return [(float(x), float(z)) for x, z in pts]


def _unit(a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    n = math.hypot(dx, dz)
    return (dx / n, dz / n), n


def round_corners(points: list, radius: float, arc_step: float = 1.0) -> list[tuple[float, float]]:
    """꼭짓점마다 반경 radius의 원호로 바꾼다. 짧은 변에서는 변 길이 절반까지만 깎는다."""
    pts = [tuple(map(float, p)) for p in points]
    # 같은 점 제거
    clean = [pts[0]]
    for p in pts[1:]:
        if math.dist(p, clean[-1]) > 1e-6:
            clean.append(p)
    pts = clean
    if len(pts) < 3:
        return pts
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        a, p, b = pts[i - 1], pts[i], pts[i + 1]
        u_in, l_in = _unit(a, p)
        u_out, l_out = _unit(p, b)
        cos_t = max(-1.0, min(1.0, u_in[0] * u_out[0] + u_in[1] * u_out[1]))
        theta = math.acos(cos_t)  # 꺾인 각
        if theta < math.radians(1.0) or theta > math.radians(179.0):
            out.append(p)
            continue
        t = min(radius * math.tan(theta / 2), 0.5 * l_in, 0.5 * l_out)
        r = t / math.tan(theta / 2)
        start = (p[0] - u_in[0] * t, p[1] - u_in[1] * t)
        cross = u_in[0] * u_out[1] - u_in[1] * u_out[0]
        side = 1.0 if cross > 0 else -1.0
        # 원 중심: 시작점에서 회전 쪽 법선으로 r
        normal = (-u_in[1] * side, u_in[0] * side)
        c = (start[0] + normal[0] * r, start[1] + normal[1] * r)
        a0 = math.atan2(start[1] - c[1], start[0] - c[0])
        steps = max(2, int(math.ceil(r * theta / arc_step)))
        for k in range(steps + 1):
            ang = a0 + side * theta * k / steps
            out.append((c[0] + r * math.cos(ang), c[1] + r * math.sin(ang)))
    out.append(pts[-1])
    return out


def _r(v: float) -> float:
    return round(v, 3)


def cross_section(road_w: float, sidewalk: str, sidewalk_w: float) -> dict:
    """한 구간의 단면. 레인 0 = 건물 쪽 … 3 = 차도 쪽.

    sidewalk: right|both|left|none. 인도 폭 0에 "left"면 차도 왼쪽 가장자리로 걷는다.
    """
    if road_w <= 0:
        w = sidewalk_w if sidewalk_w > 0 else 2.0
        if w < 3.0:
            lanes = [1.5, 0.5, -0.5, -1.5]
        else:
            half = w / 2 - 0.4
            lanes = [half - i * (2 * half / 3) for i in range(4)]
        return {"lanes": [_r(o) for o in lanes], "road": None,
                "sidewalk": [_r(-w / 2), _r(w / 2)], "car_lanes": []}

    half = road_w / 2
    left = sidewalk == "left"
    if sidewalk in ("right", "both", "left") and sidewalk_w > 0:
        outer, inner = half + sidewalk_w - 0.5, half + 0.5
        lanes = [outer, (outer + inner) / 2, inner, half - 1.2]
        walk = [half, half + sidewalk_w]
    else:
        lanes = [max(half - 0.7 - 1.5 * i, -half + 0.3) for i in range(4)]
        walk = None
    if road_w < 7.0:
        cars = [{"offset": 0.0, "dir": -1}]
    else:
        cars = [{"offset": road_w / 4, "dir": 1}, {"offset": -road_w / 4, "dir": -1}]
    if left:
        lanes = [-o for o in lanes]
        walk = [-walk[1], -walk[0]] if walk else None
    cars = [c for c in cars if abs(lanes[0] - c["offset"]) >= LANE_CAR_CLEARANCE]
    # 차선은 도로의 성질: 걷는 쪽과 상관없이 같은 방향 차는 오른쪽 절반
    return {"lanes": [_r(o) for o in lanes], "road": [_r(-half), _r(half)],
            "sidewalk": [_r(v) for v in walk] if walk else None,
            "car_lanes": [{"offset": _r(c["offset"]), "dir": c["dir"]} for c in cars]}


def crosswalk_section() -> dict:
    return {"lanes": list(CROSSWALK_LANES), "road": None, "sidewalk": None, "car_lanes": []}


def _intervals(flags: list[bool], step: float, length: float) -> list[tuple[float, float]]:
    out, start = [], None
    for i, f in enumerate(flags):
        s = min(i * step, length)
        if f and start is None:
            start = s
        if not f and start is not None:
            out.append((start, s))
            start = None
    if start is not None:
        out.append((start, length))
    return out


def sections_from(route: LineString, school_poly, crossings: list[dict], step: float = 0.25) -> list[dict]:
    """street / ginkgo / crosswalk 구간 목록. 우선순위: crosswalk > ginkgo > street. 빈틈 없음."""
    length = route.length
    n = int(length // step) + 1
    ginkgo = []
    if school_poly is not None:
        flags = [route.interpolate(min(i * step, length)).distance(school_poly) <= GINKGO_DIST for i in range(n + 1)]
        ginkgo = _intervals(flags, step, length)
    cws = []
    for c in sorted(crossings, key=lambda c: c["s"]):
        a, b = max(0.0, c["s"] - c["road_w"] / 2), min(length, c["s"] + c["road_w"] / 2)
        cws.append((a, b, c))
    cuts = {0.0, length}
    for a, b in ginkgo:
        cuts.update((a, b))
    for a, b, _ in cws:
        cuts.update((a, b))
    cuts = sorted(cuts)
    secs: list[dict] = []
    for a, b in zip(cuts[:-1], cuts[1:]):
        if b - a < 1e-6:
            continue
        mid = (a + b) / 2
        cw = next((c for lo, hi, c in cws if lo <= mid <= hi), None)
        if cw is not None:
            sec = {"type": "crosswalk", "signal": bool(cw.get("signal")), "inferred": bool(cw.get("inferred"))}
        elif any(lo <= mid <= hi for lo, hi in ginkgo):
            sec = {"type": "ginkgo", "signal": False, "inferred": False}
        else:
            sec = {"type": "street", "signal": False, "inferred": False}
        if secs and sec["type"] != "crosswalk" and secs[-1]["type"] == sec["type"]:
            secs[-1]["to"] = round(b, 2)
            continue
        secs.append({"from": round(a, 2), "to": round(b, 2), **sec})
    return secs


def cross_path(road_line: LineString, crossing_pt, dir: int, half_len: float = 60.0) -> dict:
    """횡단보도를 지나는 교차 차량 경로. stop_at = 정지선까지 거리."""
    d0 = road_line.project(Point(crossing_pt))
    a, b = max(0.0, d0 - half_len), min(road_line.length, d0 + half_len)
    pts = resample(substring(road_line, a, b), 1.0)
    center = d0 - a
    if dir < 0:
        pts.reverse()
        center = b - d0
    return {"dir": dir, "points": [(_r(x), _r(z)) for x, z in pts],
            "stop_at": _r(center - (CROSSWALK_W / 2 + 1.5))}


def add_blends(entries: list[dict], min_len: float = 6.0, per_m: float = 2.0) -> list[dict]:
    """레인 위치가 바뀌는 경계마다 보간 구간(lanes→lanes_to)을 넣는다.

    길이 = max(min_len, 바뀌는 폭 × per_m), 경계 앞뒤로 반씩. 이미 lanes_to가 있는 구간(switch 횡단보도)은
    건드리지 않고, keep 표시(횡단보도)된 구간은 줄이지 않으며, 이웃 구간은 0.5m 이상 남긴다.
    """
    out = [dict(e) for e in entries]
    i = 0
    while i < len(out) - 1:
        a, b = out[i], out[i + 1]
        a_end = a.get("lanes_to") or a["lanes"]
        if "lanes_to" in b or a_end == b["lanes"]:
            i += 1
            continue
        shift = max(abs(x - y) for x, y in zip(a_end, b["lanes"]))
        half = max(min_len, shift * per_m) / 2.0
        before = 0.0 if ("lanes_to" in a or a.get("keep")) else min(half, a["to"] - a["from"] - 0.5)
        after = 0.0 if b.get("keep") else min(half, b["to"] - b["from"] - 0.5)
        if after <= 0.0 and before <= 0.0:
            i += 1
            continue
        cut = b["from"]
        start, end = round(cut - max(before, 0.0), 2), round(cut + max(after, 0.0), 2)
        # 보간 구간의 도로·차선 정보는 앞쪽 절반은 a, 전체는 b 기준이면 충분 (차선은 실제 도로 바뀌는 곳 근처)
        blend = {**b, "from": start, "to": end, "lanes": list(a_end), "lanes_to": list(b["lanes"])}
        new = []
        if start > a["from"] + 1e-9:
            new.append({**a, "to": start})
        new.append(blend)
        if end < b["to"] - 1e-9:
            new.append({**b, "from": end})
        out[i:i + 2] = new
        i += len(new) - 1
    return out
