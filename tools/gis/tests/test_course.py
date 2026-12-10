import math

import pytest
from shapely.geometry import LineString, Point, Polygon

from course import (CROSSWALK_W, cross_path, cross_section, offset_point, resample, round_corners,
                    sections_from)


def _dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def test_resample_spacing():
    line = LineString([(0, 0), (10.5, 0), (10.5, -7.25)])
    pts = resample(line, 1.0)
    # 경로를 따라 잰 간격 (꺾인 모퉁이에서는 직선거리가 짧아진다)
    along = [line.project(Point(p)) for p in pts]
    gaps = [b - a for a, b in zip(along[:-1], along[1:])]
    assert all(abs(g - 1.0) <= 0.01 for g in gaps[:-1])
    assert gaps[-1] <= 1.0 + 1e-9
    assert pts[0] == pytest.approx((0, 0)) and pts[-1] == pytest.approx((10.5, -7.25))


def test_corner_radius_covers_offsets():
    cs = cross_section(9.0, "right", 2.5)
    need = max(abs(o) for o in cs["lanes"] + [c["offset"] for c in cs["car_lanes"]]) + 0.5
    line = LineString([(0, 0), (0, -50), (50, -50)])
    pts = round_corners(list(line.coords), need)
    # 모퉁이 꼭짓점에서 둥근 길까지 거리 = r(√2 − 1) 이상이어야 반경 r 이상
    corner = Point(0, -50)
    assert LineString(pts).distance(corner) >= need * (math.sqrt(2) - 1) - 0.05
    # 둥글게 해도 양 끝은 그대로
    assert pts[0] == pytest.approx((0, 0)) and pts[-1] == pytest.approx((50, -50))


def test_round_corners_clamps_short_segments():
    pts = round_corners([(0, 0), (0, -4), (4, -4), (4, -40)], 10.0)
    line = LineString(pts)
    assert line.is_simple
    assert pts[-1] == pytest.approx((4, -40))


def test_sidewalk_lanes_order():
    cs = cross_section(9.0, "right", 3.5)
    lanes = cs["lanes"]
    # 레인 0 = 건물 쪽(오른쪽 끝) → 3 = 차도 쪽: 오프셋이 줄어든다
    assert all(a > b for a, b in zip(lanes[:-1], lanes[1:]))
    lo, hi = cs["sidewalk"]
    assert all(lo <= o <= hi for o in lanes[:3])
    rlo, rhi = cs["road"]
    assert rlo <= lanes[3] <= rhi
    assert lanes[3] == pytest.approx(rhi - 1.2)


def test_alley_lanes():
    cs = cross_section(5.0, "none", 0.0)
    assert cs["lanes"][0] == pytest.approx(cs["road"][1] - 0.7)
    assert cs["lanes"][1] == pytest.approx(cs["lanes"][0] - 1.5)
    assert cs["car_lanes"] == [{"offset": 0.0, "dir": -1}]


def test_footway_has_no_car_lanes():
    cs = cross_section(0.0, "none", 2.0)
    assert cs["road"] is None and cs["car_lanes"] == []
    assert len(cs["lanes"]) == 4


def test_lane0_clear_of_cars():
    w = 4.0
    while w <= 16.0:
        for side, sw in (("right", 3.5), ("none", 0.0)):
            cs = cross_section(w, side, sw)
            for c in cs["car_lanes"]:
                assert abs(cs["lanes"][0] - c["offset"]) >= 1.55, (w, side, c)
        w += 0.5


def test_wide_road_two_directions():
    cs = cross_section(9.0, "right", 3.5)
    dirs = {c["dir"]: c["offset"] for c in cs["car_lanes"]}
    assert dirs[1] == pytest.approx(9.0 / 4) and dirs[-1] == pytest.approx(-9.0 / 4)


def test_ginkgo_section():
    route = LineString([(0, 0), (0, -200)])
    school = Polygon([(-80, -80), (-20, -80), (-20, -120), (-80, -120)])
    secs = sections_from(route, school, [])
    ginkgo = [s for s in secs if s["type"] == "ginkgo"]
    assert len(ginkgo) == 1
    # 학교와 30m 이내 = 학교 z 범위(-80..-120) 앞뒤로 √(30²−20²) ≈ 22.4m
    assert ginkgo[0]["from"] == pytest.approx(80 - math.sqrt(30**2 - 20**2), abs=1.0)
    assert ginkgo[0]["to"] == pytest.approx(120 + math.sqrt(30**2 - 20**2), abs=1.0)
    assert secs[0]["type"] == "street" and secs[-1]["type"] == "street"
    assert secs[0]["from"] == 0 and secs[-1]["to"] == pytest.approx(200)


def test_crosswalk_section():
    route = LineString([(0, 0), (0, -200)])
    crossings = [
        {"s": 50.0, "road_w": 9.0, "signal": True, "inferred": False},
        {"s": 150.0, "road_w": 12.0, "signal": False, "inferred": True},
    ]
    secs = sections_from(route, None, crossings)
    cw = [s for s in secs if s["type"] == "crosswalk"]
    assert [(c["from"], c["to"]) for c in cw] == [(pytest.approx(45.5), pytest.approx(54.5)),
                                                    (pytest.approx(144.0), pytest.approx(156.0))]
    assert cw[0]["signal"] is True and cw[0]["inferred"] is False
    assert cw[1]["inferred"] is True
    # 빈틈 없이 이어진다
    for a, b in zip(secs[:-1], secs[1:]):
        assert a["to"] == pytest.approx(b["from"])


def test_crosswalk_overrides_ginkgo():
    route = LineString([(0, 0), (0, -200)])
    school = Polygon([(-80, -50), (-20, -50), (-20, -150), (-80, -150)])
    secs = sections_from(route, school, [{"s": 100.0, "road_w": 8.0, "signal": True, "inferred": False}])
    types = [s["type"] for s in secs]
    assert types == ["street", "ginkgo", "crosswalk", "ginkgo", "street"]


def test_cross_path_stop():
    road = LineString([(-100, -50), (100, -50)])
    cp = cross_path(road, (0, -50), 1, half_len=60.0)
    assert cp["points"][0] == pytest.approx((-60, -50))
    assert cp["points"][-1] == pytest.approx((60, -50))
    assert cp["stop_at"] == pytest.approx(60 - (CROSSWALK_W / 2 + 1.5))
    back = cross_path(road, (0, -50), -1, half_len=60.0)
    assert back["points"][0] == pytest.approx((60, -50))


def test_offset_point_right_is_plus_x_when_heading_north():
    # Godot: 북쪽 = −z, 오른쪽 = +x
    assert offset_point((0, 0), (0, -1), 2.0) == pytest.approx((2.0, 0.0))


def test_left_sidewalk_mirrors_lanes_but_not_cars():
    right = cross_section(9.0, "right", 3.5)
    left = cross_section(9.0, "left", 3.5)
    assert left["lanes"] == [-o for o in right["lanes"]]
    assert left["sidewalk"] == [-right["sidewalk"][1], -right["sidewalk"][0]]
    # 차선은 도로의 성질: 같은 방향 차는 늘 오른쪽 절반
    assert left["car_lanes"] == right["car_lanes"]


def test_left_alley_hugs_left_edge():
    cs = cross_section(6.0, "left", 0.0)
    assert cs["lanes"][0] == pytest.approx(-(3.0 - 0.7))
    assert cs["sidewalk"] is None
    assert cs["car_lanes"] == [{"offset": 0.0, "dir": -1}]


def test_lane0_clear_of_cars_left_side():
    w = 4.0
    while w <= 16.0:
        for sw in (3.5, 0.0):
            cs = cross_section(w, "left", sw)
            for c in cs["car_lanes"]:
                assert abs(cs["lanes"][0] - c["offset"]) >= 1.55, (w, sw, c)
        w += 0.5


def test_add_blends_scales_with_shift_and_spans_boundary():
    from course import add_blends
    a = {"from": 0.0, "to": 50.0, "lanes": [-7.5, -6.25, -5.0, -3.3], "road": [-4.5, 4.5], "sidewalk": None, "car_lanes": []}
    b = {"from": 50.0, "to": 100.0, "lanes": [-1.5, -0.5, 0.5, 1.5], "road": None, "sidewalk": None, "car_lanes": []}
    out = add_blends([a, b], min_len=6.0, per_m=2.0)
    blend = [e for e in out if "lanes_to" in e]
    assert len(blend) == 1
    # 바뀌는 폭 6m → 12m에 걸쳐, 경계 앞뒤로 6m씩
    assert blend[0]["from"] == pytest.approx(44.0) and blend[0]["to"] == pytest.approx(56.0)
    assert blend[0]["lanes"] == a["lanes"] and blend[0]["lanes_to"] == b["lanes"]
    for x, y in zip(out[:-1], out[1:]):
        assert x["to"] == pytest.approx(y["from"])
    assert out[0]["from"] == 0.0 and out[-1]["to"] == 100.0


def test_add_blends_never_eats_switch_or_short_neighbors():
    from course import add_blends
    a = {"from": 0.0, "to": 50.0, "lanes": [-7.5, -6.0, -5.0, -3.3]}
    sw = {"from": 50.0, "to": 56.0, "lanes": [-7.5, -6.0, -5.0, -3.3], "lanes_to": [7.5, 6.0, 5.0, 3.3]}
    c = {"from": 56.0, "to": 60.0, "lanes": [7.5, 6.0, 5.0, 3.3]}
    d = {"from": 60.0, "to": 100.0, "lanes": [1.5, 0.5, -0.5, -1.5]}
    out = add_blends([a, sw, c, d], min_len=6.0, per_m=2.0)
    assert out[1] == sw                                   # switch 그대로
    blend = [e for e in out if "lanes_to" in e and e is not sw and e != sw]
    assert len(blend) == 1
    assert blend[0]["from"] >= 56.0 - 1e-9                # 앞쪽 짧은 구간(4m)만큼만 당겨 씀
    for x, y in zip(out[:-1], out[1:]):
        assert x["to"] == pytest.approx(y["from"])


def test_add_blends_keeps_crosswalk_entries_whole():
    from course import add_blends
    cw = {"from": 50.0, "to": 54.0, "lanes": [-1.3, 0.2, 1.7, 1.7], "keep": True}
    d = {"from": 54.0, "to": 100.0, "lanes": [1.5, 0.5, -0.5, -1.5]}
    out = add_blends([cw, d])
    assert out[0] == cw
    assert out[1]["from"] == 54.0 and "lanes_to" in out[1]
