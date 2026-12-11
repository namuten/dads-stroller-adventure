"""국토부 GIS건물통합정보 SHP → 경로 주변 실제 건물(data/buildings_kr/buildings.geojson).

실행: tools/gis/.venv/bin/python tools/gis/extract_buildings.py <AL_D010_*.zip | 폴더 | .shp> [...]
원본은 공공데이터포털 "전국GIS건물통합정보"(공공누리 제1유형). 원본 파일은 커밋하지 않는다(data/buildings_kr/raw/).
주소 성격 필드(고유번호·법정동·지번 등)는 버리고 허용 목록만 남긴다. 출발점 주변 건물명도 버린다.
좌표: x = 동, z = −북 (Godot), 출발점 중심 tmerc (geo.Projector).
"""
from __future__ import annotations

import argparse
import json
import math
import re
from datetime import datetime, timezone
from pathlib import Path

import geopandas as gpd
import pyogrio
import shapely
from pyproj import Transformer
from shapely.geometry import LineString, box, mapping

from geo import Projector

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "data" / "buildings_kr"
CONFIG = Path(__file__).with_name("config.json")

# AL_D010 필드 (2026-12-11 실제 파일로 확인)
ID_FIELD = "A1"          # GIS건물통합식별번호
USE_CODE_FIELD = "A8"    # 건축물용도코드
USE_NAME_FIELD = "A9"    # 건축물용도명
NAME_FIELD = "A24"       # 건물명
FLOORS_FIELD = "A26"     # 지상층수
STRUCT_FIELD = "A11"     # 구조 이름 (벽돌구조, 철근콘크리트구조 …)
YEAR_FIELD = "A13"       # 사용승인일 → 연도만 남김
ENCODING = "cp949"
NAME_RADIUS_EXTRA = 150.0  # 출발 교차로·원래 시작점 주변 건물명 제거 반경 = start_trim_m + 이 값
CREDIT = "건물: 국토교통부 GIS건물통합정보"
LICENSE = "공공누리 제1유형(출처표시)"
LICENSE_URL = "https://www.kogl.or.kr/info/licenseType1.do"
_LOT = re.compile(r"\d+\s*-\s*\d+")


def _blank(v) -> bool:
    return v is None or (isinstance(v, float) and math.isnan(v)) or (isinstance(v, str) and not v.strip())


def clean_props(raw: dict) -> dict:
    """허용 목록만 남긴다(주소 필드는 버림). 층수는 int, 못 읽으면 0."""
    try:
        floors = int(float(raw.get(FLOORS_FIELD)))
    except (TypeError, ValueError):
        floors = 0
    txt = lambda k: None if _blank(raw.get(k)) else str(raw.get(k)).strip()  # noqa: E731
    y = txt(YEAR_FIELD)
    year = int(y[:4]) if y and y[:4].isdigit() else None
    name = txt(NAME_FIELD)
    return {"id": txt(ID_FIELD), "floors": max(floors, 0), "use_code": txt(USE_CODE_FIELD),
            "use_name": txt(USE_NAME_FIELD), "name": name, "source": "molit",
            "structure": txt(STRUCT_FIELD), "year": year, "is_apt": bool(name and "아파트" in name)}


def drop_name_near(props: dict, centroid: tuple[float, float], radius: float) -> dict:
    """원점(출발 교차로)에서 radius 안이거나 번지 꼴 이름이면 건물명을 버린다."""
    name = props.get("name")
    if name and (math.hypot(*centroid) <= radius or _LOT.search(name)):
        return {**props, "name": None}
    return props


def drop_stale(rows: list[dict], prefixes: list[str]) -> list[dict]:
    """철거된 단지(config stale_complexes) 건물을 뺀다 — 원본 건물명 앞부분으로 판정."""
    def stale(r):
        n = r.get(NAME_FIELD)
        return not _blank(n) and any(str(n).startswith(p) for p in prefixes)
    return [r for r in rows if not stale(r)]


def dedupe(features: list[dict]) -> list[dict]:
    seen, out = set(), []
    for f in features:
        i = f["properties"].get("id")
        if i is not None and i in seen:
            continue
        seen.add(i)
        out.append(f)
    return out


def _sources(path: Path) -> list[str]:
    """zip·폴더·.shp → GDAL이 열 .shp 경로 전부."""
    path = Path(path)
    if path.suffix.lower() == ".zip":
        import zipfile
        return [f"/vsizip/{path}/{n}" for n in zipfile.ZipFile(path).namelist() if n.lower().endswith(".shp")]
    if path.is_dir():
        return [str(p) for p in sorted(path.rglob("*.shp"))]
    return [str(path)]


def _read_one(src: str, bbox_ll: tuple[float, float, float, float]) -> gpd.GeoDataFrame:
    crs = pyogrio.read_info(src, encoding=ENCODING).get("crs")
    if not crs:
        raise SystemExit(f"좌표계(.prj)가 없습니다: {src}")
    t = Transformer.from_crs("EPSG:4326", crs, always_xy=True)
    xs, ys = t.transform([bbox_ll[0], bbox_ll[2], bbox_ll[0], bbox_ll[2]], [bbox_ll[1], bbox_ll[1], bbox_ll[3], bbox_ll[3]])
    df = pyogrio.read_dataframe(src, bbox=(min(xs), min(ys), max(xs), max(ys)), encoding=ENCODING)
    if df.crs is None:
        df = df.set_crs(crs)
    df = df.to_crs("EPSG:4326")
    return df[df.intersects(box(*bbox_ll))]


def read_sources(paths: list[Path], bbox_ll: tuple[float, float, float, float]) -> gpd.GeoDataFrame:
    """여러 zip·폴더·.shp 안의 .shp를 모두 읽어 합친다(EPSG:4326). .shp가 없거나 합쳐서 0건이면 멈춘다."""
    import pandas as pd
    srcs = [s for p in paths for s in _sources(p)]
    if not srcs:
        raise SystemExit(f".shp 파일을 찾지 못했습니다: {', '.join(map(str, paths))}")
    df = pd.concat([_read_one(s, bbox_ll) for s in srcs], ignore_index=True)
    df = gpd.GeoDataFrame(df, geometry="geometry", crs="EPSG:4326")
    if len(df) == 0:
        raise SystemExit(f"경로 주변 건물이 0건입니다: 파일 지역을 확인하세요 ({', '.join(map(str, paths))})")
    return df


def read_area(path: Path, bbox_ll: tuple[float, float, float, float]) -> gpd.GeoDataFrame:
    """파일 하나 — read_sources([path], bbox_ll)."""
    return read_sources([path], bbox_ll)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", type=Path, nargs="+", help="AL_D010_*.zip, 풀어 둔 폴더 또는 .shp (여러 개 가능)")
    args = ap.parse_args()
    cfg = json.loads(CONFIG.read_text())
    meta = json.loads((ROOT / "data" / "osm" / "map_metadata.json").read_text())
    proj = Projector(meta["origin"]["lat"], meta["origin"]["lon"])
    route = LineString(json.loads((ROOT / "data" / "osm" / "route.geojson").read_text())["features"][0]["geometry"]["coordinates"])
    area = route.buffer(cfg["buffer_m"])
    area_ll = shapely.transform(area, proj.local_array_to_lonlat)

    df = read_sources(args.paths, area_ll.bounds)
    df = df[df.intersects(area_ll)]
    rows = drop_stale(df.to_dict("records"), cfg.get("stale_complexes", {}).get("names", []))
    radius = cfg.get("start_trim_m", 0) + NAME_RADIUS_EXTRA
    feats = []
    for r in rows:
        g = shapely.transform(r["geometry"], proj.lonlat_array_to_local)
        c = g.centroid
        props = drop_name_near(clean_props(r), (c.x, c.y), radius)
        feats.append({"type": "Feature", "geometry": mapping(shapely.set_precision(g, 0.001)), "properties": props})
    feats = dedupe(feats)
    if not feats:
        raise SystemExit("경로 주변 건물이 0건입니다 (철거 단지 제외 뒤)")

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "buildings.geojson").write_text(json.dumps({"type": "FeatureCollection", "features": feats},
                                                      ensure_ascii=False, separators=(",", ":")))
    (OUT / "metadata.json").write_text(json.dumps({
        "source_file": [p.name for p in args.paths],
        "base_date": max((re.sub(r"\D", "", p.stem)[-8:] for p in args.paths), default=None) or None,
        "crs": "local tmerc (data/osm/map_metadata.json local_crs)", "count": len(feats),
        "credit": CREDIT, "license": LICENSE, "license_url": LICENSE_URL,
        "provider": "국토교통부 국가공간정보센터 — 공공데이터포털 전국GIS건물통합정보",
        "stale_complexes": cfg.get("stale_complexes", {}).get("names", []),
        "extracted_at": datetime.now(timezone.utc).isoformat(timespec="seconds")}, ensure_ascii=False, indent=2))
    print(json.dumps({"buildings": len(feats), "named": sum(1 for f in feats if f["properties"]["name"]),
                      "floors_missing": sum(1 for f in feats if f["properties"]["floors"] == 0),
                      "stale_dropped": len(df) - len(rows)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
