import math

from building_style import (BUILD_MARGIN, _edge_dist, _inside, building_key, facade_tint, roof_items, roof_tone,
                            shop_shutter)

SQ = [(0.0, 0.0), (20.0, 0.0), (20.0, 14.0), (0.0, 14.0)]
PLAIN = {"wall": "tile_white", "window": "punched", "ground": "same", "source": "rule"}


def _inside_box(it, poly):
    corners = [(it["x0"], it["y0"]), (it["x1"], it["y0"]), (it["x1"], it["y1"]), (it["x0"], it["y1"])]
    return all(_inside(x, y, poly) and _edge_dist(x, y, poly) >= BUILD_MARGIN - 1e-6 for x, y in corners)


def test_items_stay_inside_footprint_and_do_not_overlap():
    for k in range(40):
        key = f"{k * 3.1:.1f},{k * 1.7:.1f}"
        items = roof_items(SQ, 12.0, PLAIN, key)
        for it in items:
            assert _inside_box(it, SQ)
        for i, a in enumerate(items):
            for b in items[i + 1:]:
                assert a["x1"] <= b["x0"] or b["x1"] <= a["x0"] or a["y1"] <= b["y0"] or b["y1"] <= a["y0"]


def test_deterministic_and_small_buildings_skipped():
    assert roof_items(SQ, 12.0, PLAIN, "k") == roof_items(SQ, 12.0, PLAIN, "k")
    assert roof_items([(0, 0), (4, 0), (4, 4), (0, 4)], 12.0, PLAIN, "k") == []
    assert roof_items(SQ, 4.0, PLAIN, "k") == []


def test_apartment_gets_only_mech_room():
    apt = {"wall": "apt_white", "window": "apt_grid", "ground": "same", "source": "rule"}
    big = [(0, 0), (40, 0), (40, 30), (0, 30)]
    items = roof_items(big, 45.0, apt, "apt")
    assert len(items) == 1 and items[0]["kind"] == "mech" and math.isclose(items[0]["h"], 1.8)


def test_user_photo_buildings_keep_plain_tint_and_tone_is_known():
    assert facade_tint("x", {"source": "user-photo"}) == (1.0, 1.0, 1.0)
    t = facade_tint("x", PLAIN)
    assert all(0.9 < c < 1.1 for c in t)
    assert roof_tone("x") in ("Roof", "RoofA", "RoofB")
    assert isinstance(shop_shutter("x"), bool)


def test_building_key_is_stable_and_coarse():
    assert building_key(SQ) == building_key(list(SQ))
    assert building_key(SQ) == "10.0,7.0"
