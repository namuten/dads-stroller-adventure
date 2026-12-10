# 배경 교체 분석 — 실제 지도(OSM) 기반 3D 배경

작성일: 2026-12-10 · 단계: Stage 1(분석). 이 단계에서는 코드를 고치지 않았다.

## 1. 엔진·도구

| 항목 | 상태 |
|---|---|
| 엔진 | Godot **4.7.2** stable (`config/features="4.7"`), GDScript |
| 렌더러 | 데스크톱 Forward+ / 웹은 Compatibility(`world.gd`에 웹용 조명 보정 있음) |
| 배포 | `web/`(약 39MB)를 GitHub Pages로 **공개 배포** (`.github/workflows/pages.yml`) |
| Blender | `/Applications/Blender.app` 설치됨. 기존 `tools/blender/build_assets.py`가 백그라운드 모드로 GLB 6개 생성 |
| Python GIS | `osmnx` 미설치 (GeoPandas·Shapely·PyProj도 설치 필요) |

## 2. 메인 씬 구조 (`scenes/main.tscn`, 씬 1개)

```
Main (main.gd)            게임 흐름·점수·HUD·디버그 인자
├─ World (world.gd)       ★ 배경 전체 + 차도 판정(RoadZone) + 벽 충돌 + 하늘/조명
├─ Player (player.gd)     CharacterBody3D, 3레인 + 차도 레인, -Z로 직진
│  ├─ Model (placeholder_model.gd)  Dad/Stroller/Daughter GLB
│  └─ CollisionShape3D
├─ Obstacles (obstacle_spawner.gd)  장애물 배치 + ★ 은행나무 심기
├─ Cars (car_system.gd)   차도 자동차 (x=4, 8 차선 고정)
├─ Kindergarten (kindergarten.gd)  코스 끝 어린이집 (z=-600)
├─ Audio, Camera (camera_follow.gd)
├─ Views (split_view.gd)  3분할 화면: 메인 / 앞에서 / 차도에서
└─ HUD (TopLabel, UI)
```

씬 전환은 없다. 재시작은 `reload_current_scene()`.

## 3. 기존 배경의 위치

배경은 **씬 파일이 아니라 코드로 생성**된다.

- `scripts/world.gd` — 바닥, 인도(보도블록 텍스처), 연석, 차도(아스팔트·차선), 양쪽 건물(랜덤 상자), 건물 쪽 벽 충돌, 차도 판정 Area3D, 하늘·햇빛·안개
- `scripts/obstacle_spawner.gd::_plant_trees()` — 인도 양쪽 은행나무 (GinkgoTree.glb)
- `scripts/kindergarten.gd` — 도착 지점 어린이집 (Kindergarten.glb + "다솔어린이집" Label3D)

## 4. 핵심 제약: 게임 전체가 "600m 직선 코스"를 전제로 한다

배경만 바꾸기 어려운 이유. 아래 값들이 여러 파일에 하드코딩돼 있다.

| 전제 | 사용하는 곳 |
|---|---|
| 진행 방향 = -Z 직선, 거리 = `-position.z` | `player.gd`, `main.gd`(점수·남은 거리), `obstacle_spawner.gd`, `falling_fruit.gd`, `car_system.gd`, `camera_follow.gd`(z는 오프셋 그대로) |
| 코스 길이 600m | `world.gd::COURSE_LENGTH` → player, HUD, 장애물 계획, 어린이집 위치 |
| 단면 고정: 인도 x=-4.5~1.6, 연석 1.6~2.0, 차도 2.0~10.0 (차도는 항상 오른쪽) | `world.gd` 상수, `lane_logic.gd`(레인 x=-3, -1.5, 0 / 차도 3.2), `car_system.gd`(차선 x=4, 8), `split_view.gd`(차도 카메라 x=6), 나무 x=1.2/-4.0 |
| 인도 높이 0.15 | `world.gd::SIDEWALK_Y`, 장애물·나무·어린이집 |
| 차도 = 들어가면 즉시 실패 | `world.gd::_build_road_zone()` → `main.gd::_on_player_entered_road` |

실제 등원 길은 보통 **모퉁이를 돌고, 차도를 건너고(횡단보도), 차도가 왼쪽에 있는 구간도 있고, 길이도 600m가 아니다.** 이것을 게임에 어떻게 담을지가 이번 작업의 가장 큰 결정이다(§9).

## 5. 캐릭터·카메라 영향

- 아빠·유모차·딸 모델과 애니메이션(`placeholder_model.gd`, GLB): 영향 없음
- 플레이어 이동·카메라: **직선 코스를 유지하면 영향 없음.** 실제 길처럼 꺾이게 만들면 `player.gd`(경로를 따라 이동), `camera_follow.gd`(경로 방향 기준 오프셋), `split_view.gd`(앞에서·차도에서 카메라) 수정이 불가피하다
- 카메라 높이 5.2m·화각 60°(기본 시점) 기준으로 건물은 1~3층 높이까지 화면에 잘 들어온다. 고층 건물은 화면 위로 잘리므로 높이 상한(예: 표시용 15m) 검토 필요

## 6. 충돌 시스템 호환성

현재 물리 레이어: 1 player / 2 road_zone / 3 wall / 4 obstacle.

| 지시서 분류 | 기존 대응 | 비고 |
|---|---|---|
| Walkable(인도) | 별도 충돌 없음. 플레이어는 `MOTION_MODE_FLOATING`, y 고정 | 바닥 높이는 0.15 유지하면 됨. 지형 고저차는 반영하지 않는 게 안전 |
| Road(차도) | layer 2 `RoadZone` Area3D (상자 1개) | 실제 도로 모양이면 상자 여러 개/폴리곤 충돌로 대체 |
| Crosswalk | **없음** | 실제 길에 횡단보도가 있으면 "건너도 되는 차도" 규칙이 새로 필요 → 게임 규칙 변경 |
| BuildingCollision | layer 3 벽 1개(인도 왼쪽) | 건물 쪽 경계로 그대로 사용 가능 |
| Obstacle | layer 4 Area3D | 그대로 |

새 충돌 체계를 들이기보다 기존 레이어를 그대로 쓰고 모양만 바꾸는 것이 맞다.

## 7. OSM 수집·Blender 변환 방안

1. **좌표 입력**: 집·어린이집 위경도를 사용자에게 받는다. (주소를 Nominatim 등 외부 지오코딩에 보내지 않도록 좌표 직접 입력을 권장)
2. `tools/gis/fetch_osm.py` (OSMnx): 도보 네트워크로 최단 경로 → 경로 양쪽 100m 버퍼 → Overpass API로 도로·인도·건물·횡단보도·공원·나무·신호등·가로등 수집. 1회 수집 후 결과를 파일로 저장(캐시), 타일 서버 사용 안 함
3. 좌표 변환: WGS84 → 해당 지역 UTM(한국 52N, EPSG:32652) → 출발지 기준 로컬 미터 좌표. Blender 축 규칙은 기존 build_assets.py와 동일(Blender +Y = Godot -Z)
4. 출력: `data/osm/{roads,sidewalks,buildings,crossings,route}.geojson`, `map_metadata.json`(원점 좌표, 투영, 수집 시각, 출처). 없는 항목은 만들지 않음
5. `tools/blender/build_map.py`: GeoJSON → 도로(폭: `width`/`lanes` 태그, 없으면 도로 등급별 기본값), 건물 압출(`height` → `building:levels`×3m → 기본값 순, 기본값은 메타데이터에 "추정"으로 기록), 횡단보도·녹지 평면, 나무·가로등은 기존 GinkgoTree 등 에셋을 인스턴스 배치 정보로 내보냄 → `assets/models/Map*.glb`
6. 메시는 구역(청크)별로 병합해 드로콜을 줄이고, 반복 오브젝트는 Godot MultiMesh로 배치

## 8. 예상 수정 파일

| 파일 | 직선 유지 시 | 실제 길 형태 시 |
|---|---|---|
| `world.gd` | 생성 코드 → 지도 GLB 로드로 교체, RoadZone·벽 모양 변경 | 동일 + 경로 기반 |
| `obstacle_spawner.gd` | 나무 위치를 OSM 나무로 (있으면) | 경로 좌표로 배치 |
| `kindergarten.gd` | 실제 어린이집 위치·이름 | 동일 |
| `main.gd` | 코스 길이 = 실제 경로 길이, 크레딧 | 거리 계산 변경 |
| `ui.gd` | OSM 저작권 문구 추가 | 동일 |
| `player.gd`, `camera_follow.gd`, `split_view.gd`, `car_system.gd`, `falling_fruit.gd` | 변경 없음 | **경로 추종으로 수정 필요** |
| 신규 | `tools/gis/*`, `tools/blender/build_map.py`, `data/osm/*`, `assets/models/Map*.glb`, `docs/map-license.md` | 동일 + 경로 유틸 |

## 9. 열린 결정

1. **실제 길 모양을 얼마나 살릴지** (§4) — 가장 큰 결정
2. **공개 배포와 개인정보**: 게임이 GitHub Pages에 공개돼 있어서, 실제 집→어린이집 지도를 넣으면 집과 아이 어린이집 위치를 누구나 알 수 있게 된다. 출발점을 집에서 조금 떨어진 곳으로 옮기거나, 공개 빌드에는 넣지 않는 방안 검토 필요
3. 횡단보도를 건너야 하는 구간 처리 (현재 규칙: 차도 = 실패)
4. 실제 경로 길이가 600m와 다를 때 장애물 밀도·플레이 시간 조정

## 10. 단계별 계획(초안, 결정 후 확정)

- Stage 2 OSM 데이터: GIS 도구 설치(가상환경), 좌표 받기, 수집·검증, 2D 미리보기 이미지로 사용자 확인
- Stage 3 Blender: 도로·인도·건물·횡단보도·녹지 생성, GLB 내보내기, 단독 렌더로 확인
- Stage 4 통합: world.gd 교체(기존 생성 코드는 대체 경로로 남겨 GLB 없으면 기존 배경), 충돌 모양, 어린이집 위치, 크레딧
- Stage 5 검증: 기존 단위 테스트 2개 + 자동 입력 시나리오(차도 실패/정상 주행/자동 조종 완주), 스크린샷, 웹 빌드 FPS
