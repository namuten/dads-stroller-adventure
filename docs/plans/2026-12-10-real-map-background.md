# 실제 등원 길 배경 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 600m 직선 가상 코스를 OSM 기반 실제 등원 길(논현로12길 모퉁이 → 다솔어린이집, 약 680m)로 바꾸고, 플레이어·카메라·차량이 그 길을 따라 움직이게 한다.

**Architecture:** Python(OSMnx)이 OSM을 받아 로컬 미터 좌표로 바꾸고, 기하 계산(도로 폴리곤·단면·레인·차선)을 끝낸 결과를 `data/course.json`(게임용), `data/props.json`(나무·신호등 위치), `data/osm/mesh_input.json`(Blender용)으로 낸다. Blender는 폴리곤을 메시로 만들어 청크 GLB로 내보내기만 한다. Godot는 `course.gd`(순수 함수)로 경로 좌표 `s`(이동 거리)·`offset`(경로 오른쪽 거리)을 월드 좌표로 바꿔 모든 배치에 쓴다. 데이터가 없으면 `course.gd`가 기존과 똑같은 600m 직선 코스를 만들어 기존 배경 코드가 그대로 돈다.

**Tech Stack:** Godot 4.7.2 / GDScript, Blender 5.1.0 (bpy, 백그라운드), Python 3.12 venv (uv) + osmnx·geopandas·shapely·pyproj·matplotlib·pytest

**Spec:** [../2026-12-10-real-map-background-design.md](../2026-12-10-real-map-background-design.md) · 분석: [../background-replacement-analysis.md](../background-replacement-analysis.md)

## Global Constraints

- 커밋·푸시는 사용자가 한다. 각 Task 끝에서 커밋 메시지만 제안. 작업 브랜치 `feature/real-map-background`
- 저장소(코드·데이터·문서)에 집 주소 문자열 금지. 출발점은 논현로12길이 논현로와 만나는 모퉁이 노드
- 도착 좌표: (37.476533, 127.054407) — OSM `amenity=childcare` 건물. 이 건물은 지도 메시에서 빼고 `Kindergarten.glb`로 대체
- 서울포이초등학교 부지: OSM way `name=서울포이초등학교`. 은행나무 구간 = 경로 중 학교 부지에서 30m 이내
- 투영 EPSG:32652. 로컬 좌표: Godot `x = 동쪽 m`, `z = -(북쪽 m)`, 원점 = 출발점. Blender X=동, Y=북 (glTF 내보내기 시 Godot 축 자동 변환)
- 경로 오른쪽 = 진행 방향 기준 오른쪽, `offset > 0`. 직선 대체 코스에서 진행 = -Z, 오른쪽 = +X
- 직선 대체 코스 단면은 기존 값 그대로: 레인 오프셋 `[-3.0, -1.5, 0.0, 3.2]`, 차도 `[2.0, 10.0]`, 차선 `[{offset 4.0, dir +1}, {offset 8.0, dir +1}]`, 전 구간 ginkgo, 길이 600
- 속도 4~14 m/s, 기본 8. 횡단보도 접근 구간(횡단보도 시작 15m 전 ~ 끝)만 최저 0
- 신호: 보행 빨강 8초 → 초록 6초 반복. 플레이어가 횡단보도 시작 40m 안에 처음 들어올 때 빨강부터 시작. 신호등 없는 횡단보도에 신호등을 만들지 않음
- 실패: 차와 충돌(`reason=car`) / 안전 점수 0(`reason=safety`). "차도 진입 실패"는 제거
- 은행나무: OSM 기록 없음 → ginkgo 구간 양쪽 7.5m 간격, props에 `"source": "game"`
- 물리 레이어 1 player / 2 road_zone(직선 대체 코스에서도 더는 실패 신호를 내지 않음) / 3 wall / 4 obstacle / **5 car (신규)**
- 웹 빌드 30fps 이상(Compatibility), 데스크톱 60fps. 새 고해상도 텍스처 금지
- `preload` 사용(class_name 금지), 기존 디버그 인자 유지
- 크레딧 문구 그대로: `Map data © OpenStreetMap contributors` / `https://www.openstreetmap.org/copyright`

### 설계 문서에서 구체화한 것 (사용자에게 보고)

- 차폭이 7m 미만인 좁은 골목은 차선 1개(도로 중앙), 마주 오는 차만 다닌다(차끼리 겹침 방지). 7m 이상은 가까운 차선 = 같은 방향, 먼 차선 = 반대 방향
- 레인 0(건물 쪽 끝)은 경로 차량과 겹치지 않는 안전 레인. 차량 회피는 차도 쪽 레인과 횡단보도에서 생긴다

## Review Focus

1. **지도 데이터 없음/손상** — `course.json`이 없거나 JSON이 깨져도 크래시 없이 직선 대체 코스로 실행되고 경고 1줄 출력 → Task 5 테스트 `fallback_on_missing`, `fallback_on_bad_json`
2. **급커브 안쪽 레인** — 모퉁이에서 안쪽 오프셋이 회전 반경보다 크면 위치가 뒤로 접혀 떨림 → 모든 모퉁이 반경 ≥ 최대 |레인·차선 오프셋| + 0.5 (Task 2 `test_corner_radius_covers_offsets`), 직선 위치 연속성 (Task 5 `corner_no_fold`)
3. **인도 없는 보행로 구간에 차** — 학교 옆 이름 없는 길처럼 차도가 없는 곳에 차가 나타나면 안 됨 → Task 2 `test_footway_has_no_car_lanes`, Task 8 재활용 규칙
4. **레인 0과 차선 겹침** — 레인 0에 있으면 경로 차량에 절대 안 부딪혀야 함 → Task 2 `test_lane0_clear_of_cars` (간격 ≥ 0.9 + 0.45 + 0.2 = 1.55m)
5. **접근 구간을 속도 0으로 빠져나옴** — 구간이 끝나는 순간 속도가 0→4로 튀지 않고 가속으로 올라감 → Task 5 `next_speed_leaves_stop_smoothly`

---

### Task 0: 브랜치

- [ ] `cd stroller_game && git checkout -b feature/real-map-background` (커밋 아님)

### Task 1: OSM 수집 + 미리보기 (사용자 확인 지점)

**Files:**
- Create: `tools/gis/requirements.txt`, `tools/gis/config.json`, `tools/gis/geo.py`, `tools/gis/fetch_osm.py`, `tools/gis/preview.py`, `tools/gis/tests/test_geo.py`
- Modify: `.gitignore` (`tools/gis/.venv/`, `data/osm/raw/`, `__pycache__/`)
- Output: `data/osm/{roads,sidewalks,buildings,crossings,route}.geojson`, `data/osm/map_metadata.json`, `data/osm/preview.png`

**Interfaces:**
- Produces: `geo.Projector(origin_lat: float, origin_lon: float)` — `.to_local(lat, lon) -> tuple[float, float]` (Godot x, z), `.to_latlon(x, z) -> tuple[float, float]`
- Produces: GeoJSON은 **로컬 좌표**(x, z)로 저장, `map_metadata.json` 키: `origin {lat, lon}`, `crs "EPSG:32652"`, `fetched_at`, `source "© OpenStreetMap contributors, ODbL 1.0"`, `estimated [ ... ]`, `start_node`, `end {lat, lon}`, `route_length_m`
- `config.json`: `{"start": "auto:논현로12길×논현로", "end": [37.476533, 127.054407], "buffer_m": 100, "crs": "EPSG:32652"}` (주소 없음)

- [ ] `uv venv --python 3.12 tools/gis/.venv && uv pip install -p tools/gis/.venv -r tools/gis/requirements.txt` (osmnx, geopandas, shapely, pyproj, matplotlib, pytest)
- [ ] 테스트 작성 `test_geo.py`: `to_local(origin)==(0,0)`; 원점 북쪽 100m 지점 → `z≈-100 (±0.5)`, `x≈0`; 동쪽 100m → `x≈100`; `to_latlon(to_local(p))≈p` (1e-7)
- [ ] `tools/gis/.venv/bin/pytest tools/gis/tests -q` → FAIL → `geo.py` 구현(pyproj Transformer, 원점 UTM 좌표 차감, z 부호 반전) → PASS
- [ ] `fetch_osm.py`: OSMnx `graph_from_point(dist=1500, network_type="walk")`로 출발 모퉁이(논현로12길 way와 논현로 way가 공유하는 노드) 찾기 → 도착점 최근접 노드까지 `shortest_path(weight="length")` → 경로 100m 버퍼 안 `features_from_polygon`(highway, building, footway, crossing, traffic_signals, street_lamp, leisure/landuse 녹지, amenity=school|childcare) → 로컬 좌표 변환 → 파일 출력. 원본은 `data/osm/raw/`에 캐시, `--refresh` 없으면 재다운로드 안 함. 데이터 없는 레이어는 파일을 만들지 않음
- [ ] `preview.py`: 건물(높이 정보 있음/추정 색 구분), 도로, 인도, 횡단보도(신호 유무 표시), 경로, 학교 부지 30m 버퍼와 겹치는 경로 구간(노랑), 출발·도착 표시 → `preview.png` (1600px)
- [ ] 실행 확인: 경로 길이 650~720m, `route.geojson` 1개 LineString, `data/`에 번지 포함 주소 없음(`grep -rnE "논현로12길 ?[0-9]" data` → 0건)
- [ ] **사용자 확인**: `preview.png`를 보여주고 출발 모퉁이·은행나무 구간 범위·도착 건물 승인 받기. 수정 요청 시 `config.json` 반영 후 재실행
- [ ] 커밋 메시지 제안: `feat(gis): fetch osm data for real kindergarten route`

### Task 2: 코스 데이터 `course.json`

**Files:**
- Create: `tools/gis/course.py` (순수 기하 함수), `tools/gis/build_course.py` (CLI), `tools/gis/tests/test_course.py`
- Output: `data/course.json`

**Interfaces:**
- Consumes: Task 1 GeoJSON, `geo.Projector`
- Produces: `course.json` 스키마 (Task 5·8·9·10이 읽음)
```json
{
  "version": 1, "length": 679.0,
  "points": [[x, z], ...],                       // 경로 중심선, 1m 간격, 모퉁이 둥글게
  "cross": [{"from": s, "to": s,
             "lanes": [o0, o1, o2, o3],          // 레인 0=건물 쪽 … 3=차도 쪽
             "road": [omin, omax] | null,        // 차도 범위(오프셋), 없으면 null
             "sidewalk": [omin, omax] | null,
             "car_lanes": [{"offset": o, "dir": 1 | -1}]}],
  "sections": [{"from": s, "to": s, "type": "street|ginkgo|crosswalk",
                "signal": bool, "inferred": bool}],
  "cross_paths": [{"crosswalk": i, "dir": 1 | -1, "points": [[x, z], ...], "stop_at": m}],
  "kindergarten": {"x": x, "z": z, "yaw": rad}
}
```
- `course.py` 함수: `resample(line, step=1.0) -> list[(x,z)]`, `round_corners(points, radius) -> list`, `cross_section(road_w: float, sidewalk: str, sidewalk_w: float) -> dict` (`lanes/road/sidewalk/car_lanes`), `sections_from(route, school_poly, crossings) -> list[dict]`, `cross_path(road_line, crossing_pt, dir, half_len=60.0) -> dict`

단면 규칙 (`cross_section`, 중심선 = 걷는 길의 도로 중심선, 오프셋 + = 오른쪽):
- 인도 있음(`sidewalk_w > 0`, 쪽 `right|left`; `both`는 `right`로): 인도는 차도 바깥. 레인 0~2 = 인도 안쪽 끝 0.5m 여유를 두고 3등분 지점(건물 쪽 → 연석), 레인 3 = 연석에서 차도 쪽 1.2m
- 인도 없음(차도만): 레인 0 = 오른쪽 가장자리 −0.7m, 레인 1~3 = 1.5m 간격으로 왼쪽, 차도 범위 안으로 클램프
- 차도 없음(footway/path): `road=null`, `car_lanes=[]`, 레인 = 보행로 폭 안 균등 4개(폭 < 3m면 1m 간격 중앙 정렬)
- 차선: 차폭 < 7m → `[{offset: 차도중앙, dir: -1}]`, ≥ 7m → 가까운 쪽 `차도중앙±w/4` dir +1, 먼 쪽 dir −1. 레인 0과 모든 차선 간격 < 1.55m면 그 차선 제거
- 횡단보도 구간 단면: `lanes=[-1.2,-0.4,0.4,1.2]`, `road=null`, `car_lanes=[]`
- 폭: OSM `width` → `lanes×3.0` → 등급 기본값(residential 6.0, service 4.0, living_street 4.5, tertiary 9.0, secondary 14.0), 인도 폭 `sidewalk:width` → 2.0. 기본값을 쓴 항목은 `map_metadata.json.estimated`에 추가

- [ ] 테스트 작성 `test_course.py`:
  - `test_resample_spacing`: 결과 연속 점 간격 1.0±0.01, 끝점 보존
  - `test_corner_radius_covers_offsets`: L자 경로 + 단면(차폭 9, 인도 오른쪽 2.5) → `round_corners` 반경 ≥ max|lanes ∪ car_lanes| + 0.5
  - `test_sidewalk_lanes_order`: 인도 있음 → `lanes` 단조 증가, 0~2는 `sidewalk` 범위 안, 3은 `road` 범위 안
  - `test_alley_lanes`: 차폭 5, 인도 없음 → `lanes[0] == road[1]-0.7`, `car_lanes == [{offset: 0.0, dir: -1}]`
  - `test_footway_has_no_car_lanes`: 차도 없음 → `road is None and car_lanes == []`
  - `test_lane0_clear_of_cars`: 폭 4~16m(0.5 간격) × 인도 유무 전부 → `abs(lanes[0]-c.offset) >= 1.55`
  - `test_ginkgo_section`: 학교 사각형 옆을 지나는 직선 → 사각형에서 30m 이내 부분만 `ginkgo`, 나머지 `street`
  - `test_crosswalk_section`: 경로 위 crossing 점 → 그 점 ±(도로폭/2) 구간 `crosswalk`, 태그 없는 큰 도로 교차는 `inferred: true`
  - `test_cross_path_stop`: `stop_at` = 횡단보도 중심까지 거리 − (횡단보도폭/2 + 1.5)
- [ ] `pytest` → FAIL → `course.py` 구현 → PASS
- [ ] `build_course.py` 구현 후 실행 → `data/course.json`; 확인: `length` 650~720, ginkgo 구간 ≥ 1개, `cross` 구간이 [0, length]를 빈틈없이 덮음, `kindergarten` 좌표가 도착 건물 중심 근처(≤ 15m)
- [ ] 커밋 메시지 제안: `feat(gis): build course data from osm route`

### Task 3: Blender 입력 + 소품 위치

**Files:**
- Create: `tools/gis/mesh_input.py`, `tools/gis/tests/test_mesh_input.py`
- Output: `data/osm/mesh_input.json`, `data/props.json`

**Interfaces:**
- Produces `mesh_input.json`: `{"chunks": [{"id": 0, "center": [x, z], "layers": {"road": [poly], "sidewalk": [poly], "curb": [poly], "crosswalk_stripe": [poly], "marking": [poly], "green": [poly], "ground": [poly], "buildings": [{"poly": [[x,z],...], "height": m, "kind": "apartment|school|commercial|house|other", "estimated": bool}]}}]}` — 폴리곤은 구멍 없는 단순 다각형(구멍 있는 것은 분할), 반시계 방향
- Produces `props.json`: `[{"kind": "ginkgo|tree|lamp|signal", "x": x, "z": z, "yaw": rad, "source": "osm|game", "crosswalk": i?}]`

- [ ] 테스트: `test_chunking`(경로 100m 단위, 모든 폴리곤이 정확히 한 청크에), `test_building_height`(height 태그 > levels×3 > kind 기본값: apartment 45, school 15, commercial 9, house 7, other 6; 기본값이면 `estimated: true`), `test_childcare_excluded`(도착 childcare 건물은 buildings에 없음), `test_ginkgo_props_spacing`(ginkgo 구간 양쪽, 7.5m±0.1 간격, 모두 `source: "game"`, 레인 위가 아니라 인도 바깥 끝/길가), `test_signal_props`(신호 있는 횡단보도마다 양쪽 2개, 없는 곳 0개)
- [ ] `pytest` → FAIL → 구현(shapely `buffer`로 도로 중심선 → 폴리곤, 차도와 인도 `difference`, 횡단보도 줄무늬 0.5m 간격) → PASS
- [ ] 실행 → 두 파일 생성, 건물 수 > 0
- [ ] 커밋 메시지 제안: `feat(gis): export blender mesh input and props`

### Task 4: Blender 지도 GLB + 새 소품 모델

**Files:**
- Create: `tools/blender/build_map.py`
- Modify: `tools/blender/build_assets.py` (TrafficLight, StreetLamp, StreetTree 추가)
- Output: `assets/models/map/Map_00.glb …`, `assets/models/TrafficLight.glb`, `StreetLamp.glb`, `StreetTree.glb`

**Interfaces:**
- Consumes: `mesh_input.json`
- Produces: 청크마다 GLB 1개, 원점 = 로컬 (0,0)(청크 위치를 따로 옮기지 않아도 맞음). 재질 이름 고정: `Asphalt, Paving, Curb, Stripe, Grass, Ground, Bld_apartment, Bld_school, Bld_commercial, Bld_house, Bld_other, Roof, WindowBand`
- `TrafficLight.glb`: 노드 이름 `Red`, `Green`(램프 메시, Godot에서 색 토글), 원점 = 기둥 바닥
- 높이: 차도 0, 인도 0.15, 연석 0.2, 줄무늬·차선 +0.01

- [ ] `build_map.py` 구현: 폴리곤 → bmesh 면 → `triangle_fill`/`beautify` → 인도·연석은 높이만큼 압출, 건물은 높이 압출 + 지붕 띠(+0.3m) + 층마다 창문 띠(3m 간격, 아파트·상가만), 청크·재질별 병합, `export_yup=True` GLB. 실행: `blender -b --factory-startup --python tools/blender/build_map.py -- data/osm/mesh_input.json assets/models/map`
- [ ] 소품 3종 추가(기존 `box/cyl/ico` 헬퍼 사용, 저폴리) → `blender -b --factory-startup --python tools/blender/build_assets.py -- assets/models`
- [ ] 확인: GLB 파일 생성, 청크당 삼각형 < 30k, Blender로 학교 앞·도착 지점 렌더 PNG 2장 (`--render` 옵션) 사용자에게 보여주기
- [ ] 커밋 메시지 제안: `feat(blender): generate map chunks and street props`

### Task 5: `course.gd` + 레인/속도 로직

**Files:**
- Create: `scripts/course.gd`, `tests/test_course.gd`, `tests/fixtures/course_l.json` (북 50m → 동 50m, 모퉁이 반경 6m로 둥글린 점, 단면 1개, 섹션 2개)
- Modify: `scripts/lane_logic.gd`, `tests/test_lane_logic.gd`

**Interfaces:**
- Produces `course.gd` (`extends RefCounted`, preload로 사용):
  - `static func load_or_straight(path: String) -> Course` (없거나 깨지면 `straight()` + `push_warning`)
  - `static func straight(length := 600.0) -> Course` (Global Constraints 값)
  - `var length: float`, `var is_map: bool`
  - `func position_at(s: float, offset := 0.0) -> Vector3` (y=0), `func forward_at(s) -> Vector3`, `func right_at(s) -> Vector3`, `func basis_at(s) -> Basis` (-Z = forward)
  - `func cross_at(s) -> Dictionary` (`lanes, road, sidewalk, car_lanes`), `func section_at(s) -> Dictionary`, `func sections_of(type: String) -> Array`
  - `func in_crosswalk_approach(s) -> int` (해당 crosswalk 섹션 index, 없으면 -1; 범위 = 섹션 from−15 ~ to)
  - `func ground_y(s, offset) -> float` (인도 범위 0.15, 그 외 0.0)
  - `var cross_paths: Array`, `var kindergarten: Dictionary`
- `lane_logic.gd` 변경: `static func lane_offset(cross: Dictionary, lane: int) -> float`, `static func next_speed(v: float, accel: float, dt: float, allow_stop: bool) -> float` (allow_stop이면 [0,14], 아니면 v<4일 때 `ACCELERATION`(6m/s²)으로 4까지 올리고 그 위는 [4,14]). `next_lane`·`clamp_speed`·상수는 유지(`lane_to_x`는 직선 대체 단면 기준으로 남김)

- [ ] 테스트 `test_course.gd` (기존 `_eq` 패턴, 실수는 0.05 허용):
  - `straight_matches_old`: `straight()` → `position_at(10, 3.2) == (3.2,0,-10)`, `forward_at(5)==(0,0,-1)`, `right_at(5)==(1,0,0)`, `cross_at(0).lanes == [-3,-1.5,0,3.2]`, `sections_of("ginkgo")` 1개 [0,600]
  - `l_shape`: fixture → `position_at(0)==(0,0,0)`, `forward_at(10)≈(0,0,-1)`, `forward_at(length-5)≈(1,0,0)`, `right_at(length-5)≈(0,0,1)`
  - `corner_no_fold`: s 0→length 0.25 간격, offset ∈ {-3, 3.2} → 연속 위치 거리 ∈ (0, 0.6]
  - `fallback_on_missing`: `load_or_straight("res://nope.json").is_map == false`, `length == 600`
  - `fallback_on_bad_json`: `tests/fixtures/bad.json`(`{"points":`) → `is_map == false`
  - `approach_zone`: fixture crosswalk 섹션 [40,44] → `in_crosswalk_approach(24) == -1`, `(26) == idx`, `(44) == idx`, `(45) == -1`
- [ ] `test_lane_logic.gd` 추가: `lane_offset(straight cross, 3) == 3.2`; `next_speed(0, 0, 0.1, true) == 0`; `next_speed_leaves_stop_smoothly`: `next_speed(0, 0, 0.1, false) == 0.6`(튀지 않음), `next_speed(3.9, 0, 0.1, false) == 4.0`, `next_speed(20, 0, 0.1, false) == 14`
- [ ] `godot --headless --path . -s tests/test_course.gd` / `test_lane_logic.gd` → FAIL → 구현 → 둘 다 `ALL PASS`, `test_obstacle_plan.gd`도 `ALL PASS`
- [ ] 커밋 메시지 제안: `feat(course): add path course model with straight fallback`

### Task 6: 플레이어·카메라·분할 화면 경로 추종

**Files:**
- Modify: `scripts/player.gd`, `scripts/camera_follow.gd`, `scripts/split_view.gd`, `scripts/main.gd` (course 생성·주입, `--no-map` 인자)

**Interfaces:**
- Consumes: `Course`, `LaneLogic.lane_offset/next_speed`
- Produces (player.gd): `var course: Course`, `var s: float`, `var lateral: float`, `distance_travelled() -> float` (= s), `signal car_hit`, `func hit_by_car() -> void` (active일 때만 1회, 무적 무시), `var allow_stop: bool` (매 프레임 `course.in_crosswalk_approach(s) >= 0`)
- main.gd: `course = Course.load_or_straight("res://data/course.json")`, `--no-map`이면 `Course.straight()`. `_ready`에서 player·camera·world·spawner·cars·kindergarten에 `course` 주입(각 노드 `var course`), `player.course_length = course.length`. HUD 남은 거리는 `course.length` 기준

- [ ] player: `move_and_slide` 대신 `s += speed·dt`, `lateral`을 목표 레인 오프셋으로 `LANE_SWITCH_RATE`(10)로 접근, `global_transform = Transform3D(course.basis_at(s), course.position_at(s, lateral) + Vector3(0, course.ground_y(s, lateral), 0))`. 기울기·통통 연출·흔들림·무적 깜빡임은 `model` 로컬로 그대로
- [ ] camera_follow: 카메라 기준점 `s_cam = s - offset.z`, 옆 위치 `absolute_x ? offset.x : lateral + offset.x`(옆 위치만 `side_smoothing`), 위치 `course.position_at(s_cam, 옆) + up·offset.y`, 바라보는 점 `player 위치 + forward·look_ahead + up·1.0` (`look_at_player`면 기존 `(0,0.9,-0.3)`을 player basis로 회전). 프리셋 값은 그대로
- [ ] split_view: 차도 카메라 `absolute_x` 오프셋 = 현재 단면 `road` 중앙(없으면 `lanes[3] + 2.5`), 매 프레임 갱신
- [ ] 확인: `godot --headless --path . -- --no-map --autostart --quit-at=3` → 오류 0, QUIT 로그 `x≈-1.5 dist≈24`(기존과 같음); 창 모드 `--no-map --screenshot=/tmp/…/a.png --shot-at=2`가 기존 화면과 같은 구도. 지도 모드는 Task 7 후 확인
- [ ] 커밋 메시지 제안: `feat(player): follow course path for player and cameras`

### Task 7: 월드 지도 로드 + 소품 + 어린이집 배치

**Files:**
- Modify: `scripts/world.gd`, `scripts/kindergarten.gd`, `export_presets.cfg` (`include_filter="data/course.json, data/props.json"`, `exclude_filter`에 `data/osm/*` 추가)
- Create: `scripts/props.gd` (props.json → 인스턴스/MultiMesh)

**Interfaces:**
- Consumes: `course`, `assets/models/map/*.glb`, `data/props.json`, `ModelLoader`
- Produces: world.gd `signal player_entered_road` 유지(직선 대체에서만 존재, 더는 main이 실패로 쓰지 않음). `props.gd`: `static func place(parent: Node3D, props: Array, kinds: Array) -> void`

- [ ] world: 하늘·조명 그대로. `course.is_map`이면 `map/*.glb` 전부 인스턴스, 각 MeshInstance3D `visibility_range_end = 200`, `props.gd`로 `tree/lamp` 배치(같은 종류 MultiMesh), 기존 `_build_*` 생략. 아니면 기존 코드 그대로 실행
- [ ] kindergarten: `course.is_map`이면 위치 `(kindergarten.x, 0, kindergarten.z)`, `rotation.y = yaw`; 아니면 기존 위치. 모델·간판·`celebrate()` 그대로
- [ ] 확인: 지도 모드 `--autostart --screenshot --shot-at=1/10/40` 3장 + 도착 근처(`--speed=14 --shot-at=48`) → 사용자에게 보여줌. 오류 0. 스크린샷에 건물이 길 위를 덮지 않음
- [ ] 커밋 메시지 제안: `feat(world): load osm map chunks and place props`

### Task 8: 경로 차량 + 차 충돌 실패

**Files:**
- Modify: `scripts/car_system.gd`, `scripts/main.gd`, `scripts/ui.gd` (시작 화면 문구), `project.godot` (`3d_physics/layer_5="car"`)

**Interfaces:**
- Consumes: `course.cross_at(s).car_lanes`, `player.hit_by_car()`, `player.car_hit`
- Produces: 각 차 `Area3D`(layer 16, mask 1, 차체 크기 박스) → `body_entered`에서 `body.hit_by_car()`. 차 상태 `{s, lane_index, dir, speed}`, 위치 `course.position_at(s, offset)`, 방향 `dir`에 따라 forward 또는 반대
- main.gd: `world.player_entered_road` 연결 제거, `player.car_hit` → `player.stop(); audio "horn"; camera.shake(1.0); _fail("car", "차와 부딪혔어요!\n차가 오는지 잘 보고 다녀요")`
- ui.gd `show_start` 본문의 `차도로는 절대 나가면 안 돼요` → `차와 부딪히면 안 돼요\n횡단보도는 초록불에 건너요`

- [ ] 차 배치: 플레이어 앞 160m / 뒤 40m 범위(기존 상수), 차가 있는 `s`의 `car_lanes`가 비면 그 차는 숨기고 재배치(인도·보행로·횡단보도 구간에 차 없음), 차선 개수가 바뀌는 지점에서 `lane_index`를 새 개수로 클램프. 같은 방향 차가 플레이어 뒤 25m 안에 들어오면 경적 1회
- [ ] 확인 (직선 대체): `--no-map --autostart --auto-right-at=0.5,1.0,1.5 --quit-at=25` → `STATE: FAILED reason=car` (레인 3 = x 3.2, 차선 4.0과 겹침); `--no-map --autostart --quit-at=10` → 실패 없음(레인 1)
- [ ] 확인 (지도): `--autostart --quit-at=10` → 오류 0, 실패 없음
- [ ] 커밋 메시지 제안: `feat(cars): drive cars along course and fail on car hit`

### Task 9: 횡단보도 신호 + 교차 차량 + 멈춤

**Files:**
- Create: `scripts/crosswalk.gd`
- Modify: `scripts/car_system.gd` (교차 차량), `scripts/main.gd` (HUD 안내), `scripts/player.gd` (`allow_stop`)

**Interfaces:**
- Produces `crosswalk.gd` (`extends Node3D`, PAUSABLE): `func setup(index: int, section: Dictionary, course: Course, player: Node3D) -> void`, `enum Light { NONE, RED, GREEN }`, `var light: Light` (신호 없는 곳은 항상 NONE), `func cars_must_stop() -> bool` (= GREEN). 신호등 소품(`TrafficLight.glb`, 없으면 기둥+박스 2개)을 props의 `signal` 위치에 놓고 `Red/Green` 노드 색 토글(꺼짐 = 어두운 회색)
- car_system: 각 `cross_paths` 항목에 차 2대, 플레이어가 그 횡단보도 80m 안일 때만 이동. 경로 끝에 닿으면 처음으로(2~4초 랜덤 대기). `crosswalk.cars_must_stop()`이고 차가 `stop_at` 앞 10m 안이면 `stop_at`에서 정지
- main HUD: `in_crosswalk_approach(s) >= 0`이고 RED → 상단 라벨 아래 `빨간불! S로 멈추기`, GREEN → `초록불! 건너요`, NONE → `차가 오는지 보고 건너요`

- [ ] player: `speed = LaneLogic.next_speed(speed, accel, dt, allow_stop)`; `allow_stop`이고 속도 0이면 모델 걷기 정지(`set_move_speed(0)`)
- [ ] 확인: 신호 있는 첫 횡단보도까지 W 없이 진행해 빨간불에 그대로 건너는 시나리오 `--autostart --speed=14 --quit-at=60` → `STATE: FAILED reason=car` (교차 차량이 다니는 동안 진입); 같은 시나리오에 `--press-at`으로 접근 구간에서 S를 누르고 초록불 뒤 W → 그 횡단보도 통과(로그 `CROSS: i passed`)
- [ ] 일시정지 중 신호 타이머 정지 확인(`--press-at=…:pause` 후 로그 `LIGHT:` 변화 없음)
- [ ] 커밋 메시지 제안: `feat(crosswalk): add traffic signals and cross traffic`

### Task 10: 은행나무 구간 장애물

**Files:**
- Modify: `scripts/obstacle_plan.gd`, `tests/test_obstacle_plan.gd`, `scripts/obstacle_spawner.gd`, `scripts/falling_fruit.gd`

**Interfaces:**
- `Plan.generate(seed: int, length: float, start_safe := START_SAFE, end_safe := END_SAFE) -> Array` (기존 호출 호환), `static func margins_for(length: float) -> Vector2` = `(min(30, length·0.15), min(25, length·0.1))`
- `FallingFruit.setup(pos: Vector3, p_player: Node3D, distance: float)` (`_distance = distance`)
- spawner: ginkgo 섹션마다 `generate(plan_seed + i, to−from, margins…)` 후 각 행 `distance += from`, 위치 `course.position_at(d, lane_offset) + y`, 회전 `course.basis_at(d)`. `plan`은 전체 행을 거리 순으로 합친 배열(자동 조종이 사용). 나무: `course.is_map`이면 props의 `ginkgo`를 기존 `_ginkgo_tree(pos, seed)`로, 아니면 기존 `_plant_trees()`

- [ ] main: ginkgo 섹션에 처음 들어갈 때 `_show_view_name`과 같은 방식의 안내 라벨 `은행나무 길! 열매 조심` 1.5초
- [ ] 테스트 추가: 길이 60~300(20 간격) × 50시드 `is_passable` 참, 길이 ≥ 60이면 행 ≥ 1, `margins_for(600) == (30, 25)`, `margins_for(100) == (15, 10)`
- [ ] FAIL → 구현 → `ALL PASS`
- [ ] 확인: `--no-map --autopilot --autostart --speed=14 --quit-at=50` → `STATE: FINISHED`(기존과 동일), 지도 모드 스크린샷에 은행나무 구간 장애물·나무가 레인 위·인도에 보임
- [ ] 커밋 메시지 제안: `feat(obstacles): limit obstacles to ginkgo section`

### Task 11: 자동 조종·라이선스·문서·웹 빌드·최종 검증

**Files:**
- Modify: `scripts/main.gd` (자동 조종), `scripts/ui.gd` (크레딧), `README.md`
- Create: `docs/map-license.md`

- [ ] 자동 조종: 장애물 회피(기존) + 기본은 레인 0 유지 + 횡단보도 접근 구간에서 RED면 `speed_down` 누름, GREEN 또는 NONE이고 교차 차량이 횡단보도 20m 안에 없으면 `speed_up`
- [ ] ui: 시작·도착 패널 하단에 `Map data © OpenStreetMap contributors` (작은 글씨, `--no-map`이면 생략)
- [ ] `docs/map-license.md`: ODbL 1.0 출처 표시, `data/course.json`·`data/props.json`·`data/osm/*`·`assets/models/map/*`가 파생 데이터베이스일 수 있어 공개 저장소에서는 ODbL로 제공, 게임 화면은 Produced Work로 출처 표시, 은행나무·추정 높이 등 게임에서 보완한 값 목록, 상업 배포 시 검토 항목, Overpass/타일 서버 사용 원칙
- [ ] README: 지도 데이터 재생성 명령(Task 1~4), `--no-map`, 새 규칙·조작(횡단보도 S 멈춤), 크레딧
- [ ] 최종 검증 (모두 통과해야 완료):
  - `test_lane_logic.gd`, `test_obstacle_plan.gd`, `test_course.gd` → ALL PASS; `pytest tools/gis/tests` → 통과
  - 지도 모드 `--autopilot --autostart --quit-at=120` → `STATE: FINISHED`
  - `--no-map --autopilot --autostart --speed=14 --quit-at=50` → `STATE: FINISHED`
  - Task 8·9 실패 시나리오 → `FAILED reason=car`; 은행나무 구간에서 같은 레인 고정(`--autostart` 기본 레인 1) → `FAILED reason=safety` 또는 장애물 HIT 로그
  - `mv data/course.json /tmp/` 후 실행 → 직선 코스로 정상, 경고 1줄 → 원복
  - 스크린샷 4장(출발, 학교 앞 은행나무 길, 횡단보도 대기, 도착) 사용자에게 보여주기
  - `godot --headless --path . --import` → `godot --headless --path . --export-release "Web" web/index.html` → 로컬 서버로 열어 FPS ≥ 30 확인(main.gd에 디버그 인자 `--fps-log` 추가: 1초마다 `FPS: n` 출력, 브라우저 콘솔에서 확인)
  - `grep -rnE "논현로12길 ?[0-9]" . --exclude-dir=.git` → 0건 (번지 포함 주소 없음)
- [ ] 커밋 메시지 제안: `docs(map): add osm license notes and update readme`
