import geopandas as gpd
import pytest
from pyproj import Transformer
from shapely.geometry import box

from extract_buildings import (FLOORS_FIELD, ID_FIELD, NAME_FIELD, STRUCT_FIELD, USE_CODE_FIELD, USE_NAME_FIELD,
                               YEAR_FIELD, clean_props,
                               dedupe, drop_name_near, drop_stale, read_area, read_sources)

LON, LAT = 127.05, 37.475
BBOX_LL = (LON - 0.001, LAT - 0.001, LON + 0.001, LAT + 0.001)
FAR_BBOX_LL = (126.90, 37.60, 126.901, 37.601)


def _shp(tmp_path, prj=True):
    x, y = Transformer.from_crs("EPSG:4326", "EPSG:5186", always_xy=True).transform(LON, LAT)
    rows = [{ID_FIELD: "IN", FLOORS_FIELD: 3, USE_CODE_FIELD: "01000", USE_NAME_FIELD: "단독주택",
             NAME_FIELD: None, "A5": "1-1", "geometry": box(x, y, x + 10, y + 10)},
            {ID_FIELD: "OUT", FLOORS_FIELD: 5, USE_CODE_FIELD: "02000", USE_NAME_FIELD: "공동주택",
             NAME_FIELD: "먼아파트", "A5": "2-2", "geometry": box(x + 5000, y, x + 5010, y + 10)}]
    gdf = gpd.GeoDataFrame(rows, crs="EPSG:5186" if prj else None)
    path = tmp_path / "bld.shp"
    gdf.to_file(path, engine="pyogrio", encoding="cp949")
    if not prj:
        (tmp_path / "bld.prj").unlink(missing_ok=True)
    return path


def test_clean_props_allowlist():
    raw = {ID_FIELD: "B1", FLOORS_FIELD: "5", USE_CODE_FIELD: "02003", USE_NAME_FIELD: "다세대주택",
           NAME_FIELD: "해피빌", "A5": "123-4", "A4": "개포동", "A2": "1168010300"}
    assert clean_props(raw) == {"id": "B1", "floors": 5, "use_code": "02003", "use_name": "다세대주택",
                                "name": "해피빌", "source": "molit", "structure": None, "year": None,
                                "is_apt": False}


def test_clean_props_bad_floors():
    out = clean_props({ID_FIELD: "B2", FLOORS_FIELD: None, USE_CODE_FIELD: None, USE_NAME_FIELD: float("nan")})
    assert out["floors"] == 0 and out["use_code"] is None and out["use_name"] is None and out["name"] is None


def test_drop_name_near_start():
    p = {"name": "해피빌"}
    assert drop_name_near(p, (100.0, -100.0), radius=269.0)["name"] is None
    assert drop_name_near(p, (300.0, 0.0), radius=269.0)["name"] == "해피빌"
    assert drop_name_near({"name": "12-3"}, (900.0, 0.0), radius=269.0)["name"] is None


def test_drop_stale_prefix():
    rows = [{NAME_FIELD: "개포시영아파트24동"}, {NAME_FIELD: "개포6차우성아파트8동"}, {NAME_FIELD: None}]
    assert [r[NAME_FIELD] for r in drop_stale(rows, ["개포시영아파트"])] == ["개포6차우성아파트8동", None]


def test_dedupe_by_id():
    fs = [{"properties": {"id": "A"}}, {"properties": {"id": "A"}}, {"properties": {"id": "B"}}]
    assert [f["properties"]["id"] for f in dedupe(fs)] == ["A", "B"]


def test_read_area_bbox_and_crs(tmp_path):
    df = read_area(_shp(tmp_path), BBOX_LL)
    assert list(df[ID_FIELD]) == ["IN"]
    assert df.crs.to_epsg() == 4326
    c = df.geometry.iloc[0].centroid
    assert abs(c.x - LON) < 0.0002 and abs(c.y - LAT) < 0.0002


def test_read_area_no_prj(tmp_path):
    with pytest.raises(SystemExit, match="좌표계"):
        read_area(_shp(tmp_path, prj=False), BBOX_LL)


def test_read_area_empty(tmp_path):
    with pytest.raises(SystemExit, match="0건"):
        read_area(_shp(tmp_path), FAR_BBOX_LL)


def test_read_sources_all_shp_in_zip(tmp_path):
    import zipfile
    (tmp_path / "a").mkdir()
    (tmp_path / "b").mkdir()
    a, b = _shp(tmp_path / "a"), _shp(tmp_path / "b")
    z = tmp_path / "two.zip"
    with zipfile.ZipFile(z, "w") as zf:
        for d, stem in ((a.parent, "a"), (b.parent, "b")):
            for f in d.iterdir():
                zf.write(f, f"{stem}/{f.name}")
    df = read_sources([z], BBOX_LL)
    assert list(df[ID_FIELD]) == ["IN", "IN"]          # 두 shp 모두 읽음 (중복은 dedupe가 처리)


def test_read_sources_no_shp(tmp_path):
    import zipfile
    z = tmp_path / "empty.zip"
    with zipfile.ZipFile(z, "w") as zf:
        zf.writestr("readme.txt", "x")
    with pytest.raises(SystemExit, match=".shp"):
        read_sources([z], BBOX_LL)


def test_clean_props_structure_year_apt():
    out = clean_props({ID_FIELD: "B", NAME_FIELD: "개포6차우성아파트8동", STRUCT_FIELD: "벽돌구조", YEAR_FIELD: "1987-11-21"})
    assert (out["structure"], out["year"], out["is_apt"]) == ("벽돌구조", 1987, True)
    out = clean_props({ID_FIELD: "C", YEAR_FIELD: None})
    assert (out["structure"], out["year"], out["is_apt"]) == (None, None, False)


def test_drop_name_keeps_is_apt():
    p = clean_props({ID_FIELD: "B", NAME_FIELD: "어떤아파트1동"})
    out = drop_name_near(p, (0.0, 0.0), radius=269.0)
    assert out["name"] is None and out["is_apt"] is True
