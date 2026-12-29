# 작업 인계 — 아빠의 등원 작전 (2026-12-11 기준)

팀에서 이어서 작업하기 위한 정리. 새로 합류한 사람과 새 Claude 세션은 이 문서부터 읽으면 된다.

## 1. 한 줄 요약

Godot 4.7 Low Poly 러너 게임. 아빠가 유모차를 밀고 **실제 등원길**(OpenStreetMap 데이터로 만든 3D 지도)을 따라
다솔어린이집까지 간다. 핵심 목표는 **"배경이 실제 장소처럼 느껴질 것"**.

- 저장소: `github.com/namuten/dads-stroller-adventure` (게임 폴더 = 저장소 루트 `stroller_game/`)
- 기본 브랜치: `master` (Pages 배포 기준). 2026-12-11까지 PR #1~#4 모두 squash merge·배포 완료. 열린 작업 브랜치 없음 — 다음 작업은 master에서 새 브랜치.
- 웹 플레이(배포본, 실제 지도 반영됨): https://namuten.github.io/dads-stroller-adventure/
- 배포: `master`에 `web/**`가 바뀌어 push되면 `.github/workflows/pages.yml`이 돈다. 배포 단계가 "No artifacts named github-pages"로 실패하면 GitHub 일시 오류이니 `gh run rerun <id>`로 다시 돌린다. **코드를 고쳤으면 `godot --headless --path . --export-release "Web" web/index.html`로 web/을 다시 빌드해 함께 커밋**해야 반영된다.

## 2. 현재 상태

| 항목 | 상태 |
|---|---|
| 실제 지도 배경 + 피드백 반영 | master 합침·Pages 배포 완료 (PR #1) |
| **조명·도로 바닥 (2026-12-11, PR #2)** | 중립 주변광·약한 안개로 하얀 색감 해결. 사진 구간 2곳 어린이보호구역 빨간 포장·노란 횡단보도·"30"/"어린이 보호구역" 노면 글자. 어린이집 앞마당·옆 공터 빨간 포장(사용자 요청). 학교 앞 흰 차도 해결. Blender 바닥 분할 버그(오목 다각형) 고침. 설계 `docs/superpowers/specs/2026-12-11-light-and-road-design.md`, QA §10 |
| **건물 모습 (2026-12-11, PR #2)** | 길가 19채는 사용자 거리뷰 사진대로, 나머지 233채는 규칙. 외벽 셰이더(`world.gd` `WALL_SHADER`)가 창문·벽돌을 그림. 어린이집 모델 겉모습 사진처럼. 설계 `docs/superpowers/specs/2026-12-11-building-looks-design.md` |
| **실제 건물 (2026-12-11, PR #2)** | 국토부 GIS건물통합정보 240채 + OSM 보조 11채, 채움 건물 0. 철거된 개포시영아파트 제외(사용자 결정). 설계 `docs/superpowers/specs/2026-12-11-vworld-buildings-design.md`, QA `docs/background-replacement-qa.md`. **웹 플레이 FPS 사람 확인 필요** |
| 학교 앞 담장 깜빡임 | 해결 — 담장을 인도 바깥으로 옮기고 한 장짜리 철망(다이아몬드 격자 셰이더) + 0.5m 턱 |
| 웹 바닥 깜빡임 | 해결 — 평평한 지면을 그림자 안 드리우는 "Flat" 메시로 분리(`world.gd` `_split_flat_surfaces`). 학교 앞에 남던 깜빡임은 보도블록·철망 반복 무늬의 시간 앨리어싱이라 무늬 대비를 낮춤(2026-12-14, 깜빡임 픽셀 33~58% 감소). 설계 `docs/superpowers/specs/2026-12-14-school-front-flicker-design.md`. **웹에서 사람 확인 필요** |
| 소리 | 켬. 배경음악은 Suno로 만든 「Autumn Morning Fun」 한 곡 반복(2026-12-14, nyearha 8곡은 뺌. 원본 `assets/sounds/bgm_src/`(git 제외) → `tools/import_bgm.sh` → `assets/sounds/bgm/`, README "배경음악"). 엔진음은 뺌(합성 저음이 잡음처럼 들림, 사용자 결정 2026-12-14), 경적 -16dB(PR #4). **소리 크기 균형은 사람이 들어 보고 확인 필요**. 설계 `docs/superpowers/specs/2026-12-11-bgm-tracks-design.md` |
| 웹 FPS (M2 Pro Chrome) | PR #1 기준 평균 56.9, 최소 29, 은행나무 길 ~50. 2026-12-14 재측정(PR #2 이후, 로컬 Chrome 자동 조종 2회): 평균 58.7·최소 41 — 가장 무거운 곳은 첫 신호 대기 지점 s≈145(41~47, 교차 차량 그림자 추정). 휴대폰은 미측정. 웹 pck 7.7MB(배경음악 5.6MB 포함). 나무 MultiMesh·부품 메시 합침·시작 전 렌더러 워밍업 |
| 은행잎 카메라 가림 | 카메라 1.5~4.5m 안 잎은 디더로 사라지게. 1.0~3.0m는 담장 쪽 레인에서 잎이 플레이어를 76% 가려(지금 26%) 유지하기로 함(2026-12-14) |
| **도로명 표지판 (2026-12-14)** | 교차로 3곳(s≈45·177·471)에 OSM 도로명 파란 도로명판(`props.json` `kind:"street_sign"`, `mesh_input.py` `street_name_signs`, `props.gd` `_street_sign`). 출발 교차로·이름 없는 골목 제외, 건물번호 없음(사용자 결정). s≈177 모퉁이는 기존 카메라 각도 탓에 잘 안 보임. 설계 `docs/superpowers/specs/2026-12-14-street-name-signs-design.md` |
| Jua 글꼴에 없는 글자(©, ↑, ·) | 직접 그림(`ui.gd` `draw_copyright`, 미니맵 북쪽 화살표). 터치 버튼 아이콘도 직접 그림, 화면 문구에 ← → ↑ ↓ ▲ ▼ ⏸ · 쓰지 않기 |
| **터치 조작 (2026-12-14)** | 휴대폰·태블릿 브라우저(가로)에서 화면 버튼으로 플레이. 터치 모드 = 웹에서 `matchMedia("(pointer: coarse)")` 또는 첫 터치(`--touch-ui`로 강제). 터치 모드에서만 화면 늘이기(런타임 `canvas_items`+`expand`, 1280×720)·라벨 이동·글자 키움·터치 문구 — **PC 화면은 그대로**(HUD 픽셀 비교 차이 0). 세로로 들면 "가로로 돌려 주세요" + 일시정지. 웹 export `for_mobile=true`(ETC2/ASTC, `project.godot` `import_etc2_astc=true` 필요) → pck 7,721,936 → 7,732,576바이트(+10,640), wasm 39,514,754 그대로(브랜치에서 측정용 export 후 web/은 되돌림 — master 합친 뒤 한 번 빌드). `html/head_include`로 길게 누르기 메뉴·글자 선택 막음(확대 금지·`touch-action:none`은 기본 셸에 이미 있음). 주의: `JavaScriptBridge.eval`은 JS true를 int 1로 돌려줌(`touch_logic.gd` `js_bool`). 설계 `docs/superpowers/specs/2026-12-14-touch-controls-design.md`. **실제 기기 확인 필요**: iPhone 사파리·Android 크롬·아이패드 — 텍스처, 확대 안 됨, 두 손가락, 소리, FPS(특히 s≈145 첫 신호 대기 지점) |
| 테스트 | Godot 6개(`tests/test_audio.gd`, `tests/test_touch_logic.gd` 추가)·pytest 103개 모두 통과 |

## 2-0. 2026-12-29 배경 고도화 1차 + 자유 이동 (배포 포함)

- **자유 이동(사용자 요청):** 자동 전진을 없애고 W/S 앞뒤, A/D 방향 돌리기. 목표(어린이집 도착)·차 충돌 실패·장애물·점수는 유지(사용자 결정). `player.gd` `roam`이 기본 true, `--rail`·`--autopilot`이면 예전 레인 방식(자동 테스트용). `s`·`lateral`은 `course.project()`로 계속 계산해 차·신호·미니맵이 그대로 쓴다. 길에서 85m까지.
- **충돌:** `world.gd` `_add_colliders`가 지도 청크의 세로 면(아래 끝 4m 미만)으로 벽(layer 3), "Flat" 바닥으로 높이 재기용(layer 6)을 만든다. 나무·가로등·신호등·도로명판·교문 기둥은 `props.gd` `add_pole`(layer 7, 카메라는 안 가림). 가게 간판은 벽 위에 붙어 있어 없음.
- **건물:** 옥상 물체·지붕 색·외벽 색 차이·상가 진열창/셔터. GLB 정점 색 alpha는 내보내기에서 255로 바뀌므로 구분값으로 쓰지 말 것(셔터는 r=0).
- **하늘·땅·원경:** 하얗게 날아가던 빈터 색을 재질 교체로 해결, `scripts/backdrop.gd`가 지도 밖 언덕·아파트·주택가(`source: "game"`).
- 3dmap.kr은 GLB 저장이 막혀 있어 쓰지 않았다. 설계 `docs/superpowers/specs/2026-12-29-background-upgrade-design.md`. 지형 경사는 아래 항목.
- **지형 경사(2026-12-29):** `tools/gis/build_terrain.py`(AWS Terrain Tiles = SRTM, 20m 다듬기) → `data/terrain.json` 10m 격자. `build_map.py` `drape()`가 바닥 면을 격자선(대각선 포함)으로 잘라 들어 올려 모든 층이 같은 평면 위에 있다. 높이 식은 `build_terrain.py` `height_at` · `build_map.py` `ground_z` · `scripts/terrain.gd` `height` 세 곳이 **똑같아야** 한다. 건물은 수평 바닥 + 기초 벽. 벽·철망 셰이더는 UV.x(딛고 선 땅 높이)부터 높이를 잰다. `course.position_at`의 y가 땅 높이, `ground_y`는 인도 턱 높이.

## 2-1. 다음 작업: 배경을 더 현실감 있게

사용자 요청(2026-12-11): **배경만 좀 더 현실감 있게.** 게임 규칙·UI·코스는 그대로 두고 지도 모습만 손본다.
- 지도 파이프라인: OSM → `course.json` → `mesh_input.json` → Blender `tools/blender/build_map.py` → `assets/models/map/Map_00~06.glb`(100m 청크) + `data/props.json`.
- 바꾼 뒤엔 웹(GL Compatibility) 화면·FPS도 확인: `--rendering-method gl_compatibility`로 실행하거나 web/ 빌드를 로컬 서버(127.0.0.1)에서 열기. 웹 FPS 30 이상 유지.
- OSM에 없는 것을 넣으면 `estimated`/`source:"game"` 표시 + `docs/map-license.md`에 기록.

## 3. 게임 규칙 (사용자가 정한 것)

- 직선이 아니라 **실제 길 모양을 따라** 걷는다. 출발 = ① 교차로(논현로12길 위, 집 주소 아님), 도착 = 다솔어린이집(개포로 264 단지 안).
- **인도 위에서 출발**한다. 차도에 들어가도 되지만 **차와 부딪히면 실패**.
- **장애물은 서울포이초등학교 앞 은행나무 길에만** 있다. 다른 구간은 길만 따라간다.
- **신호 횡단보도 3곳**(사용자 현장 확인): 빨간불 8초 / 초록불 6초. 빨간불엔 차가 지나가고 초록불엔 차가 정지선에서 멈춘다. 별도 "신호 위반 실패"는 없고 차에 치이면 실패.
- **S를 누르고 있으면 어디서든 멈춘다.**
- 오른쪽 아래 = 미니맵(북쪽 위, 지나온 길·은행나무 구간·신호 색·현재 위치). 오른쪽 위 = "앞에서" 카메라.
- `--no-map`이면 예전 직선 코스로 실행(대체 경로, 깨지면 안 됨).

## 4. 1차 커밋 뒤 반영한 피드백 (커밋 전)

1. 인도 위 출발 — 등원길이 따라 걷는 골목(residential 등)에도 인도(추정 3.5m)를 둠
2. 어디서든 정지 (예전엔 횡단보도 앞 20m 안에서만)
3. 오른쪽 아래 미니맵 ("차도에서" 카메라 자리를 바꿈)
4. 횡단보도 — 앞을 본 채 옆으로 미끄러지던 것을, 몸을 돌려 길을 가로질러 걷게(최대 6m/s, 건너는 중 레인 변경 불가)
5. 레인 위치가 바뀌는 곳은 바뀌는 폭에 비례한 거리(최소 6m)에 걸쳐 천천히 이동, 횡단보도 구간은 건드리지 않음
6. 바닥 깜빡임 — 차선·줄무늬 높이 1cm→3cm, 지도 밖 바닥 −0.3m, 카메라 near 0.2 / far 600
7. 가게 간판 22개 — OSM 실제 가게(이름·위치·업종). 업종별 색, 가까운 건물 길 쪽 벽에 부착, 없으면 기둥 간판
8. 서울포이초등학교 — 건물 2동 크림색·초록 창틀 4층, 교명 간판·시계, 길 쪽 담장, 교문, 운동장 골대
9. 학교 앞 "머리 높이 깜빡이는 벽" — 1.8m 막힌 담장이 원인으로 추정 → 0.5m 콘크리트 턱 + 반투명 철망, 그림자 bias 조정. **사용자 재확인 필요**

## 5. 구조

```
tools/gis/            Python(uv venv .venv, 3.12): OSM → 로컬 좌표 데이터
  config.json         출발 규칙·도착 좌표·학교 이름·사용자 확인 신호등·start_trim_m
  fetch_osm.py        OSMnx로 Overpass 1회 조회(캐시 data/osm/raw, git 제외) → data/osm/*.geojson
  build_course.py     → data/course.json (중심선·단면·구간·교차차량 경로·미니맵 정보)
  building_style.py   건물 모습 사전·규칙(연식·구조·용도) — data/building_styles.json(사진으로 맞춘 표)이 먼저
  style_map.py        건물 모습 확인 지도(위에서 본 그림. 그림은 저장소 밖에 저장, 커밋하지 않음)
  extract_buildings.py 국토부 SHP(data/buildings_kr/raw/, git 제외) → data/buildings_kr/buildings.geojson (주소 필드 제거)
  mesh_input.py       → data/osm/mesh_input.json(Blender 입력), data/props.json(소품·간판·도로명판), data/map_credit.json(추가 출처)
  course.py, geo.py   순수 기하 함수 / 투영(출발점 중심 tmerc, x=동, z=−북)
tools/blender/
  build_map.py        mesh_input.json → assets/models/map/Map_00~06.glb (청크 100m)
  build_assets.py     캐릭터·소품 GLB (`-- assets/models 이름...`으로 일부만)
scripts/ (Godot)
  course.gd           길 모델: s(거리)·offset(오른쪽+) → 월드 좌표, 단면·구간, 없으면 직선 대체
  player.gd           길 따라 전진, 레인, 횡단보도 건너기 모드, 차 충돌
  car_system.gd       경로 차량(car_lanes) + 교차 차량(cross_paths), 초록불 정지
  crosswalk.gd        신호 타이머·신호등 불빛
  world.gd            지도 청크·소품 로드(지도 모드) / 예전 직선 월드
  props.gd            소품·간판·도로명판·교문·시계·골대
  touch_controls.gd    화면 터치 버튼(터치 모드에서만), touch_logic.gd 배치·판정·손가락 추적
  minimap.gd, split_view.gd, camera_follow.gd, obstacle_spawner.gd, main.gd …
tests/                Godot 테스트 6개 + fixtures
docs/                 설계(2026-12-10-real-map-background-design.md), 계획(plans/), 라이선스(map-license.md)
```

course.json 핵심: `cross[]`는 s 구간별 단면(`lanes`[4] 0=건물 쪽…3=차도 쪽, `lanes_to`면 구간 안 보간, `road`, `sidewalk`, `car_lanes`[{offset, dir}], `keep`=횡단보도라 보간에 안 먹힘), `sections[]`(street/ginkgo/crosswalk, `signal`, `switch`=건너편 인도로 옮겨 가는 횡단, `source`).

## 6. 명령

```bash
cd stroller_game
godot --path .                                   # 플레이
# 테스트
for t in test_lane_logic test_obstacle_plan test_course test_minimap test_audio test_touch_logic; do godot --headless --path . -s tests/$t.gd; done
tools/gis/.venv/bin/python -m pytest tools/gis/tests -q        # 46 passed
# 시나리오 (로그의 STATE 줄)
godot --headless --path . -- --autostart --autopilot --quit-at=120     # → FINISHED
godot --headless --path . -- --rail --autostart --speed=14 --quit-at=40      # 빨간불 횡단보도는 차 없이 통과, 은행나무 길 장애물 → FAILED reason=safety (t≈27)
godot --headless --path . -- --rail --autostart --start-s=205 --quit-at=40   # 은행나무 구간 장애물 → FAILED reason=safety
# 지도 다시 만들기 (README "지도 데이터 다시 만들기" 참고)
tools/gis/.venv/bin/python tools/gis/extract_buildings.py data/buildings_kr/raw/AL_D010_11_20261209.zip   # 원본은 공공데이터포털 "전국GIS건물통합정보" 서울
tools/gis/.venv/bin/python tools/gis/build_course.py && tools/gis/.venv/bin/python tools/gis/mesh_input.py
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender/build_map.py -- data/osm/mesh_input.json assets/models/map
godot --headless --path . --import
godot --headless --path . --export-release "Web" web/index.html
```
디버그 인자: `--no-map --autostart --autopilot --speed= --start-s= --hold=action:t0-t1 --press-at= --quit-at= --screenshot= --shot-at= --fps-log --touch-ui`(터치 모드 강제).
터치 화면 스크린샷: `godot --path . --rendering-method gl_compatibility --resolution 2532x1170 -- --touch-ui --autostart --screenshot=... --shot-at=3 --quit-at=4`(태블릿 `2048x1536`, 세로 `1170x2532`). 창 모드 스크린샷은 t≈20 넘어서는 저장되지 않는 기존 현상이 있음 — 늦은 장면은 `--start-s`로 당겨 찍기.
headless 종료 때 `ObjectDB instances leaked` 경고는 기존부터 있던 것(무해).

## 7. 지켜야 할 원칙

- **개인정보:** 집 주소(번지)를 저장소·데이터·로그에 넣지 않는다. 확인: `grep -rnE "논현로12길 ?[0-9]" . --exclude-dir=.git` → 0건. 사용자 지도 캡처(`스크린샷*.png`)는 `.gitignore`와 웹 export에서 제외됨 — 지우지도 커밋하지도 말 것.
- **라이선스:** OSM ODbL 1.0. 화면 출처 표시 유지(`Map data © OpenStreetMap contributors`). OSM 타일 서버 대량 다운로드 금지. 자세히 `docs/map-license.md`.
- **실제처럼 보이게 지어내지 않기:** OSM에 없는 값(도로 폭·인도·건물 높이·채움 빌라 64채·은행나무·학교 꾸밈·교문 위치)은 데이터에 `estimated`/`source:"game"`로 표시하고 `docs/map-license.md` 표에 적는다.
- 엔진·캐릭터·UI·점수·카메라 프리셋·일시정지/재시작·디버그 인자는 유지.

## 8. 내가 내린 결정 중 다시 볼 만한 것

- 로컬 투영은 UTM 대신 출발점 중심 tmerc(정북 정렬).
- 도로 폭은 등급 기본값(tertiary 9m 등), 인도 3.5m — 실제와 다를 수 있어 실제 건물 2채(학교 1채 포함)를 걷는 길 띠만큼 잘라냄(`clipped`). **실측 폭을 넣으면 해결.**
- 신호 횡단보도 ③(169m)·④(206m)는 OSM상 걷던 길 위 노드 → 건너편 인도로 옮겨 가는 횡단으로 해석. 걷는 쪽은 은행나무 길에서 학교 쪽이 되게 자동 결정.
- 횡단보도 접근 구간 20m(14m/s에서 멈추는 거리 16.3m 때문), 교차 차량 경로당 3대, 정지 위치는 차 길이 고려해 뒤로.
- 40m 미만 은행나무 조각엔 장애물 없음. 지도 은행나무 1.8배.
- 어린이집 모델은 코스 끝에 문, 걸어온 쪽을 봄.

## 9. 다음 할 일 (후보)

0. **먼저 확인:** 배포본 웹 플레이 FPS(평균 30·최소 25 이상), 소리 크기 균형, **터치 조작 실제 기기 확인**(iPhone 사파리·Android 크롬·아이패드: 텍스처 표시, 확대·스크롤 안 됨, 두 손가락, 소리, FPS 특히 s≈145 첫 신호 대기 지점)
1. 배경 현실감 개선 (위 2-1) — 실제 건물·건물 모습·조명/도로 바닥은 끝남. 남은 후보: 도로 폭 실측, 지형, 실제 보호구역 경계
2. 사용자 제안 남은 것: ~~도로명 표지판(교차로)~~(2026-12-14), 높낮이(경사, 30m DEM), 실제 건물 보충(사용자 기억 기반)
   - 표지판 후속: s≈177 표지판은 s 170~185 모퉁이에서 메인 카메라가 거의 내려다보는 각도가 되고 은행나무 잎과도 가까워 글자가 잘 안 읽힌다(master에서도 같은 카메라 각도). 판은 실제처럼 도로와 나란히 두기로 함(사용자 결정 2026-12-14). 고친다면 모퉁이 카메라 각도(`camera_follow.gd`) 쪽을 별도 작업으로.
3. 실제 교문 위치·학교 층수·도로 폭을 사용자에게 받아 반영
4. ~~남은 웹 깜빡임(학교 정면 시점)·은행잎 디더 범위~~ — 2026-12-14 처리(보도·철망 무늬 대비 낮춤, 디더 1.5~4.5m 유지). 웹 배포본에서 눈으로 확인만 남음
5. 터치 조작 후속(리뷰 Minor, 실제 기기 확인 뒤 판단): ① 두 번째 손가락으로는 패널 버튼이 안 눌림(Godot는 첫 손가락만 마우스로 바꿈 — ▲를 쥔 채 실패하면 손을 떼고 다시 탭) ② 터치 노트북에서 첫 탭이 시작 버튼이면 배치가 바뀌며 무시될 수 있음 ③ 터치 노트북에서 창을 세로로 길게 줄이면 회전 안내가 뜸 ④ ▼를 자주 놓치면 판정 원만 1.15배로. 태블릿 횡단보도 장면에서 ▲ 원이 유모차 바퀴에 살짝 닿음. 미니맵 도로 선이 메인 화면 쪽으로 넘쳐 그려짐(기존부터, PC에도)

## 10. 팀 작업 규칙 (사용자 전역 설정에서 온 것)

- 답변·질문은 한국어.
- `git commit`/`git push`/`gh pr create`는 사용자 확인 없이 실행하지 않는다(이번 1차 푸시는 사용자가 명시 허락). master/main 직접 push 금지, feature 브랜치에서 작업. master 합치기는 squash merge(PR #2~#4). 사용자가 그때그때 "커밋하고 배포까지"라고 하면 커밋·push·PR·머지·배포까지 진행했다.
- 팀원(tmux)을 쓸 때: 예전 코드와 비교는 `git worktree add`로만(메인 작업 폴더에서 stash/checkout 금지), 커밋 뒤 `git show --stat`으로 빠진 파일 확인.
- 커밋 형식 `<type>(<scope>): <subject>` (subject 50자 이내, 소문자 시작, 마침표 없음), 왜 했는지는 body에.
- `.env`·인증서·비밀키 커밋 금지.
