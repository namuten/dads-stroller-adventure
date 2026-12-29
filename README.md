# 아빠의 등원 작전 (Dad's Stroller Adventure)

아빠가 딸을 유모차에 태우고 인도를 따라 어린이집까지 가는 Low Poly 3D 캐주얼 러너 게임.
배경은 실제 등원길(서울포이초등학교 앞 은행나무 길 → 다솔어린이집)을 OpenStreetMap 데이터로 만든 지도다.
Godot 4 + GDScript. 명세: [docs/spec.md](docs/spec.md)

**▶ 웹에서 플레이: https://namuten.github.io/dads-stroller-adventure/**

## 실행 방법

```bash
# 게임 실행 (창 모드)
godot --path stroller_game
# 또는 에디터로 열기
godot --editor --path stroller_game
```

## 조작

| 키 | 터치 (휴대폰·태블릿) | 동작 |
|---|---|---|
| A / ← | 왼쪽 아래 왼쪽 화살표 버튼 | 왼쪽으로 방향 돌리기 |
| D / → | 왼쪽 아래 오른쪽 화살표 버튼 | 오른쪽으로 방향 돌리기 |
| W / ↑ | 오른쪽 아래 위쪽 화살표 버튼 (누르고 있는 동안) | 앞으로 걷기 (누르고 있는 동안, 놓으면 멈춤) |
| S / ↓ | 오른쪽 아래 아래쪽 화살표 버튼 (누르고 있는 동안) | 뒤로 걷기 (누르고 있는 동안) |
| C | 왼쪽 위 카메라 버튼 | 메인 화면 시점 바꾸기 (기본 → 탑뷰 → 근접 → 측면) |
| ESC | 왼쪽 위 일시정지 버튼 | 일시정지 (계속은 패널의 "계속하기") |
| R | 패널의 "다시 하기" | 실패·도착 후 다시 하기 |
| Enter / Space | 패널 버튼 탭 | 화면의 버튼 누르기 (시작하기 · 계속하기 · 다시 하기) |

터치 버튼은 **터치 모드**에서만 보인다: 휴대폰·태블릿 브라우저(주 입력이 손가락)는 처음부터, 그 밖에는 화면을 처음 터치한 순간부터.
터치 모드에서는 화면을 1280×720 기준으로 늘이고(PC 화면은 그대로), 안내 문구를 터치용으로 바꾸고, 작은 글자를 키운다.
휴대폰을 세로로 들면 "가로로 돌려 주세요" 안내가 뜨고 일시정지된다. 두 손가락 동시 입력(위쪽 화살표를 누른 채 왼쪽·오른쪽 탭) 가능.

## 규칙

- **자유 이동**(2026-12-29): 자동으로 전진하지 않는다. 등원길에서 85m 안을 마음대로 돌아다니다가 다솔어린이집 문 앞에 닿으면 성공. 건물·담장·나무·가로등·신호등·도로명판·교문 기둥은 통과하지 못한다(교문 가운데로는 드나들 수 있음). 점수는 등원길을 따라 가장 멀리 간 거리 기준.
- **땅의 경사**: 실제 지형 자료(NASA SRTM)로 오르막·내리막이 있다(출발점 기준 최고 약 11m, 어린이집 약 8m). 걷는 속도는 경사와 상관없이 같다. `--no-map`은 평지.
- 예전 자동 전진·레인 방식은 자동 테스트용으로만 남아 있다(`--rail`, `--autopilot`). 장애물은 학교 앞 은행나무 길에만 있다.
- 차도에 들어가도 되지만 차와 부딪히면 실패. 골목은 인도가 없어 차가 가운데로 지나간다.
- 신호 있는 횡단보도 3곳: 빨간불 8초 / 초록불 6초. 빨간불엔 차가 지나가고, 초록불엔 차가 정지선에서 멈춘다.
- 오른쪽 아래 지도: 등원길(지나온 길 진하게, 은행나무 구간 노랑), 횡단보도 신호 색, 현재 위치 화살표.
- 인도 위에서 출발한다(출발 골목 인도는 추정값).
- 길가 가게 간판(CU, 미용실, 식당 등 22곳)은 OSM의 실제 가게 이름·위치. 서울포이초등학교는 교명 간판·시계·담장·교문·골대로 학교처럼 꾸몄다.
- 등원길이 꺾이거나 큰 길과 만나는 교차로 3곳에 파란 도로명판(논현로10길·개포로22길·언주로7길 등, OSM 도로명)을 세웠다. 출발 교차로·이름 없는 골목은 빼고 건물번호는 넣지 않는다.
- `--no-map`이면 예전 직선 코스로 실행한다.

## 테스트

```bash
cd stroller_game
# 단위 테스트
godot --headless --path . -s tests/test_lane_logic.gd        # → ALL PASS
godot --headless --path . --fixed-fps 60 -s tests/test_free_move.gd   # → ALL PASS (자유 이동·건물 충돌·지도 끝·도착)
godot --headless --path . -s tests/test_obstacle_plan.gd     # → ALL PASS (50개 시드 회피 가능성)
godot --headless --path . -s tests/test_course.gd            # → ALL PASS (경로 모델·직선 대체)
godot --headless --path . -s tests/test_minimap.gd           # → ALL PASS (미니맵 좌표 맞춤)
godot --headless --path . -s tests/test_audio.gd             # → ALL PASS
godot --headless --path . -s tests/test_touch_logic.gd       # → ALL PASS (터치 버튼 배치·판정·손가락 추적·문구)
tools/gis/.venv/bin/python -m pytest tools/gis/tests -q      # → 지도 데이터 처리 테스트

# 자동 입력 시나리오 (로그의 STATE 줄 확인). --autostart = 시작 화면 건너뛰기
godot --headless --path . -- --autostart --autopilot --quit-at=120           # 지도: 신호 지키며 완주 → FINISHED
godot --headless --path . -- --no-map --autostart --autopilot --speed=14 --quit-at=50   # 직선: → FINISHED
godot --headless --path . -- --no-map --autostart --auto-right-at=0.5,1.0,1.5 --quit-at=25   # 차선 위 → FAILED reason=car
godot --headless --path . -- --rail --autostart --speed=14 --quit-at=40              # 빨간불 횡단보도는 차 없이 통과, 은행나무 길 장애물에 걸림 → FAILED reason=safety (t≈27)
godot --headless --path . -- --rail --autostart --hold=speed_down:18.4-23.4,speed_up:23.5-25 --quit-at=28   # 멈췄다 초록불 → CROSS: 2 passed
godot --headless --path . -- --touch-ui --autostart --autopilot --quit-at=120   # 터치 모드로 완주 → TOUCH: on, FINISHED

# 스크린샷 (창 모드에서만)
godot --path . -- --screenshot=/tmp/shot.png --shot-at=2 --quit-at=3
godot --path . --rendering-method gl_compatibility --resolution 2532x1170 -- --touch-ui --autostart --screenshot=/tmp/phone.png --shot-at=3 --quit-at=4   # 휴대폰 가로 터치 화면
```

참고: headless 종료 시 `ObjectDB instances were leaked` 경고가 나올 수 있다. 더미 오디오 드라이버에서 재생 중이던 소리 때문이며, 창 모드(실제 오디오)에서는 나오지 않는다.

## 지도 데이터 다시 만들기

```bash
cd stroller_game
uv venv tools/gis/.venv --python 3.12 && uv pip install -p tools/gis/.venv -r tools/gis/requirements.txt
tools/gis/.venv/bin/python tools/gis/fetch_osm.py      # OSM 받기 (캐시 있으면 재사용, --refresh로 새로)
tools/gis/.venv/bin/python tools/gis/preview.py        # data/osm/preview.png 확인
tools/gis/.venv/bin/python tools/gis/extract_buildings.py data/buildings_kr/raw/AL_D010_11_20261209.zip   # 실제 건물 (아래 참고)
tools/gis/.venv/bin/python tools/gis/build_course.py   # data/course.json
tools/gis/.venv/bin/python tools/gis/build_terrain.py  # data/terrain.json (땅 높이, 타일 캐시 있으면 재사용)
tools/gis/.venv/bin/python tools/gis/mesh_input.py     # data/osm/mesh_input.json(건물 모습 포함), data/props.json, data/map_credit.json
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender/build_assets.py -- assets/models Kindergarten   # 어린이집 모델을 바꿨을 때만
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender/build_map.py -- data/osm/mesh_input.json assets/models/map
godot --headless --path . --import
```

경로 설정은 `tools/gis/config.json` (출발 교차로, 도착 좌표, 사용자 확인 신호등, 철거된 단지). 집 주소는 넣지 않는다.

**실제 건물 데이터:** 공공데이터포털(data.go.kr)에서 "전국GIS건물통합정보"의 서울 파일(`AL_D010_11_YYYYMMDD.zip`)을 받아 `data/buildings_kr/raw/`에 둔다(git·웹 빌드 제외). `extract_buildings.py`가 경로 주변 100m만 잘라 `data/buildings_kr/buildings.geojson`으로 쓴다(주소 필드 제거). 이 파일이 없으면 `mesh_input.py`는 예전처럼 OSM 건물 + 채움 건물로 만든다.

**건물 모습:** `data/building_styles.json`(사용자 거리뷰 사진으로 맞춘 건물. 사진은 `data/buildings_kr/raw/`에만 두고 커밋하지 않음)이 먼저고, 나머지는 `tools/gis/building_style.py` 규칙(용도·층수·구조·연도)으로 고른다. 확인 지도: `tools/gis/.venv/bin/python tools/gis/style_map.py <저장소 밖 경로>.png`

## 크레딧

Map data © OpenStreetMap contributors — https://www.openstreetmap.org/copyright (ODbL 1.0).
건물: 국토교통부 GIS건물통합정보 (공공데이터포털, 공공누리 제1유형 출처표시).
지형: AWS Terrain Tiles — NASA SRTM (U.S. Geological Survey 제공).
자세한 내용과 게임에서 보완한 값 목록: [docs/map-license.md](docs/map-license.md)

## Blender 에셋 다시 만들기

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/blender/build_assets.py -- assets/models   # 이름을 붙이면 그것만: ... -- assets/models TrafficLight
godot --headless --path . --import   # GLB 재임포트
```
`assets/models/*.glb`가 없어도 게임은 기본 도형 모델로 실행된다.

모델 확인용 카메라: `godot --path . -- --autostart --cam-offset=1.0,1.5,-3.0` (플레이어를 앞에서 바라봄)

## 웹 배포 (GitHub Pages)

```bash
godot --headless --path . --export-release "Web" web/index.html   # web/ 갱신
git add web && git commit -m "chore(web): update build" && git push
```
`master`에 `web/`이 바뀐 채로 push하면 `.github/workflows/pages.yml`이 자동 배포한다.
웹은 Compatibility 렌더러로 돌아가서 조명을 따로 보정했다(`world.gd`의 `COMPAT_*`). 데스크톱보다 색이 조금 연하게 보인다.
한글 글꼴: [Jua](https://fonts.google.com/specimen/Jua) (SIL OFL 1.1, `assets/fonts/OFL.txt`) — 웹에는 시스템 한글 글꼴이 없어서 포함.
내보내기 템플릿(4.7.2) 필요: 에디터 → 편집기 → 내보내기 템플릿 관리.

## 사운드 다시 만들기

```bash
python3 tools/gen_sounds.py   # 효과음 assets/sounds/*.wav 재생성 (표준 라이브러리만 사용)
tools/import_bgm.sh           # 배경음악 assets/sounds/bgm_src/ 원본 → assets/sounds/bgm/*.mp3 (ffmpeg)
```

### 배경음악

게임 중 Suno로 만든 곡 「Autumn Morning Fun」(2분 47초)을 반복해 튼다(사용자 요청 2026-12-14, 예전 nyearha 8곡은 뺌). 곡을 더 넣으면 무작위 순서로 이어 튼다(직전 곡은 다시 안 나옴).

- 원본: `assets/sounds/bgm_src/`(git·게임 빌드 제외) → `tools/import_bgm.sh`가 MP3 64kbps 모노, -18 LUFS로 바꿔 `assets/sounds/bgm/`에 넣는다(파일 이름은 소문자·밑줄).
- 곡을 넣거나 빼면 `scripts/audio.gd`의 `BGM_TRACKS`도 고친다.
- 사용 조건은 곡을 만든 Suno 계정의 요금제 약관을 따른다(무료 요금제 곡은 비상업용).

## 구조

```
scenes/main.tscn            루트 씬 (World / Player / Camera / HUD)
scripts/main.gd             게임 상태(진행·일시정지·실패·도착), HUD, 디버그 인자
scripts/world.gd            코스 생성: 건물벽 | 인도 | 연석 | 차도, 차도 충돌 영역(RoadZone)
scripts/player.gd           자유 이동(기본)·충돌·도착, 자동 테스트용 레인 이동(--rail)
scripts/terrain.gd          땅 높이(data/terrain.json 격자)
scripts/lane_logic.gd       레인/속도 계산 순수 함수
scripts/placeholder_model.gd  아빠·유모차·딸 모델 (GLB 우선, 없으면 기본 도형) + 애니메이션 속도
scripts/camera_follow.gd    추적 카메라 (C 키 시점 프리셋, 보조 카메라 공용)
scripts/split_view.gd       3분할 화면: 왼쪽 메인 | 오른쪽 위 "앞에서" | 오른쪽 아래 "차도에서"
scripts/obstacle_plan.gd    장애물 줄 계획 (한 줄 최대 2레인, 줄 간격 12~22m → 항상 회피 가능)
scripts/obstacle_spawner.gd 계획대로 장애물 배치 + 은행나무
scripts/obstacle.gd         화분 / 공사 표지판 / 보행자 / 바닥 은행 열매
scripts/falling_fruit.gd    낙하 은행 열매 (그림자 경고 → 낙하 → 10초간 바닥에 남음)
scripts/car_system.gd       차도 자동차 (충돌체 없음, 차선 고정)
scripts/mesh_util.gd        임시 모델 헬퍼
scripts/kindergarten.gd     코스 끝 어린이집 + 도착 색종이
scripts/ui.gd               시작 / 일시정지 / 성공 / 실패 패널, 세로 화면 안내
scripts/touch_controls.gd   화면 터치 버튼 (터치 모드에서만 보임, 입력 동작을 넣기만 함)
scripts/touch_logic.gd      터치 버튼 배치·판정·손가락 추적 순수 함수
scripts/audio.gd            효과음·배경음 재생
scripts/fx.gd               파티클 (충돌 파편, 색종이)
scripts/model_loader.gd     Blender GLB 로더 (없으면 null → 기본 도형으로 대체)
tools/gen_sounds.py         효과음 WAV 합성
tools/import_bgm.sh         배경음악 변환 (Suno 원본 bgm_src/ → bgm/)
tools/blender/build_assets.py  Low Poly 에셋 생성 → GLB
web/                        웹 빌드 결과물 (GitHub Pages 배포 대상)
.github/workflows/pages.yml GitHub Pages 배포
assets/fonts/               한글 글꼴 Jua (OFL)
assets/sounds/              합성된 효과음 WAV, bgm/ 배경음악 MP3
assets/models/              Dad / Stroller / Daughter / GinkgoTree / GinkgoFruit / Kindergarten .glb
tests/                      headless 단위 테스트
```

맵 단면 (진행 방향 기준): `건물벽 x=-4.5 | 인도 레인 x=-3, -1.5, 0 | 연석 x=1.6~2.0 | 차도 x=2~10`.
차도는 Area3D(layer 2)가 플레이어(layer 1)만 감지하며, 닿는 즉시 실패한다.

## 화면 구성

```
┌──────────────────────────┬─────────────┐
│                          │  앞에서     │
│   메인 (C로 시점 변경)    ├─────────────┤
│                          │  차도에서   │
└──────────────────────────┴─────────────┘
```
메인은 화면 가로 2/3. 차도 카메라는 두 차선 사이(x=6)에 있어 차가 카메라와 유모차 사이로 지나간다.
3D 소리는 메인 카메라 기준으로 들린다. 자동차 엔진음은 없다(합성음이 "부웅" 잡음처럼 들려 사용자 요청으로 뺌, 2026-12-14). 경적은 -16dB.

## 진행 상황

- [x] **Stage 1 기본 게임** (2026-12-09): 프로젝트, 인도·연석·차도 환경, 임시 모델, 3레인 이동, 차도 진입 실패(B안), 속도 조절, 카메라 추적, 일시정지, 도착 지점(600m, 기본 속도 75초)
- [x] **Stage 2 장애물** (2026-12-09): 은행나무(양쪽), 낙하·바닥 은행 열매, 보행자, 화분, 공사 표지판, 차도 자동차, 충돌(1초 무적·흔들림), 안전 점수 3, 점수(1m당 10점, 충돌 -200)
- [x] **Stage 3 게임 완성** (2026-12-09): 어린이집(다솔어린이집), 시작·일시정지·성공·실패 화면, 재시작 시 시작 화면 생략, 배경음악·자동차 엔진음(3D)·충돌·열매·경적·성공·실패·클릭 효과음, 충돌 파편·카메라 흔들림·도착 색종이
- [x] **Stage 4 Blender 연동** (2026-12-09): Blender 스크립트로 Low Poly 에셋 6종 생성·GLB 적용, 애니메이션(아빠 걷기 · 바퀴 회전 · 딸 손 흔들기, 이동 속도에 맞춰 재생), GLB 없을 때 기본 도형 대체, 어린이집 이름 "다솔어린이집"
- [x] **추가** (2026-12-09): C 키 시점 전환(4종, 부드러운 전환), 3분할 화면(메인 / 앞에서 / 차도에서)
- [x] **웹 배포** (2026-12-09): GitHub Pages(namuten/dads-stroller-adventure), 한글 글꼴 포함, 웹 렌더러 조명 보정
