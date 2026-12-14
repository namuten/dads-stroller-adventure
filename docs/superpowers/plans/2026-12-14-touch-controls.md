# 휴대폰·태블릿 터치 조작 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 휴대폰·태블릿 브라우저(가로)에서 화면 버튼으로 처음부터 도착까지 플레이할 수 있게 하고, PC 화면은 그대로 둔다.

**Architecture:** 터치 판정·손가락 추적은 순수 로직(`touch_logic.gd`)으로 분리해 headless로 테스트한다. 화면 노드(`touch_controls.gd`)는 그 로직으로 버튼을 그리고 `InputEventAction`을 `Input.parse_input_event`로 넣는다(기존 디버그 `--press-at`과 같은 경로라 `player.gd`·`main.gd` 입력 처리는 그대로). 터치 모드 진입(판별·화면 늘이기·라벨 이동·문구 교체)은 `main.gd`가 맡는다.

**Tech Stack:** Godot 4.7.2 GDScript, 웹 export(GL Compatibility), `JavaScriptBridge`.

**Spec:** `docs/superpowers/specs/2026-12-14-touch-controls-design.md`

## Global Constraints

- PC(터치 모드 아님) 화면은 글자 크기·라벨 위치·3D 해상도까지 지금과 같아야 한다. `project.godot`의 `display/window/stretch/*`는 추가하지 않는다.
- 터치 모드 = 웹에서 `matchMedia("(pointer: coarse)").matches` 이거나, 첫 `InputEventScreenTouch`가 들어온 뒤. 데스크톱 실행은 두 번째만. `--touch-ui`는 강제 진입. 한 번 들어가면 재시작(씬 다시 불러오기) 후에도 유지(static).
- 터치 모드 화면 늘이기: `get_tree().root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS`, `content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND`, `content_scale_size = Vector2i(1280, 720)`.
- Jua 글꼴에 ← → ↑ ↓ ▲ ▼ ⏸ ·가 없다 → 아이콘은 `draw_*`로 그리고, 화면 문구에도 이 기호를 쓰지 않는다.
- 동작 이름은 기존 그대로: `move_left`, `move_right`, `speed_up`, `speed_down`, `camera_cycle`, `pause`.
- 커밋·push는 사용자가 한다. 각 Task 끝의 "커밋" 단계는 **커밋 메시지 제안**이다(`<type>(<scope>): <subject>`, 50자 이내, body에 이유).
- 매 Task 끝 기본 검증: `for t in test_lane_logic test_obstacle_plan test_course test_minimap test_audio test_touch_logic; do godot --headless --path . -s tests/$t.gd; done` → 모두 `ALL PASS`, `godot --headless --path . -- --autostart --autopilot --quit-at=120` → `STATE: FINISHED`.
- 이 worktree에는 `.godot/`이 없다 → 처음 한 번 `godot --headless --path . --import`. Python은 `/Users/nagee/git/nanymuTen/stroller_game/tools/gis/.venv/bin/python`.
- 집 주소 금지, `스크린샷*.png` 건드리지 않음. 스크린샷·임시 파일은 `/private/tmp/claude-502/s/914437662860/scratchpad/touch/`.

## Review Focus

1. 손가락이 ▲에서 시작해 ▼ 위로 미끄러짐 → ▲는 떼지고 ▼는 눌리지 않아야 한다(손가락은 처음 누른 버튼만 소유). → Task 1 `test_slide_onto_other_button`.
2. ▼를 누른 채 일시정지·탭 전환(앱 포커스 잃음) → 돌아왔을 때 ▼가 눌린 채 남지 않아야 한다. → Task 2 `test_release_on_focus_out`.
3. 터치 노트북에서 키보드 W를 누른 채 터치 ▲를 뗌 → 터치 쪽 release가 키보드 상태를 지우는 건 허용(드묾), 단 터치를 쓰지 않을 땐 아무 이벤트도 내지 않아야 한다. → Task 2 `test_no_events_when_idle`.
4. 재시작(R / 다시 하기) 뒤에도 터치 모드·화면 늘이기·라벨 위치가 유지돼야 한다. → Task 3 시나리오 `--touch-ui --hold`/재시작 스크린샷.
5. 시작·실패·도착 패널이 떠 있을 때 이동 버튼이 패널 버튼 탭을 가로채면 안 된다(이동 버튼은 PLAYING일 때만 보이고 받음). → Task 2 `test_hidden_buttons_ignore_touch`.

---

### Task 1: 순수 터치 로직 (배치·판정·손가락 추적)

**Files:**
- Create: `scripts/touch_logic.gd`
- Test: `tests/test_touch_logic.gd`

**Interfaces:**
- Produces:
  - `const BUTTONS := ["move_left", "move_right", "speed_up", "speed_down", "pause", "camera_cycle"]`
  - `static func layout(view: Vector2, main_ratio: float) -> Dictionary` — 동작 이름 → `Rect2`(정사각형, 버튼 원의 외접 사각형). 지름 `d = clamp(min(view.x, view.y) * 0.18, 96.0, 160.0)`, 여백 `m = min(view.x, view.y) * 0.04`. 메인 영역 너비 `w = view.x * main_ratio`. `move_left`은 왼쪽 아래(`x=m`, `y=view.y-m-d`), `move_right`은 그 오른쪽(`x=m*1.5+d`). `speed_down`은 메인 영역 오른쪽 아래(`x=w-m-d`, `y=view.y-m-d`), `speed_up`은 그 위(`y=view.y-m*1.5-2d`). `pause`·`camera_cycle`은 왼쪽 위, 지름 `d*0.6`, `pause` `x=m`, `camera_cycle` 그 오른쪽, `y=m`.
  - `static func hit(rects: Dictionary, pos: Vector2) -> String` — 원 안(중심 거리 ≤ 반지름)이면 동작 이름, 아니면 `""`.
  - `class Tracker` (RefCounted): `func touch(index: int, pos: Vector2, pressed: bool, rects: Dictionary) -> Array`, `func drag(index: int, pos: Vector2, rects: Dictionary) -> Array`, `func release_all() -> Array`, `func held() -> Array`. 반환값은 `[[action: String, pressed: bool], ...]`(내보낼 이벤트 순서대로). 손가락 하나는 처음 누른 버튼만 소유. 같은 동작을 두 손가락이 누르면 마지막 손가락이 뗄 때만 release.

- [ ] **Step 1: 실패하는 테스트 작성** — `tests/test_touch_logic.gd`(형식은 `tests/test_minimap.gd`와 같이 `extends SceneTree`, `_true`/`_eq` 헬퍼, 끝에 `ALL PASS`):
  - `test_layout_phone`: `layout(Vector2(1560, 720), 2.0/3.0)` → `move_left`·`move_right`·`speed_up`·`speed_down` 사각형이 모두 `x + size.x <= 1560*2/3`(메인 영역 안), 서로 겹치지 않음, `size.x == 129.6`(720*0.18).
  - `test_layout_tablet`: `layout(Vector2(1280, 960), 2.0/3.0)` → 같은 조건, `size.x == 160.0`(상한).
  - `test_hit`: `move_left` 중심 → `"move_left"`, 사각형 모서리(원 밖) → `""`.
  - `test_press_release`: `touch(0, 중심(speed_up), true)` → `[["speed_up", true]]`; `touch(0, 같은 곳, false)` → `[["speed_up", false]]`.
  - `test_two_fingers`: 손가락 0 `speed_up` 누름, 손가락 1 `move_left` 누름 → 각각 이벤트, `held()`에 둘 다.
  - `test_slide_out_releases`: 손가락 0 `speed_down` 누른 뒤 `drag(0, 버튼 밖)` → `[["speed_down", false]]`.
  - `test_slide_onto_other_button`: 손가락 0 `speed_up` 누른 뒤 `drag(0, speed_down 중심)` → `[["speed_up", false]]`만(▼ 눌림 없음).
  - `test_release_all`: 두 손가락 누른 상태 → `release_all()`이 두 동작 모두 `false`, 이후 `held()` 빈 배열.
  - `test_same_action_two_fingers`: 손가락 0·1 모두 `speed_up` → 손가락 0 뗌: 이벤트 없음, 손가락 1 뗌: `[["speed_up", false]]`.
- [ ] **Step 2: 실행해 실패 확인** — `godot --headless --path . -s tests/test_touch_logic.gd` → 스크립트 로드 실패(touch_logic.gd 없음).
- [ ] **Step 3: `scripts/touch_logic.gd` 구현** — 위 Interfaces 그대로. 노드·씬 의존 없음.
- [ ] **Step 4: 실행해 통과 확인** — 같은 명령 → `ALL PASS`.
- [ ] **Step 5: 커밋 메시지 제안** — `feat(touch): add touch button layout and finger tracker`

### Task 2: 터치 버튼 화면 노드

**Files:**
- Create: `scripts/touch_controls.gd`
- Modify: `tests/test_touch_logic.gd`(노드 테스트 추가)

**Interfaces:**
- Consumes: Task 1 `layout`, `hit`, `Tracker`.
- Produces: `scripts/touch_controls.gd` — `extends Control`, `process_mode = PROCESS_MODE_ALWAYS`, `mouse_filter = MOUSE_FILTER_IGNORE`, 전체 화면 앵커.
  - `var main_ratio := 2.0 / 3.0`
  - `var playing := false` — true일 때만 `move_left`·`move_right`·`speed_up`·`speed_down`·`camera_cycle`을 그리고 받는다. `pause`는 `playing`일 때만. false로 바뀌는 순간 `release_all()`.
  - `func set_playing(v: bool) -> void`
  - `func release_all() -> void` — Tracker의 release 이벤트를 모두 내보냄.
  - 입력은 `_input(event)`에서 `InputEventScreenTouch`/`InputEventScreenDrag`만 처리하고, 버튼에 맞으면 `get_viewport().set_input_as_handled()`. 결과 이벤트는 `InputEventAction`(`action`, `pressed`)을 만들어 `Input.parse_input_event`.
  - `NOTIFICATION_APPLICATION_FOCUS_OUT`·`NOTIFICATION_WM_WINDOW_FOCUS_OUT`·`visibility_changed`(숨겨짐) → `release_all()`.
  - 그리기: 반투명 흰 원(`Color(1,1,1,0.28)`, 눌림 `0.55`) + 검은 테두리(알파 0.35) + 흰 아이콘을 `draw_colored_polygon`/`draw_rect`로(삼각형 좌·우·위·아래, 일시정지 두 막대, 시점은 카메라 모양 사각형+원). 크기 변화(`resized`)마다 `layout(size, main_ratio)` 다시 계산.

- [ ] **Step 1: 실패하는 테스트 추가** — 같은 테스트 파일에서 `TouchControls.new()`를 `root`에 붙이고 `size = Vector2(1560, 720)`, `set_playing(true)` 후 `_input(InputEventScreenTouch)`를 직접 호출:
  - `test_node_press_sets_action`: `speed_up` 중심 누름 → `Input.is_action_pressed("speed_up") == true`; 뗌 → false.
  - `test_release_on_focus_out`: `speed_down` 누름 → `notification(NOTIFICATION_APPLICATION_FOCUS_OUT)` → `Input.is_action_pressed("speed_down") == false`.
  - `test_hidden_buttons_ignore_touch`: `set_playing(false)` → `move_left` 중심 누름 → `Input.is_action_pressed("move_left") == false`.
  - `test_no_events_when_idle`: 버튼 밖 터치 → `Input.is_action_pressed` 모든 동작 false, `set_input_as_handled` 안 됨(뷰포트 `is_input_handled() == false`).
  - (`Input.parse_input_event`는 다음 프레임에 반영될 수 있음 → 확인 전 `await process_frame` 또는 `Input.flush_buffered_events()`.)
- [ ] **Step 2: 실행해 실패 확인** → touch_controls.gd 없음.
- [ ] **Step 3: `scripts/touch_controls.gd` 구현** — 위 Interfaces 그대로.
- [ ] **Step 4: 실행해 통과 확인** → `ALL PASS`.
- [ ] **Step 5: 커밋 메시지 제안** — `feat(touch): draw on-screen buttons and emit actions`

### Task 3: 터치 모드 진입 (판별·화면 늘이기·문구·라벨)

**Files:**
- Modify: `scripts/main.gd` (헤더 디버그 인자 목록, `_ready`, `_setup_views`, `_set_state`, `_crosswalk_hint`, `_show_view_name`)
- Modify: `scripts/ui.gd` (`touch_mode`, 문구, 글자 크기)
- Modify: `scripts/minimap.gd` (출처 글자 크기)

**Interfaces:**
- Consumes: Task 2 `TouchControls`(`set_playing`, `release_all`, `main_ratio`).
- Produces:
  - `main.gd`: `static var touch_mode := false`, `func _enter_touch_mode() -> void`(한 번만 실행: 화면 늘이기 적용, `TouchControls` 보이기, 라벨 이동, `ui.set_touch_mode(true)`, `views.minimap.text_scale = 1.6`), `func _detect_coarse_pointer() -> bool`(웹에서만 `JavaScriptBridge.eval("matchMedia('(pointer: coarse)').matches", true)`, 데스크톱은 false). `_unhandled_input` 앞단 `_input`에서 첫 `InputEventScreenTouch` → `_enter_touch_mode()`. `TouchControls`는 `$HUD`의 자식으로 `_ready`에서 만들고 처음엔 `visible = false`. `_set_state`에서 `touch.set_playing(s == State.PLAYING)`.
  - 라벨 위치(터치 모드에서만): `_view_label`은 왼쪽 아래 → 메인 영역 위쪽 가운데(`anchor_left/right = 0.0/MAIN_RATIO`, `offset_top = 60`, 가운데 정렬). `_cw_label`은 `(20, 56)` → 일시정지·시점 버튼 아래(`y = m + d*0.6 + 12`, 기준 단위). `TopLabel`은 버튼과 겹치면 왼쪽 여백을 `pause`·`camera_cycle` 오른쪽 끝 + 12로.
  - 문구(터치 모드): 시작 패널 조작 설명 → `"왼쪽 버튼 레인 이동 / 오른쪽 버튼 속도\n아래 버튼을 누르고 있으면 멈춰요"`, 힌트 `"버튼을 눌러요"`; 일시정지 힌트 `""`; 실패·도착 힌트 `""`. 신호 안내 `"빨간불! S로 멈추기"` → `"빨간불! 아래 버튼으로 멈추기"`. 시점 라벨 `"시점: %s   (C: 바꾸기)"` → `"시점: %s"`.
  - `ui.gd`: `func set_touch_mode(v: bool) -> void` — 문구를 위처럼 바꾸고 힌트 16→24, 출처 13→20, 본문 글자 +4. 현재 떠 있는 패널도 즉시 갱신.
  - `minimap.gd`: `var text_scale := 1.0` — 출처 글자 크기 `11 * text_scale`.
  - 디버그 인자 `--touch-ui`: `_ready`에서 `_enter_touch_mode()`.

- [ ] **Step 1: 기준 스크린샷(변경 전)** — 이 Task 코드 전에 `godot --path . --rendering-method gl_compatibility -- --autostart --screenshot=$S/pc_before.png --shot-at=3 --quit-at=4`, 그리고 시작 화면 `-- --screenshot=$S/pc_start_before.png --shot-at=2 --quit-at=3` (`S=/private/tmp/claude-502/s/914437662860/scratchpad/touch`).
- [ ] **Step 2: 구현** — 위 Interfaces 그대로.
- [ ] **Step 3: PC 화면 그대로인지 확인** — 같은 명령으로 `pc_after.png`·`pc_start_after.png` → Python(PIL)으로 before와 픽셀 차이 비교: 시작 화면은 차이 0(같은 프레임), 진행 화면은 HUD 영역(위 70px·왼쪽 아래 70px) 차이 0. 결과를 보고에 적는다.
- [ ] **Step 4: 터치 화면 스크린샷** — `--resolution 2532x1170`(휴대폰)·`--resolution 2048x1536`(태블릿) 각각 `--touch-ui --autostart --start-s=140 --screenshot=... --shot-at=3 --quit-at=4`와 시작 화면(`--touch-ui`, autostart 없이). 직접 열어 보고 확인: 버튼이 아빠·유모차·`_cw_label`·`TopLabel`을 가리지 않음, 글자 읽힘, 3분할 안 깨짐.
- [ ] **Step 5: 시나리오** — `godot --headless --path . -- --touch-ui --autostart --autopilot --quit-at=120` → `FINISHED`; `--touch-ui --autostart --speed=14 --quit-at=40` → `FAILED`, 이어서 `--press-at=41:restart`를 붙인 실행에서 재시작 후 로그에 터치 모드 유지(`print("TOUCH: on")`을 `_enter_touch_mode`와 재시작 후 `_ready`에서 찍음) 확인.
- [ ] **Step 6: 기본 검증**(Global Constraints) + `--no-map --autostart --autopilot --speed=14 --quit-at=50` → `FINISHED`.
- [ ] **Step 7: 커밋 메시지 제안** — `feat(touch): enter touch mode on phones and tablets`

### Task 4: 세로 화면 안내

**Files:**
- Modify: `scripts/main.gd`
- Modify: `scripts/ui.gd`

**Interfaces:**
- Consumes: Task 3 `touch_mode`, `_pause()`.
- Produces: `ui.gd` `func show_rotate_hint(v: bool) -> void` — 패널과 별개의 전체 화면 어두운 막 + 가운데 `"휴대폰을 가로로 돌려 주세요"`(글자 40). `main.gd`는 터치 모드에서 `get_viewport().size_changed`마다 `size.y > size.x`이면 안내 보이고 `state == PLAYING`이면 `_pause()`; 가로로 돌아오면 안내만 숨김(일시정지 패널은 남겨 사용자가 "계속하기").

- [ ] **Step 1: 확인 방법 준비** — `godot --path . --resolution 1170x2532 -- --touch-ui --autostart --screenshot=$S/portrait.png --shot-at=3 --quit-at=4`.
- [ ] **Step 2: 구현**.
- [ ] **Step 3: 확인** — portrait.png에 안내가 보이고 로그에 `STATE: PAUSED`; `--resolution 2532x1170`으로는 안내 없음.
- [ ] **Step 4: 기본 검증**.
- [ ] **Step 5: 커밋 메시지 제안** — `feat(touch): ask to rotate phone in portrait`

### Task 5: 웹 설정·문서·웹 빌드

**Files:**
- Modify: `export_presets.cfg` (`vram_texture_compression/for_mobile=true`, 필요하면 `html/head_include`)
- Modify: `README.md`(조작 표에 터치 열, 디버그 인자), `docs/HANDOFF.md`(§2 표, §6 디버그 인자, §9 "실제 기기 확인"), `scripts/main.gd` 헤더 주석은 Task 3에서 함
- Modify: `web/*` (다시 빌드)

- [ ] **Step 1: 기준 크기 기록** — 변경 전 `ls -l web/index.pck web/index.wasm`.
- [ ] **Step 2: 브라우저 터치 동작 확인** — export한 `web/index.html`에서 캔버스 CSS에 `touch-action: none`이 있는지 `grep`. 없거나 길게 누르기·선택이 막히지 않으면 `html/head_include`에 `<style>canvas{touch-action:none;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none}</style>` 추가. 확대 방지용 viewport meta(`user-scalable=no`)가 셸에 있는지도 확인하고 없으면 같이 추가.
- [ ] **Step 3: `for_mobile=true`로 바꾸고 `godot --headless --path . --export-release "Web" web/index.html`** → 크기 다시 기록, 늘어난 양을 HANDOFF·보고에 적음.
- [ ] **Step 4: 데스크톱 Chrome 확인** — `python3 -m http.server 8060 --bind 127.0.0.1 -d web` 후 키보드로 시작, 버튼이 안 보이는지. Chrome 개발자도구 기기 모드(터치 에뮬레이션, 가로 휴대폰)로 열어 시작 화면부터 버튼·터치 문구가 보이고 탭으로 시작·이동되는지. 자동화가 안 되면 사람이 할 절차로 보고에 적는다. 서버는 끝나면 끈다.
- [ ] **Step 5: 문서 갱신** — README 조작 표(터치 열), 디버그 인자 `--touch-ui`, HANDOFF §2 표에 "터치 조작" 줄과 "**실제 기기 확인 필요**: iPhone 사파리·Android 크롬·아이패드 — 텍스처, 확대 안 됨, 두 손가락, 소리, FPS(특히 s≈145 첫 신호 대기 지점)".
- [ ] **Step 6: 기본 검증 + 주소 검사** — `grep -rnE "논현로12길 ?[0-9]" . --exclude-dir=.git` → 0건.
- [ ] **Step 7: 커밋 메시지 제안** — `chore(web): enable mobile textures and rebuild for touch`
