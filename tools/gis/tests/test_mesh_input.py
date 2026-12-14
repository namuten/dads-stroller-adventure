import json
import math

import pytest
from shapely.geometry import LineString, Point, Polygon, box

from mesh_input import (building_height, build_chunks, filler_buildings, ginkgo_props, signal_props,
                        split_holes)


def _course(sections, length=300.0, cross=None):
    pts = [[0.0, -float(i)] for i in range(int(length) + 1)]
    walk_left = {"lanes": [-7.5, -6.25, -5.0, -3.3], "road": [-4.5, 4.5], "sidewalk": [-8.0, -4.5],
                 "car_lanes": [{"offset": 2.25, "dir": 1}, {"offset": -2.25, "dir": -1}]}
    return {"length": length, "points": pts,
            "cross": cross or [{"from": 0.0, "to": length, **walk_left}],
            "sections": sections}


def test_chunking():
    route = LineString([(0, 0), (0, -250)])
    big_road = box(-5, -250, 5, 0)                      # 여러 청크에 걸침
    small = box(10, -20, 15, -10)
    chunks = build_chunks({"road": [big_road], "green": [small]}, [], route, size=100.0)
    assert [c["id"] for c in chunks] == [0, 1, 2]
    total = sum(Polygon(p).area for c in chunks for p in c["layers"]["road"])
    assert total == pytest.approx(big_road.area, rel=1e-3)
    greens = [c["id"] for c in chunks for _ in c["layers"]["green"]]
    assert greens == [0]                                 # 정확히 한 청크
    for c in chunks:
        for p in c["layers"]["road"]:
            assert Polygon(p).exterior.is_ccw            # 반시계


def test_split_holes():
    ring = Polygon(box(0, 0, 10, 10).exterior.coords, [box(4, 4, 6, 6).exterior.coords])
    parts = split_holes(ring)
    assert all(len(p.interiors) == 0 for p in parts)
    assert sum(p.area for p in parts) == pytest.approx(ring.area)


def test_building_height():
    assert building_height({"building": "apartments", "height": "47", "building:levels": "15"}) == (47.0, "apartment", False)
    assert building_height({"building": "apartments", "building:levels": "5"}) == (15.0, "apartment", False)
    assert building_height({"building": "apartments"}) == (45.0, "apartment", True)
    assert building_height({"building": "school"}) == (15.0, "school", True)
    assert building_height({"building": "commercial"}) == (9.0, "commercial", True)
    assert building_height({"building": "house"}) == (7.0, "house", True)
    assert building_height({"building": "yes"}) == (6.0, "other", True)


def test_childcare_excluded():
    from mesh_input import building_records
    feats = [{"geometry": {"type": "Polygon", "coordinates": [[[0, 0], [10, 0], [10, 10], [0, 10], [0, 0]]]},
              "properties": {"building": "yes", "amenity": "childcare"}},
             {"geometry": {"type": "Polygon", "coordinates": [[[20, 0], [30, 0], [30, 10], [20, 10], [20, 0]]]},
              "properties": {"building": "school"}}]
    recs = building_records(feats)
    assert len(recs) == 1 and recs[0]["kind"] == "school"


def test_ginkgo_props_spacing():
    secs = [{"from": 0.0, "to": 50.0, "type": "street"}, {"from": 50.0, "to": 200.0, "type": "ginkgo"},
            {"from": 200.0, "to": 300.0, "type": "street"}]
    course = _course(secs)
    props = ginkgo_props(course)
    assert props and all(p["kind"] == "ginkgo" and p["source"] == "game" for p in props)
    for side in (-1, 1):
        zs = sorted(-p["z"] for p in props if (p["x"] > 0) == (side > 0))
        assert zs[0] >= 50.0 and zs[-1] <= 200.0
        gaps = [b - a for a, b in zip(zs[:-1], zs[1:])]
        assert all(abs(g - 7.5) <= 0.1 for g in gaps)
    lanes = course["cross"][0]["lanes"]
    for p in props:
        # 레인 위가 아니다: 모든 레인에서 0.6m 이상 떨어짐
        assert min(abs(p["x"] - o) for o in lanes) >= 0.6
        # 걷는 쪽(왼쪽)은 인도 바깥 끝, 반대쪽은 차도 가장자리(길가)
        assert p["x"] <= -8.0 or 4.5 <= p["x"] <= 6.0


def test_signal_props():
    secs = [{"from": 0.0, "to": 100.0, "type": "street", "signal": False},
            {"from": 100.0, "to": 106.0, "type": "crosswalk", "signal": True, "switch": True},
            {"from": 106.0, "to": 200.0, "type": "street", "signal": False},
            {"from": 200.0, "to": 204.0, "type": "crosswalk", "signal": False, "switch": False},
            {"from": 204.0, "to": 300.0, "type": "street", "signal": False}]
    props = signal_props(_course(secs))
    assert len(props) == 2
    assert all(p["kind"] == "signal" and p["crosswalk"] == 1 for p in props)
    xs = sorted(p["x"] for p in props)
    assert xs[0] < 0 < xs[1]                              # 길 양쪽


def test_filler_buildings_avoid_roads_and_real_buildings():
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    road = box(-4.5, -300, 4.5, 0)
    real = box(-30, -60, -10, -40)
    fill = filler_buildings(course, blocked=[road.buffer(3.5), real], seed=1)
    assert fill
    for b in fill:
        poly = Polygon(b["poly"])
        assert not poly.intersects(road.buffer(3.5)) and not poly.intersects(real)
        assert b["estimated"] is True and b["source"] == "game"
    # 같은 시드 → 같은 결과
    assert fill == filler_buildings(course, blocked=[road.buffer(3.5), real], seed=1)


def test_props_stay_off_lanes_at_inner_corner():
    # 오른쪽으로 꺾는 L자 길, 걷는 쪽 = 오른쪽(모퉁이 안쪽)
    pts = [[0.0, -float(i)] for i in range(60)] + [[float(i), -59.0] for i in range(1, 60)]
    walk_right = {"lanes": [7.5, 6.25, 5.0, 3.3], "road": [-4.5, 4.5], "sidewalk": [4.5, 8.0],
                  "car_lanes": [{"offset": 2.25, "dir": 1}, {"offset": -2.25, "dir": -1}]}
    course = {"length": 118.0, "points": pts, "cross": [{"from": 0.0, "to": 118.0, **walk_right}],
              "sections": [{"from": 0.0, "to": 118.0, "type": "ginkgo"}]}
    from mesh_input import CourseGeom
    cg = CourseGeom(course)
    lane_pts = [cg.pos(s * 0.5, o) for s in range(0, 237) for o in walk_right["lanes"]]
    for p in ginkgo_props(course):
        assert min(math.dist((p["x"], p["z"]), q) for q in lane_pts) >= 0.6


def test_ring_output_is_valid():
    from mesh_input import _ring
    wobbly = Polygon([(0, 0), (10, 0), (10, 0.02), (10.01, 0.03), (10, 10), (0, 10)])
    assert Polygon(_ring(wobbly)).is_valid


def test_ring_repairs_self_touching_polygon():
    from mesh_input import _ring
    pinched = Polygon([(0, 0), (10, 0), (10, 10), (5, 5.00001), (5, 5), (0, 10)])
    assert Polygon(_ring(pinched)).is_valid


def test_ring_valid_after_rounding():
    from mesh_input import _ring
    # 1mm 미만 폭의 가시: 소수 셋째 자리 반올림 뒤 자기 교차가 생기는 모양
    spike = Polygon([(0, 0), (10, 0), (10, 5), (20, 5.0004), (10.0004, 5.0001), (10, 10), (0, 10)])
    assert Polygon(_ring(spike)).is_valid


def test_buildings_clipped_off_walking_corridor():
    from mesh_input import clip_buildings, walking_corridor
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    corridor = walking_corridor(course, margin=1.0)
    recs = [{"geom": box(-12, -60, -6, -40), "height": 15.0, "kind": "school", "estimated": False, "source": "osm"},
            {"geom": box(-40, -60, -20, -40), "height": 9.0, "kind": "house", "estimated": True, "source": "osm"}]
    out = clip_buildings(recs, corridor)
    assert len(out) == 2
    assert not out[0]["geom"].intersects(corridor.buffer(-0.01))
    assert out[0]["clipped"] is True and "clipped" not in out[1]


# ---------- 간판 / 학교 ----------

def _poi(name, x, z, **tags):
    return {"geometry": {"type": "Point", "coordinates": [x, z]}, "properties": {"name": name, **tags}}


def test_sign_on_facade_facing_route():
    from mesh_input import poi_signs
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    bld = [box(10, -60, 20, -40)]
    signs = poi_signs([_poi("CU", 15, -50, shop="convenience")], bld, course)
    assert len(signs) == 1
    sg = signs[0]
    assert sg["kind"] == "sign" and sg["text"] == "CU" and sg["cat"] == "mart" and sg["source"] == "osm"
    assert sg["x"] == pytest.approx(9.85, abs=0.05) and sg["z"] == pytest.approx(-50, abs=0.5)
    assert sg["yaw"] == pytest.approx(-math.pi / 2, abs=0.05)   # 서쪽(길) 쪽을 봄
    assert sg["pole"] is False


def test_sign_without_building_stands_on_pole():
    from mesh_input import poi_signs
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    signs = poi_signs([_poi("논골집", 14, -80, amenity="restaurant")], [], course)
    assert signs[0]["pole"] is True and signs[0]["cat"] == "food"


def test_signs_dedupe_and_skip_non_shops():
    from mesh_input import poi_signs
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    pois = [_poi("헤어드로잉", 15, -50, shop="hairdresser"), _poi("헤어드로잉", 16, -52, shop="hairdresser"),
            _poi("서울포이초등학교", 30, -100, amenity="school"), _poi("정문 앞", 12, -10, amenity="bicycle_rental"),
            _poi("먼가게", 200, -50, shop="bakery")]
    signs = poi_signs(pois, [box(10, -60, 20, -40)], course)
    assert [s["text"] for s in signs] == ["헤어드로잉"]


def test_signs_on_same_facade_do_not_overlap():
    from mesh_input import poi_signs
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    pois = [_poi("가게하나", 15, -50, shop="bakery"), _poi("가게둘", 15, -50.5, shop="bakery")]
    a, b = poi_signs(pois, [box(10, -60, 20, -40)], course)
    assert math.dist((a["x"], a["z"]), (b["x"], b["z"])) >= (a["w"] + b["w"]) / 2


def test_elementary_school_style():
    from mesh_input import style_school
    school = box(0, -100, 100, 0)
    recs = [{"geom": box(10, -30, 60, -15), "height": 15.0, "kind": "school", "estimated": True, "source": "osm"},
            {"geom": box(200, -30, 220, -15), "height": 15.0, "kind": "school", "estimated": True, "source": "osm"}]
    out = style_school(recs, school)
    assert out[0]["kind"] == "elementary" and out[0]["height"] == 14.0
    assert out[1]["kind"] == "school"


def test_school_fence_has_gate_gap():
    from mesh_input import school_fence
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    school = box(-40, -200, -12, -60)       # 길 왼쪽, 가장자리 x=-12
    fence, gate = school_fence(school, course, gate_s=130.0, gap=6.0)
    assert gate["x"] == pytest.approx(-12.0, abs=0.1) and gate["z"] == pytest.approx(-130.0, abs=0.5)
    near_gate = Point(gate["x"], gate["z"]).buffer(2.9)
    assert all(not f.intersects(near_gate) for f in fence)
    assert sum(f.length for f in fence) > 100.0                  # 길 쪽 담장 대부분


def test_school_fence_pushed_out_of_walking_band():
    """OSM 학교 경계가 추정 도로·인도 안에 있으면 담장·교문을 인도 바깥 끝(+0.3m)으로 밀어낸다."""
    from mesh_input import school_fence
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    school = box(-40, -200, -3.5, -60)      # 경계 x=-3.5: 차도 가장자리(-4.5)보다 안쪽
    fence, gate = school_fence(school, course, gate_s=130.0, gap=6.0)
    band = box(-8.29, -300, 8.29, 0)        # 차도 + 인도(-8) + 0.3m
    assert fence and all(not f.intersects(band) for f in fence)
    assert sum(f.length for f in fence) > 100.0
    assert gate["x"] == pytest.approx(-8.3, abs=0.05) and gate["z"] == pytest.approx(-130.0, abs=0.5)
    near_gate = Point(gate["x"], gate["z"]).buffer(2.9)
    assert all(not f.intersects(near_gate) for f in fence)


def test_school_fence_clears_sidewalk_on_non_walking_side():
    """걷지 않는 쪽(인도 정보 없음)이어도 지도 메시에 깔린 같은 폭 인도 바깥으로 민다."""
    from mesh_input import school_fence
    walk_right = {"lanes": [7.5, 6.25, 5.0, 3.3], "road": [-4.5, 4.5], "sidewalk": [4.5, 8.0], "car_lanes": []}
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}], cross=[{"from": 0.0, "to": 300.0, **walk_right}])
    school = box(-40, -200, -4.8, -60)
    fence, gate = school_fence(school, course, gate_s=130.0)
    assert all(not f.intersects(box(-8.29, -300, 0, 0)) for f in fence)
    assert gate["x"] == pytest.approx(-8.3, abs=0.05)


def test_chunking_lines():
    """담장 선은 다각형이 아니라 꺾은선으로 청크에 나뉘어 들어간다 (한 장짜리 철망용)."""
    route = LineString([(0, 0), (0, -250)])
    fence = LineString([(-9, -10), (-9, -180), (-20, -190)])
    chunks = build_chunks({"road": [box(-5, -250, 5, 0)]}, [], route, size=100.0, lines={"fence_line": [fence]})
    lines = [(c["id"], ln) for c in chunks for ln in c["layers"].get("fence_line", [])]
    assert {i for i, _ in lines} == {0, 1}
    assert all(len(ln) >= 2 for _, ln in lines)
    total = sum(LineString(ln).length for _, ln in lines)
    assert total == pytest.approx(fence.length, abs=0.05)
    assert all(LineString(ln).length <= 25.0 + 1e-6 for _, ln in lines)


def test_surface_layers_dirt_not_under_green():
    """운동장·놀이터(dirt)는 잔디(green) 밑에 묻히지 않는다: 겹치면 잔디에서 뺀다."""
    from mesh_input import surface_layers
    extent = box(-100, -100, 100, 100)
    road = box(-5, -100, 5, 100)
    walk = box(5, -100, 8, 100)
    curb = box(4.8, -100, 5, 100)
    green_src = box(20, 0, 60, 40)
    dirt_src = box(30, 10, 50, 30)
    out = surface_layers(extent, road, walk, curb, green_src, dirt_src)
    assert out["dirt"].area == pytest.approx(dirt_src.area, rel=1e-6)
    assert out["green"].intersection(out["dirt"]).area < 1e-6
    assert out["green"].area == pytest.approx(green_src.area - dirt_src.area, rel=1e-6)
    assert out["ground"].intersection(out["green"].union(out["dirt"])).area < 1e-6


# ---------- 국토부 건물 (V-World 대체) ----------
from shapely.geometry import MultiPolygon, mapping  # noqa: E402

from mesh_input import (HEIGHT_DEFAULT, alignment_offsets, drop_daycare, merge_osm, molit_records,  # noqa: E402
                        select_buildings)


def _vw_feat(geom, floors=3, use="02003"):
    return {"type": "Feature", "geometry": mapping(geom),
            "properties": {"id": str(id(geom)), "floors": floors, "use_code": use, "use_name": None,
                           "name": None, "source": "molit"}}


def _vw(geom, floors=3, use="02003"):
    return _vw_feat(geom, floors, use)


def _osm_feat(geom, **props):
    return {"type": "Feature", "geometry": mapping(geom), "properties": {"building": "yes", **props}}


def _osm(geom):
    return {"geom": geom, "height": 6.0, "kind": "other", "estimated": True, "source": "osm"}


def test_molit_height_and_kind():
    r = molit_records([_vw(box(0, 0, 10, 10), floors=5, use="02003")])[0]
    assert (r["height"], r["kind"], r["estimated"], r["source"]) == (15.0, "house", False, "molit")
    r = molit_records([_vw(box(0, 0, 10, 10), floors=15, use="02001")])[0]
    assert (r["height"], r["kind"]) == (45.0, "apartment")
    r = molit_records([_vw(box(0, 0, 10, 10), floors=0, use="03999")])[0]
    assert (r["height"], r["kind"], r["estimated"]) == (HEIGHT_DEFAULT["commercial"], "commercial", True)
    r = molit_records([_vw(box(0, 0, 10, 10), floors=0, use=None)])[0]
    assert (r["height"], r["kind"], r["estimated"]) == (HEIGHT_DEFAULT["other"], "other", True)


def test_merge_osm_keeps_only_disjoint():
    vw = molit_records([_vw(box(0, 0, 10, 10), floors=3)])
    out = merge_osm(vw, [_osm(box(1, 1, 9, 9)), _osm(box(50, 50, 60, 60))])
    assert [r["source"] for r in out] == ["molit", "osm"] and out[1]["geom"].bounds[0] == 50


def test_drop_daycare_keeps_neighbor():
    recs = molit_records([_vw(box(0, 0, 20, 20)), _vw(box(18, 0, 60, 30))])   # 옆 큰 동은 겹침 < 30%
    out = drop_daycare(recs, [box(0, 0, 20, 20)])
    assert len(out) == 1 and out[0]["geom"].bounds[2] == 60


def test_molit_multipolygon_and_hole():
    g = MultiPolygon([box(0, 0, 10, 10).difference(box(3, 3, 6, 6)), box(20, 0, 25, 5)])
    recs = molit_records([_vw(g, floors=4)])
    chunks = build_chunks({}, recs, LineString([(0, 0), (0, -50)]))
    rings = [b["poly"] for c in chunks for b in c["layers"]["buildings"]]
    assert len(rings) >= 3 and all(Polygon(r).is_valid for r in rings)
    assert all(b["source"] == "molit" for c in chunks for b in c["layers"]["buildings"])


def test_alignment_offsets():
    vw = molit_records([_vw(box(0, 0, 10, 10))])
    assert alignment_offsets(vw, [_osm(box(1, 0, 11, 10)), _osm(box(100, 100, 110, 110))]) == [pytest.approx(1.0)]


def test_fallback_without_molit():
    recs, need_filler = select_buildings([_osm_feat(box(0, 0, 10, 10))], None)
    assert need_filler is True and recs[0]["source"] == "osm"
    recs, need_filler = select_buildings([], [_vw_feat(box(0, 0, 10, 10))])
    assert need_filler is False and recs[0]["source"] == "molit"


def test_alignment_ignores_part_whole_pairs():
    # OSM 한 덩어리가 국토부 여러 동을 덮는 경우(같은 건물이 아님)는 위치 비교에서 뺀다
    vw = molit_records([_vw(box(0, 0, 20, 10)), _vw(box(20, 0, 40, 10))])
    assert alignment_offsets(vw, [_osm(box(0, 0, 40, 10))]) == []


def test_map_credit_written_only_with_molit(tmp_path):
    from mesh_input import write_credit
    write_credit(tmp_path, "건물: 국토교통부 GIS건물통합정보")
    assert json.loads((tmp_path / "map_credit.json").read_text()) == {"extra": "건물: 국토교통부 GIS건물통합정보"}
    write_credit(tmp_path, None)
    assert not (tmp_path / "map_credit.json").exists()


def test_load_molit_requires_credit(tmp_path):
    from mesh_input import load_molit
    assert load_molit(tmp_path) == (None, None)
    (tmp_path / "buildings.geojson").write_text(json.dumps({"features": [_vw_feat(box(0, 0, 1, 1))]}))
    with pytest.raises(SystemExit, match="metadata"):
        load_molit(tmp_path)
    (tmp_path / "metadata.json").write_text(json.dumps({"credit": "건물: X"}))
    feats, credit = load_molit(tmp_path)
    assert len(feats) == 1 and credit == "건물: X"
    (tmp_path / "buildings.geojson").write_text(json.dumps({"features": []}))
    with pytest.raises(SystemExit, match="0건"):
        load_molit(tmp_path)


def test_alignment_shift_direction():
    from mesh_input import alignment_shift
    vw = molit_records([_vw(box(0, 0, 10, 10))])
    assert alignment_shift(vw, [_osm(box(1, 0, 11, 10))]) == (pytest.approx(1.0), pytest.approx(0.0))


# ---------- 어린이보호구역 (빨간 포장) ----------
from mesh_input import crosswalk_stripes, zone_band, zone_marks  # noqa: E402


def test_no_zones_unchanged():
    c = _course([{"type": "crosswalk", "from": 40, "to": 46, "switch": True}], length=100.0)
    assert zone_band(c, []).is_empty
    white, yellow = crosswalk_stripes(c, [])
    assert yellow == [] and len(white) == len(crosswalk_stripes(c, None)[0]) > 0


def test_zone_clamped_to_course():
    c = _course([], length=100.0)
    band = zone_band(c, [{"from": 50, "to": 999}])
    assert not band.is_empty and band.bounds[1] >= -101.0


def test_zone_only_near_course():
    c = _course([], length=100.0)
    band = zone_band(c, [{"from": 0, "to": 100}])
    assert band.contains(Point(0, -50)) and not band.contains(Point(10, -50))


def test_stripes_alternate_in_zone():
    c = _course([{"type": "crosswalk", "from": 40, "to": 46, "switch": True}], length=100.0)
    white, yellow = crosswalk_stripes(c, [{"from": 30, "to": 60}])
    assert len(yellow) > 0 and abs(len(yellow) - len(white)) <= 1


def test_marks_avoid_crosswalk():
    c = _course([{"type": "crosswalk", "from": 36, "to": 40}], length=100.0)
    marks = zone_marks(c, [{"from": 30, "to": 90}])
    s30 = [-m["z"] for m in marks if m["mark"] == "30"][0]
    assert s30 >= 46 and all(m["source"] == "user-photo" and m["kind"] == "road_mark" for m in marks)
    assert {m["mark"] for m in marks} == {"30", "zone_text"}


def test_course_road_band_covers_car_lanes():
    from mesh_input import course_road_band
    c = _course([], length=100.0)
    band = course_road_band(c)
    assert band.contains(Point(2.25, -50)) and band.contains(Point(-2.25, -50))   # car_lanes ±2.25
    assert not band.contains(Point(6.0, -50))                                      # 인도 쪽은 아님


def test_zone_band_no_hole_at_sharp_turn():
    # 직각으로 꺾이는 코스: 안쪽 모서리에서 띠가 꼬여 구멍이 나면 안 됨
    pts = [[0.0, -float(i)] for i in range(51)] + [[float(i), -50.0] for i in range(1, 51)]
    c = {"length": 100.0, "points": pts, "sections": [],
         "cross": [{"from": 0.0, "to": 100.0, "lanes": [-7.5, -6.25, -5.0, -3.3], "road": [-4.5, 4.5],
                    "sidewalk": [-8.0, -4.5], "car_lanes": []}]}
    band = zone_band(c, [{"from": 0, "to": 100}], pad=2.5)
    assert band.geom_type == "Polygon" and len(band.interiors) == 0
    assert band.contains(Point(0.0, -48.0)) and band.contains(Point(2.0, -50.0))


def test_double_center_has_no_end_loop():
    from shapely.geometry import LineString, box
    from mesh_input import double_center
    d = double_center([LineString([(0, 0), (10, 0)])])
    assert d.geom_type == "MultiPolygon" and len(d.geoms) == 2
    assert d.intersection(box(10.01, -1, 11, 1)).is_empty  # 끝 너머로 둥근 고리 없음
    assert d.intersection(box(-0.04, -0.04, 0.04, 0.04)).is_empty  # 가운데(원래 선 자리)는 비어 있음


def test_marks_carry_lane_width():
    marks = zone_marks(_course([], length=100.0), [{"from": 0, "to": 80}])
    assert marks and all(m["lane_w"] > 0 for m in marks)


def test_forecourt_band_covers_course_end():
    from mesh_input import forecourt_band
    c = _course([], length=100.0)
    assert forecourt_band(c, None).is_empty
    band = forecourt_band(c, {"last_m": 25, "half_width": 5.0})
    assert abs(band.area - 25 * 10) < 5
    end = c["points"][-1]
    assert band.buffer(0.01).contains(Point(end[0], end[1]))


def test_forecourt_band_extends_past_course_end():
    from mesh_input import forecourt_band
    c = _course([], length=100.0)
    band = forecourt_band(c, {"last_m": 25, "half_width": 5.0, "past_m": 10.0})
    assert abs(band.area - 35 * 10) < 5


# ---------- 도로명 표지판 ----------

def _road(osm_id, name, coords, highway="tertiary"):
    return {"geometry": {"type": "LineString", "coordinates": coords},
            "properties": {"osm_id": osm_id, "osm_type": "way", "name": name, "highway": highway}}


def _street_sign_case():
    course = _course([{"from": 0.0, "to": 300.0, "type": "street"}])
    roads = [_road(1, "가길", [[0, 30], [0, -150]]),
             _road(2, "나길", [[0, -150], [0, -300]]),
             _road(3, "다길", [[-40, -250], [40, -250]]),
             _road(4, None, [[-40, -100], [0, -100]], "residential"),   # 이름 없는 골목
             _road(6, "라길", [[-40, -5], [0, -5]], "residential")]      # 출발 바로 옆 (s < 20)
    from shapely.ops import unary_union
    road_area = unary_union([LineString(r["geometry"]["coordinates"]).buffer(4.5, cap_style="flat") for r in roads])
    return course, roads, road_area


def test_street_signs_at_named_junctions_only():
    from mesh_input import street_name_signs
    course, roads, road_area = _street_sign_case()
    signs = street_name_signs(course, roads, road_area)
    assert [round(s["s"]) for s in signs] == [150, 250]
    assert [[p["text"] for p in s["plates"]] for s in signs] == [["나길", "가길"], ["다길", "나길"]]
    for s in signs:
        assert s["kind"] == "street_sign" and s["source"] == "game" and s["estimated"] is True
        assert s["name_source"] == "osm"


def test_street_signs_skip_start_and_unnamed():
    from mesh_input import street_name_signs
    course, roads, road_area = _street_sign_case()
    signs = street_name_signs(course, roads, road_area)
    assert all(s["s"] >= 20.0 for s in signs)                     # 출발 교차로 제외 (사용자 결정)
    assert not any(abs(s["s"] - 100) < 15 for s in signs)          # 이름 없는 골목 제외
    assert "라길" not in {p["text"] for s in signs for p in s["plates"]}


def test_street_signs_clear_of_lanes_and_roads():
    from mesh_input import CourseGeom, street_name_signs
    course, roads, road_area = _street_sign_case()
    cg = CourseGeom(course)
    avoid = [{"x": -8.3, "z": -146.0, "kind": "lamp"},             # 이 자리엔 다른 소품이 있음
             {"x": -8.3, "z": -241.0, "kind": "ginkgo"}]
    fence = [LineString([(-8.3, -150), (-8.3, -160)])]
    signs = street_name_signs(course, roads, road_area, buildings=fence, avoid=avoid)
    assert len(signs) == 2
    for s in signs:
        p = (s["x"], s["z"])
        assert cg.clear_of_lanes(p, s["s"], margin=0.8)
        assert not road_area.contains(Point(p))
        assert math.dist(p, (-8.3, -146.0)) >= 1.5
        assert math.dist(p, (-8.3, -241.0)) >= 1.5
        assert fence[0].distance(Point(p)) >= 0.5


def test_street_signs_have_no_house_numbers():
    from mesh_input import street_name_signs
    course, roads, road_area = _street_sign_case()
    names = {r["properties"]["name"] for r in roads}
    for s in street_name_signs(course, roads, road_area):
        assert all(p["text"] in names for p in s["plates"])       # 판 글자 = OSM 도로명 그대로
        assert set(s["plates"][0]) == {"text", "yaw", "w"}         # 번호 같은 다른 글자 필드 없음


def test_street_signs_on_real_route():
    from mesh_input import ROOT, street_name_signs
    from shapely.ops import unary_union
    course = json.loads((ROOT / "data" / "course.json").read_text())
    roads = json.loads((ROOT / "data" / "osm" / "roads.geojson").read_text())["features"]
    road_area = unary_union([LineString(r["geometry"]["coordinates"]).buffer(3.0) for r in roads])
    signs = street_name_signs(course, roads, road_area)
    assert len(signs) == 3
    assert all(abs(s["s"] - e) < 8 for s, e in zip(signs, [45, 177, 471]))
    assert [sorted(p["text"] for p in s["plates"]) for s in signs] == [
        ["논현로10길", "논현로12길"], ["개포로22길", "논현로10길"], ["개포로22길", "개포로28길", "언주로7길"]]


def test_street_sign_not_hidden_behind_ginkgo():
    from mesh_input import STREET_SIGN_CROWN, STREET_SIGN_VIEW_BACK, CourseGeom, street_name_signs
    course, roads, road_area = _street_sign_case()
    cg = CourseGeom(course)
    tree = (-8.6, -140.0)                     # 다가오는 시선(교차로 24m 앞 → 걷는 쪽 기둥 자리) 위의 은행나무
    signs = street_name_signs(course, roads, road_area, avoid=[{"x": tree[0], "z": tree[1], "kind": "ginkgo"}])
    s0 = signs[0]
    sv = s0["s"] - STREET_SIGN_VIEW_BACK
    viewer = cg.pos(sv, cg.cross(sv)["lanes"][1])
    assert LineString([viewer, (s0["x"], s0["z"])]).distance(Point(tree)) >= STREET_SIGN_CROWN
