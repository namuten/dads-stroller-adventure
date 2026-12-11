# 조명과 도로 바닥을 사진처럼 — 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 어린이보호구역의 빨간 포장, 노랑·흰 횡단보도, 노면 표시, 회색 인도를 넣는다. 조명은 사진처럼 색이 또렷하게 맞춘다.

**Architecture:**
- `mesh_input.py`가 `config.json`의 `school_zones` 구간으로 차도를 `road`와 `road_zone`으로 나누고, 횡단보도 줄은 흰색과 노란색 층으로 나눈다.
- `build_map.py`가 새 층에 재질 이름(`AsphaltRed`, `StripeYellow`)을 붙인다.
- `world.gd`가 재질을 바꾸고 조명 값을 맞춘다. 노면 표시는 `props.gd`의 `road_mark` 소품이다.

**Tech Stack:** Python 3.12(shapely), Blender bpy, Godot 4.7 GDScript

**Spec:** `docs/superpowers/specs/2026-12-11-light-and-road-design.md`

## Global Constraints

- `school_zones`: `[{"from": 15, "to": 60, "source": "user-photo", "photo": "스크린샷 2026-12-11 11.37.21.png"}, {"from": 196, "to": 614, "source": "user-photo", "photo": "스크린샷 2026-12-11 11.38.28.png ~ 11.40.40.png"}]` (코스 s, m)
- 그림자 bias, `_split_flat_surfaces`, 담장 셰이더 등 깜빡임 대책 값은 바꾸지 않는다.
- 새 바닥 재질 이름은 `FLAT_MATS`(그림자 안 드리우는 바닥 목록)에 넣는다: `AsphaltRed`, `StripeYellow`.
- 웹 평균 FPS 30 이상, 최소 25 이상이어야 한다.
- 확인 항목: pytest, Godot 테스트 4개, 자동 완주 FINISHED, `--start-s=205` → FAILED reason=safety, `--no-map` FINISHED.
- 커밋은 사용자가 한다. 각 Task 끝의 커밋은 메시지 제안이다.

## Review Focus

1. **`school_zones`가 없거나 비었을 때:** 예전과 똑같은 층이 나와야 한다(`road_zone`, 노란 줄 없음). 테스트: Task 1 `test_no_zones_unchanged`
2. **구간이 코스 길이를 넘을 때(s 614 > 코스 613.6):** 잘라서 처리해야 하며 오류가 나면 안 된다. 테스트: Task 1 `test_zone_clamped_to_course`
3. **교차로처럼 구간 밖 도로가 구간 띠에 닿을 때:** 코스 옆 도로만 빨갛게 하고, 띠 폭은 차도 반폭 + 1m로 제한한다. 테스트: Task 1 `test_zone_only_near_course`
4. **구간 경계에 걸친 횡단보도:** 횡단보도 가운데 s로 판정한다. 테스트: Task 1 `test_stripes_alternate_in_zone`
5. **노면 표시가 횡단보도와 겹칠 때:** 표시는 구간 시작 + 8m에 두되, 그 자리에서 ±5m 안에 횡단보도가 있으면 그 횡단보도 뒤 6m로 옮긴다. 테스트: Task 1 `test_marks_avoid_crosswalk`

---

### Task 1: `mesh_input.py` — 구간 차도, 노란 횡단보도, 노면 표시 위치

**Files:**
- Modify: `tools/gis/config.json`(`school_zones` 추가), `tools/gis/mesh_input.py`
- Test: `tools/gis/tests/test_mesh_input.py`

**Interfaces:**
- Produces:
  - `zone_band(course: dict, zones: list[dict], pad: float = 1.0) -> Polygon | MultiPolygon`: 구간마다 코스 띠. 폭은 그 s의 `road` 반폭 + pad이고, 0.5m 간격 단면을 이어 만든다.
  - `split_zone(road, band) -> tuple[road_plain, road_zone]`
  - `crosswalk_stripes(course, zones=None) -> tuple[list[Polygon], list[Polygon]]`: (흰 줄, 노란 줄). 구간 안 횡단보도는 줄 번호가 짝수면 노랑, 홀수면 흰색이다. 구간 밖은 모두 흰색이다.
    - 기존 호출부(`main`의 `stripes`, 요약 출력)를 새 반환에 맞춘다.
  - `zone_marks(course, zones) -> list[dict]`: 구간마다 진입 쪽에 `{"kind": "road_mark", "mark": "30", ...}`와 `{"kind": "road_mark", "mark": "zone_text", ...}`를 만든다.
    - 공통 키: `x, z, yaw, source: "user-photo", estimated: True`
    - 위치는 코스 가운데 차선(차도 반폭의 −½, 걷는 쪽 반대)이고, 30은 s+8, 글자는 s+12다.
  - `mesh_input.json` 층: `road`(일반), `road_zone`, `crosswalk_stripe`(흰), `crosswalk_stripe_yellow`
  - 구간 안 중앙선은 `marking` 층에 두 줄(±0.15m)로 넣는다.

- [ ] **Step 1: 테스트 작성**

```python
def test_no_zones_unchanged():
    c = _course([...])
    assert zone_band(c, []).is_empty
    white, yellow = crosswalk_stripes(c, [])
    assert yellow == [] and len(white) == len(crosswalk_stripes(c, None)[0])
def test_zone_clamped_to_course():
    c = _course([], length=100.0)
    band = zone_band(c, [{"from": 50, "to": 999}])
    assert not band.is_empty and band.bounds[1] >= -101  # z = -s, 코스 끝 너머로 안 나감
def test_zone_only_near_course():
    c = _course([], length=100.0)
    band = zone_band(c, [{"from": 0, "to": 100}])
    assert band.contains(Point(0, -50)) and not band.contains(Point(10, -50))   # 반폭 4.5 + 1
def test_stripes_alternate_in_zone():
    c = _course([{"type": "crosswalk", "from": 40, "to": 46, "switch": True}], length=100.0)
    white, yellow = crosswalk_stripes(c, [{"from": 30, "to": 60}])
    assert len(yellow) > 0 and abs(len(yellow) - len(white)) <= 1
def test_marks_avoid_crosswalk():
    c = _course([{"type": "crosswalk", "from": 36, "to": 40}], length=100.0)
    marks = zone_marks(c, [{"from": 30, "to": 90}])
    s30 = [-m["z"] for m in marks if m["mark"] == "30"][0]
    assert s30 >= 46 and all(m["source"] == "user-photo" for m in marks)
```
`_course`는 기존 테스트 도우미다. 직선 코스로, z = −s, road는 [−4.5, 4.5]다.

- [ ] **Step 2: 실패 확인.** `tools/gis/.venv/bin/python -m pytest tools/gis/tests/test_mesh_input.py -q` → 새 테스트 FAIL
- [ ] **Step 3: 구현.** `main`이 `config.json`의 `school_zones`를 읽어 위 함수로 층과 props를 만든다. 요약 출력에 `zone_area_m2`, `yellow_stripes`, `road_marks`를 더한다.
- [ ] **Step 4: 통과와 실데이터 확인.** pytest 전체 PASS. `build_course.py && mesh_input.py` 실행 결과는 `yellow_stripes > 0`, `road_marks == 4`, `zone_area_m2 > 0`이어야 한다.
- [ ] **Step 5: 커밋 메시지 제안.** `feat(map): mark school zone roads and crossings`

### Task 2: Blender 재질 + Godot 재질·소품·인도·조명

**Files:**
- Modify: `tools/blender/build_map.py`(`COLORS`·`LAYERS`에 `road_zone` → `AsphaltRed`(0.0, 0.0), `crosswalk_stripe_yellow` → `StripeYellow`(0.03, 0.03))
- Modify: `scripts/world.gd`
  - `FLAT_MATS`에 추가
  - override에 `AsphaltRed`(아스팔트 잡음 + 빨강 ramp `(0.48,0.2,0.18)`~`(0.6,0.28,0.25)`)와 `StripeYellow`(단색 `(0.95,0.75,0.1)`) 추가
  - `_paving_material` 회색 `base (0.74,0.74,0.72) / alt (0.7,0.7,0.68) / grout (0.6,0.6,0.58)`
  - 조명 값 조정
  - `Props.place` kinds에 `"road_mark"` 추가
- Modify: `scripts/props.gd`(`road_mark`)
  - `"30"`: 반지름 1.6m 흰 원판 + 반지름 1.35m 빨간 원판 + 바닥에 눕힌 흰 "30" Label3D
  - `"zone_text"`: 눕힌 흰 "어린이 보호구역" 두 줄, 높이 0.04m
  - 눕힌 글자는 Label3D를 x축 −90°로 돌리고, 진행 방향(yaw)에서 읽히게 한다.

- [ ] **Step 1: 재질·소품 구현 후 지도 다시 만들기.** `build_map.py`와 `godot --import`가 exit 0이어야 한다.
- [ ] **Step 2: 조명 맞추기.**
  - Forward+: `sun.light_energy` 1.2 → 0.9, `env.ambient_light_energy` 0.6, `fog_density` 0.006 → 0.0025, `adjustment_enabled = true`, `adjustment_saturation = 1.2`, `adjustment_contrast = 1.05`
  - Compatibility: `COMPAT_SUN_ENERGY`, `COMPAT_AMBIENT_ENERGY`, `COMPAT_EXPOSURE`를 같은 방향으로 맞춘다. adjustment는 Compatibility에서도 동작하는지 캡처로 확인한다.
  - 두 렌더러로 s = 2, 205, 595를 캡처해 사진과 비교한다. 벽돌·빨간 포장·회색 인도가 또렷하고 하얗게 날아간 면이 없을 때까지 값을 조정한다(1~3회).
- [ ] **Step 3: 회귀 확인.** Global Constraints의 확인 항목을 모두 돌린다. 창 모드 로그에 `SHADER ERROR`나 `SCRIPT ERROR`가 0건이어야 한다.
- [ ] **Step 4: 커밋 메시지 제안.** `feat(world): red school zone paving and photo-like light`

### Task 3: 문서, 비교 그림, 웹 빌드

- [ ] **Step 1: `map-license.md` 보완값 표에 두 줄 추가.**
  - 어린이보호구역 범위(사용자 사진, `config.json` `school_zones`)
  - 노면 표시 위치(추정)
- [ ] **Step 2: QA 문서에 "조명·도로 바닥" 절 추가.** HANDOFF 현재 상태도 갱신한다.
- [ ] **Step 3: 비교 그림.** 사진 3장과 게임 캡처(웹과 같은 렌더러인 Compatibility)를 나란히 놓은 그림을 scratchpad에 만든다(커밋 안 함).
- [ ] **Step 4: 웹 빌드.** `strings web/index.pck | grep -cE "스크린샷|buildings_kr|AL_D010"` → 0이어야 한다. 웹 시작 화면 FPS도 확인한다.
- [ ] **Step 5: 커밋 메시지 제안.** `docs(map): record school zone source and qa`
