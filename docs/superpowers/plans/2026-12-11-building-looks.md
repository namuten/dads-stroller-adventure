# 건물마다 실제 모습으로 — 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 건물마다 외벽·창문·1층 모습을 다르게 한다. 거리뷰 사진에 보이는 건물은 사진처럼 만들고, 나머지는 데이터 규칙으로 정한다.

**Architecture:**
1. `building_style.py`(새 파일)가 모습 사전과 데이터 규칙을 정한다. `building_styles.json`(사진으로 맞춘 표)이 규칙보다 앞선다.
2. `mesh_input.py`가 건물마다 `style`을 붙인다.
3. `build_map.py`가 외벽 재질 이름에 모습을 담는다(`Wall_<wall>__<window>`). 1층 가게·필로티·차양은 형태로 만든다.
4. `world.gd`가 `Wall_*` 재질을 월드 좌표 기반 셰이더 하나로 바꿔 창문과 벽돌을 그린다. 담장 셰이더와 같은 방식이라 UV는 필요 없다.

**Tech Stack:** Python 3.12(shapely, geopandas, matplotlib 3.11), Blender bpy, Godot 4.7 GDScript·spatial shader(GL Compatibility)

**Spec:** `docs/superpowers/specs/2026-12-11-building-looks-design.md`

## Global Constraints

- 거리뷰 사진(`data/buildings_kr/raw/스크린샷*.png`)은 커밋하지 않고 게임에도 넣지 않는다. 표에는 사진 파일 이름만 적는다.
- 사진 확인 값은 `source: "user-photo"`, 데이터 규칙 값은 `source: "rule"`이며 `estimated: true`다. 확신 없는 짝은 표에 넣지 않는다.
- 국토부 새 필드는 `structure`(A11 구조 이름), `year`(A13 연도, int 또는 null), `is_apt`(원본 A24에 "아파트" 포함 여부, bool)다. 주소 필드는 계속 버린다. 출발점 반경 269m 건물명 제거는 유지한다.
- 모습 사전:
  - wall: `brick_red, brick_brown, tile_white, tile_sky, stone_beige, stone_pink, paint_blue, panel_terracotta, concrete_grey, apt_white`
  - window: `punched, band, curtain, apt_grid`
  - ground: `same, shop, pilotis`
  - awning: `red, yellow, green, none`
- 규칙은 위에서부터 처음 맞는 줄을 쓴다. 순서: 1 학교 → 2 아파트 → 3 업무·6층 이상 근린 → 4 근린 → 5 2000년 이후 비벽돌 공동주택 → 6 주택 → 7 그 밖. 각 줄의 값은 스펙 5-3 표를 그대로 쓴다.
- 후보가 여럿이면 건물 id의 안정 해시(`zlib.crc32`)로 고른다.
- 웹 평균 FPS 30 이상, 최소 25 이상이어야 한다. 셰이더는 GL Compatibility에서 되는 기능만 쓴다(`fwidth`, `fract`, `smoothstep`).
- 기존 확인 항목: Godot 테스트 4개, pytest, 자동 완주 FINISHED, `--no-map` 완주, 국토부 데이터 없을 때의 대체 경로.
- 커밋은 사용자가 한다. 각 Task 끝의 커밋은 메시지 제안이다.

## Review Focus

1. **스타일 표의 id가 데이터에 없을 때**(추출을 다시 했거나 오타): 경고만 내고 규칙으로 넘어가야 하며, 멈추면 안 된다. 테스트: Task 2 `test_unknown_style_id_warns`
2. **스타일 표에 사전에 없는 값이 있을 때**: 멈춰야 한다. 조용히 기본값으로 넘어가면 안 된다. 테스트: Task 2 `test_bad_style_value_raises`
3. **연도나 구조가 비어 있는 건물**(41채): 줄 6이나 7로 가야 하며 오류가 나면 안 된다. 테스트: Task 2 `test_rule_missing_year_structure`
4. **OSM 보조 건물**(국토부 필드가 없음): OSM 층수와 이름으로 규칙을 적용해야 한다. 예: OSM 34층은 아파트. 테스트: Task 2 `test_rule_osm_record`
5. **아주 짧은 벽이나 3m 미만 건물**: 셰이더가 창을 그리지 않거나 1개만 그려야 하고, 깨진 패턴이 나오면 안 된다. 1층 가게 높이는 `min(3.0, height)`다. 테스트: Task 4 `build_map` 단위 확인(높이 2.5m 건물의 가게 면 높이가 2.5m)

---

### Task 1: 추출에 구조·연도·아파트 여부 더하기

**Files:**
- Modify: `tools/gis/extract_buildings.py`(`clean_props`, 상수)
- Test: `tools/gis/tests/test_extract_buildings.py`

**Interfaces:**
- Produces: `buildings.geojson` 속성에 `structure: str|None`, `year: int|None`, `is_apt: bool`을 더한다. 상수 `STRUCT_FIELD = "A11"`, `YEAR_FIELD = "A13"`도 더한다.

- [ ] **Step 1: 테스트 작성.** 기존 `test_clean_props_allowlist`의 기대값에 새 키를 더하고, 아래 테스트를 새로 쓴다.

```python
def test_clean_props_structure_year_apt():
    out = clean_props({ID_FIELD: "B", NAME_FIELD: "개포6차우성아파트8동", STRUCT_FIELD: "벽돌구조", YEAR_FIELD: "1987-11-21"})
    assert (out["structure"], out["year"], out["is_apt"]) == ("벽돌구조", 1987, True)
    out = clean_props({ID_FIELD: "C", YEAR_FIELD: None})
    assert (out["structure"], out["year"], out["is_apt"]) == (None, None, False)
```

`drop_name_near`로 이름을 지워도 `is_apt`는 남아야 한다. 테스트는 `test_drop_name_keeps_is_apt`다.

- [ ] **Step 2: 실패 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests/test_extract_buildings.py -q` → FAIL
- [ ] **Step 3: 구현.** 연도는 문자열 앞 4자리가 숫자일 때만 int로 바꾼다. Timestamp도 받는다.
- [ ] **Step 4: 통과 확인.** 다시 실행해 PASS를 본다. 그다음 `extract_buildings.py data/buildings_kr/raw/AL_D010_11_20261209.zip`을 다시 실행해 240채를 확인한다.
- [ ] **Step 5: 커밋 메시지 제안.** `feat(gis): keep structure, year and apartment flag`

### Task 2: 모습 사전·규칙·사진 표 (`building_style.py`)

**Files:**
- Create: `tools/gis/building_style.py`, `tools/gis/tests/test_building_style.py`, `data/building_styles.json`(처음엔 `[]`)
- Modify: `tools/gis/mesh_input.py`(`molit_records`·`building_records`에 `id`·`structure`·`year`·`is_apt`·`use_code`·`name` 전달, 스타일 붙이기, `build_chunks` 건물 항목에 `style` 출력)

**Interfaces:**
- Produces (`building_style.py`):
  - `WALLS`, `WINDOWS`, `GROUNDS`, `AWNINGS: tuple[str, ...]`
  - `rule_style(rec: dict) -> dict`
    - 입력 rec 키: `kind, height, floors, use_code, structure, year, is_apt, id`
    - 반환: `{wall, window, ground, awning, source: "rule", estimated: True}`
  - `load_styles(path: Path) -> dict[str, dict]`: id → 스타일. 사전에 없는 값이면 `SystemExit`
  - `style_for(rec: dict, table: dict) -> dict`: 표에 있으면 표 값(`source: "user-photo"`, `estimated: False`), 없으면 `rule_style`
  - `pick(key: str, choices: tuple) -> str`: `choices[zlib.crc32(key.encode()) % len(choices)]`
- 표 항목 모양: `{"id": str, "wall", "window", "ground", "awning", "label"?: str, "photo": str, "note": str}`
- `mesh_input.json`의 건물 항목에 `"style": {...}`을 더한다. `label`이 있으면 `props.json`에 `{"kind": "label", "text", "x", "z", "yaw", "h", "source"}`를 더한다. 위치는 길 쪽 벽 맨 위에서 2m 아래다.
- OSM 건물 id는 `"osm:<osm_id>"`이고, OSM 아파트 동 번호는 이름이 숫자일 때 `label`에 넣는다(규칙).

- [ ] **Step 1: 테스트 작성** (`test_building_style.py`)

```python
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
    assert rule_style(_r(use_code=None))["wall"] in ("concrete_grey", "stone_beige")
def test_rule_osm_record():
    assert rule_style(_r(kind="apartment", floors=34, use_code=None, id="osm:1"))["wall"] == "apt_white"
def test_pick_stable():
    assert pick("A1", ("a", "b", "c")) == pick("A1", ("a", "b", "c"))
def test_style_table_wins(tmp_path):
    p = tmp_path / "s.json"
    p.write_text(json.dumps([{"id": "X", "wall": "tile_sky", "window": "punched", "ground": "shop", "awning": "red", "photo": "p.png", "note": "n"}]))
    s = style_for(_r(id="X"), load_styles(p))
    assert (s["wall"], s["source"], s["estimated"]) == ("tile_sky", "user-photo", False)
def test_bad_style_value_raises(tmp_path):
    p = tmp_path / "s.json"; p.write_text(json.dumps([{"id": "X", "wall": "gold", "window": "punched", "ground": "same", "awning": "none"}]))
    with pytest.raises(SystemExit): load_styles(p)
def test_unknown_style_id_warns(capsys):
    # mesh_input.apply_styles: 표 id 중 레코드에 없는 것은 경고만
    apply_styles([{**_r(id="A"), "geom": box(0, 0, 1, 1)}],
                 {"Z": {"wall": "tile_sky", "window": "punched", "ground": "same", "awning": "none"}})
    assert "Z" in capsys.readouterr().out
```

`_r(**kw)`는 기본값(`kind="house", floors=3, height=9, use_code="02000", structure="철근콘크리트구조", year=1995, is_apt=False, id="A"`)에 kw를 덮어쓴 dict다. `apply_styles(records, table) -> list[dict]`은 `mesh_input.py`에 둔다.

- [ ] **Step 2: 실패 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests/test_building_style.py -q` → FAIL
- [ ] **Step 3: 구현.**
  - `building_style.py`를 위 시그니처대로 쓴다.
  - 줄 4(근린) 벽 후보: `("brick_red", "tile_white", "tile_sky", "stone_beige", "stone_pink", "paint_blue")`. window 후보: `("punched", "band")`. 차양 후보: `("red", "yellow", "green")`
  - `mesh_input.py`: `apply_styles`, 레코드에 필드 전달, `build_chunks` 건물 출력에 `style` 추가, label 소품 추가
  - 대체 경로(국토부 없음)에서도 OSM과 채움 건물에 규칙 스타일을 붙인다.
- [ ] **Step 4: 통과 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests -q` → 전부 PASS. `mesh_input.py`를 실행하면 모든 건물에 `style`이 붙는다(검사 한 줄로 `style` 없는 건물 0개 확인).
- [ ] **Step 5: 커밋 메시지 제안.** `feat(map): pick building looks from data rules`

### Task 3: 사진으로 맞추기 (`data/building_styles.json`)와 확인용 지도

**Files:**
- Create: `tools/gis/style_map.py`(위에서 본 확인 지도 PNG, matplotlib)
- Modify: `data/building_styles.json`

**Interfaces:**
- Consumes: Task 2 표 모양, `data/buildings_kr/buildings.geojson`, `data/osm/pois.geojson`, `data/osm/buildings.geojson`
- Produces:
  - `style_map.py`: `main(out: Path)`로 그림을 그린다. 건물 외곽선은 wall 색으로 칠하고, 사진 건물은 굵은 테두리와 사진 시각(예: `11.37`)을 표시한다. 경로도 함께 그린다.
  - 출력은 저장소 밖 scratchpad에 둔다(집 근처가 보이므로 커밋 안 함).

- [ ] **Step 1: 사진 위치 정하기.** 사진 9장마다 다음 단서를 모은다.
  - 화면 도로명과 방위
  - 가게 이름: OSM POI 이름과 grep으로 맞춘다. 예: `PIZZA`, `오누이`, `헤어뱅크`, `로닉`
  - 건물명: 국토부 `name`. 예: `서전빌딩`
  - 단서로 찍은 위치(코스 s 값)와 보는 방향을 기록한다. 기록은 scratchpad에 둔다.
- [ ] **Step 2: 짝짓기.** 위치에서 그 방향으로 가장 가까운 길가 건물 순서와 사진 속 건물 순서를 맞춘다. 단서(가게·건물명)가 직접 붙은 건물과, 그 바로 옆 1~2채만 넣는다.
- [ ] **Step 3: 표 쓰기.** 고정 항목은 다음과 같다.
  - 서울포이초 교사동: `brick_red`, `band`, `same` (사진 11.39.38, 11.39.50)
  - OSM `125` 아파트: `apt_white`, `apt_grid`, `label: "125"` (11.40.40)
  - 서전빌딩: `brick_red`, `punched`, `shop` (11.37.21)
  - 나머지는 Step 2 결과다. 표를 `load_styles`로 읽어 오류가 없어야 한다.
- [ ] **Step 4: 확인 지도.** `tools/gis/.venv/bin/python tools/gis/style_map.py <scratchpad>/style_map.png`를 실행하고 직접 열어 본다. 사진 건물이 사진 단서 위치에 있는지 확인한다.
- [ ] **Step 5: 커밋 메시지 제안.** `feat(map): match street photos to building looks` (표만 커밋, 사진·지도 그림 제외)

### Task 4: Blender — 재질 이름, 1층 가게·필로티·차양, 어린이집 모델

**Files:**
- Modify: `tools/blender/build_map.py`(`COLORS`, `build_chunk`, `ChunkMesh.walls`)
- Modify: `tools/blender/build_assets.py`(`build_kindergarten`)
- Regenerate: `assets/models/map/Map_*.glb`, `assets/models/Kindergarten.glb`

**Interfaces:**
- Consumes: `mesh_input.json` 건물 `style`
- Produces:
  - 외벽 재질 이름: `Wall_<wall>__<window>`. 예: `Wall_brick_red__punched`. Blender 색은 wall 기본색이다.
  - 1층 재질: `Shop_glass`(가게 유리), `Pilotis_dark`(필로티 안쪽)
  - 차양 재질: `Awning_<color>`
  - 지붕은 지금 `Roof`를 유지한다. 학교 `Bld_elementary`와 `WindowSchool`은 쓰지 않는다.

- [ ] **Step 1: 외벽 만들기.**
  - 건물 벽은 창문 띠를 나누지 않고, `[z0, h]` 한 면(가게·필로티면 `[g, h]`)을 `Wall_*` 재질로 만든다. `g = min(3.0, h)`다.
  - shop: `[0, g]` 면을 `Shop_glass`로 만든다. 길 쪽 벽(경로에서 가장 가까운 변 1~2개)에만 차양 판을 단다. 차양은 폭이 벽 길이, 깊이 1.0m, 높이 `g - 0.3`, 바깥으로 15° 기울인다.
  - pilotis: `[0, g]` 둘레 면을 `Pilotis_dark`로 만들되 0.3m 안쪽으로 밀어 넣는다. 꼭짓점마다 0.4m 기둥을 세운다.
- [ ] **Step 2: 확인.** Blender 실행 로그의 청크별 삼각형 합계가 지금(약 41.8k)의 1.5배 이하인지 본다. `Wall_*` 재질 종류 수도 출력한다(40개 이하).
- [ ] **Step 3: 어린이집 모델.**
  - 위치, 원점, 앞쪽 방향, 문, 도착 게이트(GateBoard·기둥)는 그대로 둔다.
  - 박공지붕·굴뚝·해님 장식은 없애고, 평지붕 2층 상자로 바꾼다(9×7×7m).
  - 외벽: 적갈색 패널 `(0.62, 0.27, 0.18)` + 베이지 석재 기둥·띠 `(0.85, 0.8, 0.7)` + 초록 유리 세로 띠 `(0.45, 0.78, 0.5)` + 1층 큰 유리창과 빨간 차양
  - 미끄럼틀과 화단은 둔다.
  - `build_assets.py -- assets/models Kindergarten`으로 그 모델만 다시 만든다.
- [ ] **Step 4: 다시 만들기.** `build_map.py`를 실행하고 `godot --headless --path . --import`를 실행한다. 둘 다 exit 0이어야 한다.
- [ ] **Step 5: 커밋 메시지 제안.** `feat(map): build shopfronts, pilotis and new daycare look`

### Task 5: Godot — 외벽 셰이더, 동 번호 글자

**Files:**
- Modify: `scripts/world.gd`(`_build_map`의 override, `WALL_SHADER`, `_wall_material(name) -> ShaderMaterial`)
- Modify: `scripts/props.gd`(`"label"` 종류: Label3D, 흰 글씨, 테두리 없음, `h` 높이, 글자 크기 2.5m)

**Interfaces:**
- Consumes: Task 4 재질 이름, Task 2 `props.json` label
- Produces:
  - `world.gd`: 이름이 `Wall_`로 시작하는 재질을 `_wall_material(resource_name)`로 바꾼다. 같은 이름은 사전에 캐시해 재질 하나를 함께 쓴다.
  - 셰이더 uniform: `wall_color, joint_color, brick(0/1), window_mode(0 punched / 1 band / 2 curtain / 3 apt_grid), win_w, win_h, win_gap, trim_color, glass_color, floor_h = 3.0, ground_h(가게·필로티면 3, 아니면 0)`
  - 창 좌표는 담장 셰이더처럼 월드 좌표로 만든다: u = 벽 법선에 수직인 수평 방향 거리, v = 높이
  - 먼 곳 모아레는 `fwidth` 기반으로 평균색에 섞는다(담장 셰이더와 같은 방식)

- [ ] **Step 1: 셰이더와 재질 표 구현.** wall 이름별 색(벽돌 줄눈 포함 여부), window 모드별 크기는 `WALL_LOOKS: Dictionary`에 둔다. 사진 평균색을 참고해 Low Poly 톤으로 정한다.
- [ ] **Step 2: label 소품 구현.** `props.gd`의 `place`에 `"label"`을 더하고, `world.gd`의 `Props.place(..., kinds)` 목록에 `"label"`을 넣는다.
- [ ] **Step 3: 회귀 확인.**

```bash
for t in test_lane_logic test_obstacle_plan test_course test_minimap; do godot --headless --path . -s tests/$t.gd; done   # ALL PASS ×4
godot --headless --path . -- --autostart --autopilot --quit-at=120        # FINISHED
godot --headless --path . -- --autostart --start-s=205 --quit-at=40       # FAILED reason=safety
godot --headless --path . -- --no-map --autostart --autopilot --quit-at=120   # FINISHED
```
  출력에 `SCRIPT ERROR`와 셰이더 컴파일 오류가 0건이어야 한다.
- [ ] **Step 4: 화면 비교.** 사진 9장과 비슷한 s 값과 방향에서 `--start-s= --shot-at= --screenshot=`으로 캡처한다(Task 3에서 기록한 s). 사진과 나란히 직접 보고, 벽 재료와 1층이 맞는지 확인한다. 눈에 띄게 다르면 표나 색을 고친다.
- [ ] **Step 5: FPS.**
  - 데스크톱: `--rendering-method gl_compatibility -- --autostart --autopilot --fps-log --quit-at=60`
  - 웹: 웹 빌드 후 시작 화면 `?fps`를 Chrome에서 측정한다
  - 평균 30 이상, 최소 25 이상이어야 한다
- [ ] **Step 6: 커밋 메시지 제안.** `feat(world): draw windows and bricks with one wall shader`

### Task 6: 문서, QA, 웹 빌드

**Files:**
- Modify: `docs/map-license.md`, `docs/background-replacement-qa.md`, `docs/HANDOFF.md`, `README.md`(필요한 줄만)
- Regenerate: `web/`

- [ ] **Step 1: `map-license.md` 보완값 표에 두 줄 추가.**
  - 건물 모습(사진 확인 `user-photo` / 규칙 `rule`·`estimated`)
  - 거리뷰 사진은 참고만 하며 저장소·게임에 넣지 않음
- [ ] **Step 2: QA 문서에 "건물 모습" 절 추가.** 사진 건물 수, 규칙 건물 수, 비교 캡처 결과, FPS를 적는다.
- [ ] **Step 3: HANDOFF와 README 갱신.** 새 파일(`building_style.py`, `building_styles.json`, `style_map.py`)과 다시 만드는 순서를 적는다.
- [ ] **Step 4: 웹 빌드.** `godot --headless --path . --export-release "Web" web/index.html`
  - `strings web/index.pck | grep -c "스크린샷"` → 0이어야 한다
- [ ] **Step 5: 전체 확인.** pytest, Godot 4개, 시나리오, `grep -rnE "논현로12길 ?[0-9]"` 0건, `git status`에 사진·raw가 없어야 한다.
- [ ] **Step 6: 커밋 메시지 제안.** `docs(map): record building look sources and qa`
