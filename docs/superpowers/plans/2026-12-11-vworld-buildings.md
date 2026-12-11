# 실제 건물로 바꾸기 (국토부 GIS건물통합정보) 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 지어낸 채움 건물 64채를 없애고, 경로 주변 100m 안 건물을 국토부 GIS건물통합정보(공공데이터포털)의 실제 외곽선과 지상층수로 세운다.

**Architecture:**
- 사용자가 받은 SHP 파일에서 새 스크립트 `tools/gis/extract_buildings.py`가 경로 주변만 잘라 낸다. 결과는 로컬 좌표의 `data/buildings_kr/buildings.geojson`이며 허용한 속성만 남긴다.
- `mesh_input.py`는 이 파일이 있으면 국토부 건물을 기본으로 쓰고, OSM 건물은 겹치지 않는 것만 남긴다. 파일이 없으면 지금 동작(OSM 건물 + 채움 건물)을 그대로 쓴다.
- Blender와 Godot 쪽 변경은 출처 표시와, 필요할 때만 먼 건물의 창문을 생략하는 것뿐이다.

**Tech Stack:** Python 3.12(uv venv `tools/gis/.venv`, shapely, pyproj, geopandas, pyogrio), Blender 4 bpy, Godot 4.7 GDScript

**Spec:** `docs/superpowers/specs/2026-12-11-vworld-buildings-design.md`

## Global Constraints

- 집 주소(번지)는 어디에도 넣지 않는다. 다음 확인이 0건이어야 한다.
  - `grep -rnE "논현로12길 ?[0-9]" . --exclude-dir=.git`
- 원본의 주소 속성은 허용 목록으로 버린다. 남기는 속성은 `id`, `floors`, `use_code`, `use_name`, `name`, `source:"molit"`뿐이다.
- 출발점 주변의 건물명은 버린다.
  - 원래 시작점은 출발 교차로(로컬 원점)에서 길 따라 `start_trim_m`(119m) 안에 있다.
  - 그래서 원점에서 반경 `start_trim_m + 150`m 안의 건물명을 버리면, 원래 시작점 150m와 출발 교차로 150m를 모두 덮는다.
  - 트림 전 시작점 좌표는 저장하지 않는다.
- 원본 SHP는 `data/buildings_kr/raw/`(git 제외)나 저장소 밖에 두고, `data/buildings_kr/*`는 Godot export에서 뺀다.
- 좌표는 기존 `geo.Projector`(출발점 중심 tmerc)를 쓴다. x는 동쪽, z는 −북쪽이다.
- 건물 높이는 `floors × 3.0`m다. 층수가 0이거나 없으면 `HEIGHT_DEFAULT[kind]`를 쓰고 `estimated: true`로 둔다.
- `data/buildings_kr/buildings.geojson`이 없을 때의 대체 경로(OSM 건물 + `filler_buildings`)는 지금과 똑같이 동작해야 한다.
- 위치 검증: 겹치는 OSM–국토부 건물 쌍의 중심 거리 중앙값이 2m를 넘으면 멈추고 보고한다. 자동으로 보정하지 않는다.
- 웹 FPS는 평균 30 이상이어야 한다. 최소가 25 미만이면 성능 작업을 한다.
- 이용 조건이 파생 데이터의 공개 재배포를 허용하지 않으면 아무것도 커밋하지 않고 멈춰 사용자와 상의한다.
- `git commit`과 `push`는 사용자가 한다. 각 Task 끝의 "커밋"은 **커밋 메시지 제안**이다(`<type>(<scope>): <subject>`, 50자 이내, 소문자 시작).
- 변경 뒤 확인 항목: Godot 테스트 4개, `tools/gis/.venv/bin/python -m pytest tools/gis/tests -q`, 자동 조종 완주(FINISHED).

## Review Focus

1. **다른 지역 파일을 받았거나 경로 주변이 0건일 때:** 대체 경로로 조용히 넘어가지 말고 오류로 멈춰야 한다(Task 2 `test_read_area_empty`).
2. **MultiPolygon이나 구멍 있는 건물 외곽선:** 기존 `split_holes`와 `_polys`를 거쳐 청크로 들어가야 하고, 깨진 링이 Blender로 넘어가면 안 된다(Task 3 `test_molit_multipolygon_and_hole`).
3. **같은 건물이 파일에 두 번 들어 있을 때(여러 zip을 합친 경우):** 건물 관리번호로 하나만 남겨야 한다(Task 2 `test_dedupe_by_id`).
4. **어린이집 건물이 국토부 건물 데이터에서 여러 동으로 나뉘어 있을 때:** 각각 30% 겹침 기준으로 판정해야 하고, 옆의 큰 동은 남아야 한다(Task 3 `test_drop_daycare_keeps_neighbor`).
5. **좌표계 정보(.prj)가 없는 파일이거나 정리 결과 파일이 없을 때:** 좌표계를 추측하지 말고 멈춰야 한다. `mesh_input.py`는 정리 결과가 없으면 대체 경로로 돈다(Task 2 `test_read_area_no_prj`, Task 3 `test_fallback_without_molit`).

---

### Task 1: 받은 파일 확인과 이용 조건 관문 (코드 커밋 없음)

**Files:**
- Modify: `docs/superpowers/specs/2026-12-11-vworld-buildings-design.md` ("6. 만드는 사람에게 맡기는 것" 아래에 "확인 결과" 절을 더함)

**Interfaces:**
- Produces: Task 2가 쓸 상수 값
  - `ID_FIELD`, `FLOORS_FIELD`, `USE_CODE_FIELD`, `USE_NAME_FIELD`, `NAME_FIELD`
  - 원본 좌표계(`.prj`에서 읽은 EPSG)
  - 출처 문구 `CREDIT_TEXT`
  - 버릴 속성 목록

- [ ] **Step 1: 파일 위치 확인.** 사용자가 알려 준 SHP zip 또는 폴더가 있는지 본다. 파일이 저장소 안에 있으면 `data/buildings_kr/raw/`로 옮기기를 제안한다. 이 폴더는 git에서 뺀다.
- [ ] **Step 2: 구조 확인.** 경로 주변 BOX만 읽어서 확인한다.
  - 명령: `tools/gis/.venv/bin/python -I -c "import pyogrio; print(pyogrio.read_info(PATH))"`
  - 확인할 것: 레이어 이름, 좌표계, 피처 수, 필드 목록
  - 결과는 scratchpad에만 저장한다.
- [ ] **Step 3: 필드 고르기.** 필드 목록에서 건물 식별번호, 지상층수, 용도 코드, 용도 이름, 건물명을 고른다. 나머지 가운데 주소 관련 필드(지번, 도로명, 대지위치, 우편번호 등)를 버릴 목록에 기록한다.
- [ ] **Step 4: 정렬 미리보기.** 경로 주변 건물 몇 채를 로컬 좌표로 바꿔 OSM 건물과 중심 거리를 잰다. 기대값은 2m 안이다. 어긋나면 Task 3 Step 5와 같이 멈추고 보고한다.
- [ ] **Step 5: 이용 조건 관문.**
  - 공공누리 제1유형 원문(https://www.kogl.or.kr/info/licenseType1.do)과 데이터 페이지의 이용허락범위를 확인한다. 변경과 2차 저작물, 상업·비상업 이용, 재배포를 확인한다.
  - 허용되면 출처 문구를 정한다. 예: `건물: 국토교통부 GIS건물통합정보`
  - **허용되지 않거나 불분명하면 여기서 멈추고 사용자에게 보고한다.**
- [ ] **Step 6: 결과 기록.** 위 결과를 스펙의 "확인 결과" 절에 적는다.

### Task 2: `extract_buildings.py` — 경로 주변 잘라 정리하기

**Files:**
- Create: `tools/gis/extract_buildings.py`
- Create: `tools/gis/tests/test_extract_buildings.py`
- Modify: `.gitignore` (`data/buildings_kr/raw/` 추가)
- Modify: `export_presets.cfg:10` (`exclude_filter`에 `data/buildings_kr/*` 추가)

**Interfaces:**
- Consumes:
  - Task 1의 상수
  - `geo.Projector(origin_lat, origin_lon)`. 원점 경위도는 `data/osm/map_metadata.json`에서 읽는다(필드 이름은 파일에서 확인).
  - `data/osm/route.geojson`, `config.json`의 `buffer_m`과 `start_trim_m`
- Produces:
  - `data/buildings_kr/buildings.geojson`: FeatureCollection, 로컬 좌표 (x, z)
    - 속성: `{id, floors, use_code, use_name, name, source:"molit"}`
    - `name`은 없으면 `null`이다.
  - `data/buildings_kr/metadata.json`: `{source_file, base_date, crs, count, credit, license, license_url}`
  - 순수 함수:
    - `clean_props(raw: dict) -> dict`: 허용 목록만 남긴다. 층수는 int로 바꾸고, 변환에 실패하면 0이다.
    - `drop_name_near(props: dict, centroid: tuple[float, float], radius: float) -> dict`: 원점에서 radius 안이거나 이름이 번지 형태(`\d+-\d+`)면 `name=None`이다.
    - `dedupe(features: list[dict]) -> list[dict]`: `id` 기준으로 처음 것만 남긴다.
    - `drop_stale(rows: list[dict], prefixes: list[str]) -> list[dict]`: 원본 건물명(`A24`)이 `config.json` `stale_complexes.names` 가운데 하나로 시작하면 뺀다. 이름을 지우기 전에 적용한다.
    - `read_area(path: Path, bbox_ll: tuple[float, float, float, float]) -> GeoDataFrame`
      - `pyogrio`로 bbox만 읽는다(bbox는 원본 좌표계로 변환).
      - `.prj`가 없으면 `SystemExit("좌표계(.prj)가 없습니다")`다.
      - 결과가 0건이면 `SystemExit("경로 주변 건물이 0건입니다: 파일 지역을 확인하세요")`다.

- [ ] **Step 1: 실패하는 테스트 작성** (`tests/test_extract_buildings.py`)

```python
def test_clean_props_allowlist():
    raw = {ID_FIELD: "B1", FLOORS_FIELD: "5", USE_CODE_FIELD: "02003", USE_NAME_FIELD: "다세대주택",
           NAME_FIELD: "해피빌", "지번": "123-4", "도로명": "논현로", "우편번호": "06000"}
    out = clean_props(raw)
    assert out == {"id": "B1", "floors": 5, "use_code": "02003", "use_name": "다세대주택", "name": "해피빌", "source": "molit"}

def test_clean_props_bad_floors():
    assert clean_props({ID_FIELD: "B2", FLOORS_FIELD: None, USE_CODE_FIELD: None})["floors"] == 0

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
    # EPSG:5186로 작은 SHP 2채(하나는 bbox 안, 하나는 밖)를 써 두고 읽기
    ...
    assert len(read_area(shp, BBOX_LL)) == 1

def test_read_area_no_prj(tmp_path):
    with pytest.raises(SystemExit, match="좌표계"):
        read_area(shp_without_prj, BBOX_LL)

def test_read_area_empty(tmp_path):
    with pytest.raises(SystemExit, match="0건"):
        read_area(shp, FAR_BBOX_LL)
```

필드 이름 상수는 Task 1 결과를 쓴다. 테스트 SHP는 `geopandas.GeoDataFrame.to_file(..., engine="pyogrio")`로 만든다.

- [ ] **Step 2: 실패 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests/test_extract_buildings.py -q` → `ImportError`로 FAIL
- [ ] **Step 3: 순수 함수 구현.** 위 시그니처대로 쓴다. venv에 있는 geopandas 1.2.1과 pyogrio 0.13.0을 쓴다.
- [ ] **Step 4: 통과 확인.** 같은 명령 → PASS
- [ ] **Step 5: `main(path)` 구현.**
  1. 경로 버퍼의 경위도 bbox로 `read_area`를 호출한다.
  2. 로컬 좌표로 바꾸고, 버퍼 폴리곤과 교차하는 것만 남긴다.
  3. `drop_stale`, `clean_props`, `drop_name_near`(radius = `start_trim_m + 150`), `dedupe`를 차례로 적용한다.
  4. `buildings.geojson`과 `metadata.json`을 쓴다.
  - 표준 출력에는 요약만 낸다: `{"buildings": n, "named": k, "floors_missing": m}`
- [ ] **Step 6: 실제 실행.** `tools/gis/.venv/bin/python tools/gis/extract_buildings.py <경로>` → 건물 수가 0보다 크다.
  - 버릴 목록에 있는 필드가 출력에 하나도 없어야 한다: `grep -c` → 0
- [ ] **Step 7: 커밋 메시지 제안.** `feat(gis): extract real buildings from molit gis data`
  - body: 채움 건물을 실제 건물로 바꾸려는 이유, 주소 속성을 버린 이유

### Task 3: `mesh_input.py` — 국토부 건물 합치기

**Files:**
- Modify: `tools/gis/mesh_input.py` (건물 절, `main()`의 `osm_bld`/`fill` 부분)
- Modify: `tools/gis/tests/test_mesh_input.py`

**Interfaces:**
- Consumes: Task 2의 `data/buildings_kr/buildings.geojson`. 기존 `building_records`, `clip_buildings`, `style_school`, `walking_corridor`, `filler_buildings`, `build_chunks`
- Produces:
  - `USE_KIND: dict[str, str]`(용도 코드 앞 2자리 → kind). `01`→house, `02`→house, `02001`(아파트, 5자리 우선)→apartment, `03`·`04`·`07`·`14`→commercial, `10`→school, 나머지→other
  - `molit_records(features: list[dict]) -> list[dict]`: 기존 레코드 모양 `{geom, height, kind, estimated, source:"molit", floors}`
  - `merge_osm(vw: list[dict], osm: list[dict], overlap: float = 0.3) -> list[dict]`: OSM 건물 가운데 어떤 국토부 건물과도 (겹친 면적 / OSM 면적) < overlap인 것만 국토부 건물 데이터 뒤에 붙인다
  - `drop_daycare(records: list[dict], kid_geoms: list, overlap: float = 0.3) -> list[dict]`: (겹친 면적 / 레코드 면적) ≥ overlap인 레코드를 뺀다
  - `alignment_offsets(vw: list[dict], osm: list[dict]) -> list[float]`: 겹치는 쌍마다 중심 거리
  - `select_buildings(osm_feats, vw_feats | None, kid_geoms, corridor, school) -> tuple[list[dict], bool]`: (건물 레코드, filler 필요 여부)

- [ ] **Step 1: 실패하는 테스트 작성**

```python
def test_molit_height_and_kind():
    r = molit_records([_vw(box(0, 0, 10, 10), floors=5, use="02003")])[0]
    assert (r["height"], r["kind"], r["estimated"], r["source"]) == (15.0, "house", False, "molit")
    r = molit_records([_vw(box(0, 0, 10, 10), floors=15, use="02001")])[0]
    assert (r["height"], r["kind"]) == (45.0, "apartment")
    r = molit_records([_vw(box(0, 0, 10, 10), floors=0, use="03999")])[0]
    assert (r["height"], r["kind"], r["estimated"]) == (HEIGHT_DEFAULT["commercial"], "commercial", True)

def test_merge_osm_keeps_only_disjoint():
    vw = molit_records([_vw(box(0, 0, 10, 10), floors=3)])
    osm = [_osm(box(1, 1, 9, 9)), _osm(box(50, 50, 60, 60))]
    out = merge_osm(vw, osm)
    assert [r["source"] for r in out] == ["molit", "osm"] and out[1]["geom"].bounds[0] == 50

def test_drop_daycare_keeps_neighbor():
    kid = box(0, 0, 20, 20)
    recs = molit_records([_vw(box(0, 0, 20, 20)), _vw(box(18, 0, 60, 30))])   # 옆 큰 동은 겹침 < 30%
    assert len(drop_daycare(recs, [kid])) == 1

def test_molit_multipolygon_and_hole():
    g = MultiPolygon([box(0, 0, 10, 10).difference(box(3, 3, 6, 6)), box(20, 0, 25, 5)])
    recs = molit_records([_vw(g, floors=4)])
    chunks = build_chunks({}, recs, LineString([(0, 0), (0, -50)]))
    rings = [b["poly"] for c in chunks for b in c["layers"]["buildings"]]
    assert len(rings) >= 3 and all(Polygon(r).is_valid for r in rings)

def test_alignment_offsets():
    vw = molit_records([_vw(box(0, 0, 10, 10))])
    assert alignment_offsets(vw, [_osm(box(1, 0, 11, 10))]) == [pytest.approx(1.0)]

def test_fallback_without_molit():
    recs, need_filler = select_buildings([_osm_feat(box(0, 0, 10, 10))], None, [], Polygon(), None)
    assert need_filler is True and recs[0]["source"] == "osm"
    recs, need_filler = select_buildings([], [_vw_feat(box(0, 0, 10, 10))], [], Polygon(), None)
    assert need_filler is False and recs[0]["source"] == "molit"
```

`_vw`/`_osm`/`_vw_feat`/`_osm_feat`는 테스트 안의 작은 도우미다. `_vw(geom, floors=3, use="02003")`는 국토부 건물 데이터 geojson 피처를 만든다. `build_chunks`가 구멍과 MultiPolygon 레코드를 받으려면 레코드의 `geom`이 `split_holes`와 `_polys`를 거쳐야 한다. 지금 `build_chunks`의 건물 처리 방식을 확인해 같은 경로로 넣는다.

- [ ] **Step 2: 실패 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests/test_mesh_input.py -q` → 새 테스트 FAIL
- [ ] **Step 3: 구현.** 위 함수들을 "건물" 절에 더한다.
  - `main()`: `data/buildings_kr/buildings.geojson`이 있으면 읽는다.
  - 위치 검증: `alignment_offsets`의 중앙값이 2.0을 넘으면 `SystemExit(f"국토부 건물과 OSM 건물 위치가 어긋남: 중앙값 {m:.2f}m, 평균 이동 (dx, dz)=...")`로 멈춘다. 쌍이 3개 미만이면 경고만 출력한다.
  - 처리 순서: `select_buildings` → `clip_buildings` → `style_school` → `drop_daycare`
  - `need_filler`가 False면 `fill = []`로 둔다.
  - 출력 요약에 `molit_buildings`, `osm_kept`, `estimated_height`, `align_median_m`을 더한다.
- [ ] **Step 4: 통과 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests -q` → 전부 PASS(기존 46 + 새 테스트)
- [ ] **Step 5: 실제 실행.** `tools/gis/.venv/bin/python tools/gis/build_course.py && tools/gis/.venv/bin/python tools/gis/mesh_input.py`
  - 기대 결과: `filler: 0`, `molit_buildings > 24`, `align_median_m ≤ 2.0`, `elementary ≥ 1`
  - 어긋남으로 멈추면 **사용자에게 출력 그대로 보고하고 기다린다.**
- [ ] **Step 6: 커밋 메시지 제안.** `feat(map): build buildings from molit footprints`

### Task 4: 지도 다시 만들기, 출처 표시, 성능

**Files:**
- Modify: `tools/gis/mesh_input.py` (`data/map_credit.json` 쓰기)
- Modify: `scripts/main.gd:82` 근처, `scripts/ui.gd:18-21,117-140`, `scripts/minimap.gd:125-128`
- Modify (FPS가 모자랄 때만): `tools/blender/build_map.py` `build_chunk`
- Regenerate: `assets/models/map/Map_*.glb`, `data/props.json`, `data/course.json`, `data/osm/mesh_input.json`

**Interfaces:**
- Consumes: Task 1의 `CREDIT_TEXT`, Task 3의 `mesh_input.json`
- Produces: `data/map_credit.json` = `{"extra": "<CREDIT_TEXT>"}`
  - 국토부 건물을 썼을 때만 쓴다. 대체 경로에서는 파일을 지운다.
  - Godot은 파일이 있으면 OSM 문구 다음 줄(ui)과 뒤(minimap)에 `extra`를 그린다. 없으면 지금과 같다.

- [ ] **Step 1: 출처 파일 쓰기.** `mesh_input.py`에서 `map_credit.json`을 쓰고 지우는 처리를 하고, pytest를 하나 더한다: `test_map_credit_written_only_with_molit`.
- [ ] **Step 2: Godot 출처 표시.**
  - `main.gd`: 지도 모드일 때 `res://data/map_credit.json`을 읽어 `ui.map_credit_extra: String`과 `minimap.credit_extra: String`에 넣는다.
  - `ui.gd`: 출처 패널에 두 번째 줄을 더한다. 글꼴과 색은 `CREDIT_POST`와 같다.
  - `minimap.gd`: OSM 문구 뒤에 `" · "` 대신 `", "`로 이어 붙인다. Jua 글꼴에 `·`가 없기 때문이다.
  - `CREDIT_TEXT`에 Jua 글꼴에 없는 글자가 있으면 바꿔 쓴다. `©`는 `UI.draw_copyright`로 그린다.
- [ ] **Step 3: 지도 다시 만들기.**

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender/build_map.py -- data/osm/mesh_input.json assets/models/map
godot --headless --path . --import
```
  - 기대 결과: Map_00~06.glb 갱신, Blender 출력의 청크별 삼각형 수를 기록한다.
- [ ] **Step 4: 회귀 확인.**

```bash
for t in test_lane_logic test_obstacle_plan test_course test_minimap; do godot --headless --path . -s tests/$t.gd; done
godot --headless --path . -- --autostart --autopilot --quit-at=120      # STATE … FINISHED
godot --headless --path . -- --autostart --start-s=205 --quit-at=40    # FAILED reason=safety
godot --headless --path . -- --no-map --autostart --autopilot --quit-at=120   # FINISHED
```
- [ ] **Step 5: FPS 측정.** `godot --path . --rendering-method gl_compatibility -- --autostart --autopilot --fps-log --quit-at=60`으로 평균과 최소를 기록한다.
  - 평균 30 이상이고 최소 25 이상이면 Step 6을 건너뛴다.
- [ ] **Step 6 (조건부): 먼 건물 창문 생략.**
  - `mesh_input.py`: 경로에서 50m보다 먼 건물에 `"far": true`를 붙인다.
  - `build_map.py`: `far`이면 `walls(..., window=False)`로 만든다.
  - Step 3~5를 다시 한다. 그래도 모자라면 멈추고 측정값을 사용자에게 보고한다.
- [ ] **Step 7: 화면 캡처.** 출발(s=5), 학교 앞(s=205), 도착 직전(s=590)을 `--screenshot`/`--shot-at`으로 캡처해 사용자에게 보여 준다(창 모드, scratchpad 경로).
- [ ] **Step 8: 커밋 메시지 제안.** `feat(map): rebuild map with real buildings and credit`

### Task 5: 문서, QA, 웹 빌드

**Files:**
- Modify: `docs/map-license.md`, `README.md` ("지도 데이터 다시 만들기"), `docs/HANDOFF.md` (2. 현재 상태, 5. 구조, 6. 명령)
- Create: `docs/background-replacement-qa.md`
- Regenerate: `web/`

- [ ] **Step 1: `map-license.md` 갱신.**
  - "출처"에 국토부 GIS건물통합정보(공공데이터포털, 공공누리 제1유형, 기준일, 출처 문구)를 더한다.
  - 파생 데이터 표에 `data/buildings_kr/buildings.geojson`, `data/map_credit.json`을 더한다.
  - 보완값 표: 건물 높이를 `floors × 3m`, 층수 없음이면 종류 기본값(`estimated`)으로 고친다. 채움 건물은 "국토부 건물 데이터가 없을 때만"으로 고친다.
  - 출발점 주변 건물명 제거와 어린이집 겹침 제거 규칙을 더한다.
- [ ] **Step 2: README와 HANDOFF 갱신.** 공공데이터포털에서 파일 받는 법, `extract_buildings.py` 단계, 현재 상태(실제 건물 수, FPS)를 적는다.
- [ ] **Step 3: QA 문서 작성.** `background-replacement-qa.md`는 원래 지시서 5단계 항목별로 확인 방법, 결과, 근거(명령 출력, 캡처)를 표로 적는다. 항목은 다음과 같다.
  - 지리 배치, 도로와 건물 위치(정렬 중앙값), 인도 연속성
  - 이동, 카메라, 미션과 UI, 회귀, 성능
- [ ] **Step 4: 개인정보와 원본 파일 확인.**

```bash
grep -rnE "논현로12길 ?[0-9]" . --exclude-dir=.git | wc -l      # 0
git status --porcelain | grep -E "data/buildings_kr/raw|\.(shp|dbf|shx|prj)$" | wc -l  # 0
```
- [ ] **Step 5: 웹 빌드와 확인.** `godot --headless --path . --export-release "Web" web/index.html`
  - 로컬 서버(127.0.0.1)에서 열어 화면을 보고 FPS 로그를 확인한다.
  - `web/index.pck`에 `data/buildings_kr`가 없어야 한다: `strings web/index.pck | grep -c "data/buildings_kr"` → 0
- [ ] **Step 6: 전체 확인.** Global Constraints의 확인 항목 3종을 다시 돌린다. 결과를 QA 문서에 반영한다.
- [ ] **Step 7: 커밋 메시지 제안.** `docs(map): add building data license, qa report and web build`
  - 사용자가 커밋한 뒤 `git show --stat`으로 파일이 빠지지 않았는지 확인한다.
