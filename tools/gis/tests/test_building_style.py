import json

import pytest
from shapely.geometry import box

from building_style import AWNINGS, load_styles, pick, rule_style, style_for
from mesh_input import apply_styles


def _r(**kw):
    base = {"kind": "house", "floors": 3, "height": 9.0, "use_code": "02000", "structure": "철근콘크리트구조",
            "year": 1995, "is_apt": False, "id": "A"}
    return {**base, **kw}


def test_rule_order_school_first():
    s = rule_style(_r(kind="elementary", use_code="10000"))
    assert (s["wall"], s["window"], s["ground"]) == ("brick_red", "band", "same")


def test_rule_apartment_before_brick():
    s = rule_style(_r(use_code="02000", is_apt=True, structure="벽돌구조", year=1984, floors=5))
    assert (s["wall"], s["window"]) == ("apt_white", "apt_grid")


def test_rule_office_and_tall_shop():
    assert rule_style(_r(use_code="14000", floors=4))["window"] == "curtain"
    assert rule_style(_r(use_code="04000", floors=7))["window"] == "curtain"


def test_rule_shop_ground():
    s = rule_style(_r(use_code="03000", floors=4))
    assert s["ground"] == "shop" and s["awning"] in AWNINGS and s["awning"] != "none"


def test_rule_new_villa_pilotis():
    s = rule_style(_r(use_code="02000", floors=5, year=2005, structure="철근콘크리트구조"))
    assert s["ground"] == "pilotis" and s["wall"] in ("stone_beige", "tile_white", "concrete_grey")


def test_rule_old_house_brick():
    assert rule_style(_r(use_code="01000", year=1992))["wall"] in ("brick_red", "brick_brown")


def test_rule_missing_year_structure():
    assert rule_style(_r(use_code="02000", year=None, structure=None))["wall"] in ("brick_red", "brick_brown")
    assert rule_style(_r(use_code=None, kind="other"))["wall"] in ("concrete_grey", "stone_beige")


def test_rule_osm_record():
    assert rule_style(_r(kind="apartment", floors=34, use_code=None, id="osm:1"))["wall"] == "apt_white"


def test_rule_marks_estimated():
    s = rule_style(_r())
    assert s["source"] == "rule" and s["estimated"] is True


def test_pick_stable():
    assert pick("A1", ("a", "b", "c")) == pick("A1", ("a", "b", "c"))


def test_style_table_wins(tmp_path):
    p = tmp_path / "s.json"
    p.write_text(json.dumps([{"id": "X", "wall": "tile_sky", "window": "punched", "ground": "shop", "awning": "red",
                              "photo": "p.png", "note": "n"}]))
    s = style_for(_r(id="X"), load_styles(p))
    assert (s["wall"], s["source"], s["estimated"]) == ("tile_sky", "user-photo", False)


def test_bad_style_value_raises(tmp_path):
    p = tmp_path / "s.json"
    p.write_text(json.dumps([{"id": "X", "wall": "gold", "window": "punched", "ground": "same", "awning": "none"}]))
    with pytest.raises(SystemExit):
        load_styles(p)


def test_unknown_style_id_warns(capsys):
    out = apply_styles([{**_r(id="A"), "geom": box(0, 0, 1, 1)}],
                       {"Z": {"wall": "tile_sky", "window": "punched", "ground": "same", "awning": "none"}})
    assert "Z" in capsys.readouterr().out
    assert out[0]["style"]["source"] == "rule"


def test_style_notes_hide_names_near_start():
    """출발점 반경(start_trim_m + 150) 안 건물의 note에는 가게·건물 이름을 쓰지 않는다(집 위치 보호)."""
    from pathlib import Path

    from shapely.geometry import shape
    root = Path(__file__).resolve().parents[3]
    table = json.loads((root / "data" / "building_styles.json").read_text())
    cfg = json.loads((root / "tools" / "gis" / "config.json").read_text())
    radius = cfg["start_trim_m"] + 150.0
    bld = root / "data" / "buildings_kr" / "buildings.geojson"
    if not bld.exists():
        pytest.skip("국토부 건물 데이터 없음")
    cent = {f["properties"]["id"]: shape(f["geometry"]).centroid for f in json.loads(bld.read_text())["features"]}
    pois = json.loads((root / "data" / "osm" / "pois.geojson").read_text())["features"]
    words = set()
    for f in pois:
        n = (f["properties"].get("name") or "").strip()
        words.update(w for w in n.replace("(", " ").replace(")", " ").split() if len(w) >= 3)
    words.update(("PIZZA", "헤어뱅크", "미술학원"))
    for e in table:
        c = cent.get(e["id"])
        if c is None or (c.x ** 2 + c.y ** 2) ** 0.5 > radius:
            continue
        hit = [w for w in words if w in e.get("note", "")]
        assert not hit, f"{e['id']} note에 이름 {hit}"
