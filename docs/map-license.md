# 지도 데이터 라이선스와 출처

## 출처

게임 배경(지도 코스)은 OpenStreetMap 데이터로 만들었다.

> Map data © OpenStreetMap contributors
> https://www.openstreetmap.org/copyright

OpenStreetMap 데이터는 **Open Database License (ODbL) 1.0**으로 제공된다.

## 이 저장소에서 OSM에서 나온 것

| 파일 | 성격 |
|---|---|
| `data/osm/*.geojson`, `data/osm/map_metadata.json`, `data/osm/mesh_input.json` | OSM 데이터를 좌표만 바꾼 것 → 파생 데이터베이스 |
| `data/course.json`, `data/props.json` | 위 데이터로 계산한 코스·소품 위치 → 파생 데이터베이스일 수 있음 |
| `assets/models/map/Map_*.glb` | 위 데이터로 만든 3D 모델 → 파생 데이터베이스일 수 있음 |
| 게임 화면 (실행 화면·스크린샷·웹 빌드) | Produced Work → 출처 표시 필요 |

- 공개 저장소에서는 위 데이터 파일을 **ODbL 1.0**으로 제공한다(코드 라이선스와 별개).
- 게임 화면에는 시작·도착 패널 하단에 `Map data © OpenStreetMap contributors`를 표시한다. 직선 코스(`--no-map`)에서는 표시하지 않는다.
- `data/osm/raw/`(Overpass 응답 캐시)는 저장소와 웹 빌드에 넣지 않는다(`.gitignore`, `export_presets.cfg`).

## 게임에서 보완한 값 (실제 정보가 아님)

OSM에 없는 값은 아래처럼 채웠다. 실제 정보처럼 보이지 않도록 데이터에 표시를 남긴다.

| 항목 | 채운 방법 | 표시 |
|---|---|---|
| 도로 폭 | 도로 등급 기본값 (tertiary 9m, residential 6m, service 4m) | `map_metadata.json` `estimated` |
| 인도 | 간선도로(tertiary 이상)에 폭 3.5m | `estimated` |
| 건물 높이 | `height` → `building:levels`×3m → 종류 기본값 (아파트 45, 학교 15, 상가 9, 주택 7, 기타 6) | 건물 `estimated: true` |
| 빈 블록의 건물 | OSM에 건물이 없는 길가에 낮은 빌라(9~15m)를 채움 | 건물 `source: "game"` |
| 걷는 길에 걸친 실제 건물 | 추정 도로 폭 때문에 겹친 부분만 잘라냄 | 건물 `clipped: true` |
| 학교 담장·교문 위치 | 선은 OSM 학교 경계. 추정 도로 폭·인도(차도+인도 3.5m) 안에 들어온 부분은 인도 바깥 끝 +0.3m로 밀어냄(걷지 않는 쪽도 같은 폭 인도로 봄). 교문도 밀어낸 선 기준. 모양(0.5m 콘크리트 턱 + 0.5~1.8m 철망 한 장)도 게임에서 정함 | `mesh_input.json` `fence.source: "game"`, `estimated: true`, 교문 소품 `source: "game"` |
| 은행나무·가로등 | 은행나무 길(학교 30m 이내) 7.5m 간격, 가로등 30m 간격 | 소품 `source: "game"` |
| 신호등 | OSM에 신호 태그가 없어 사용자가 현장 확인한 횡단보도 3곳에 설치 | `config.json` `signals_user_confirmed`, 구간 `source: "user"` |
| 출발점 | 집 주소 대신 등원길의 첫 교차로 | `config.json` `start_trim_m` |
| 가게 간판 | 이름·위치·업종은 OSM 실제 값(`data/osm/pois.geojson`). 간판 모양·색·붙는 벽은 게임에서 정함(가까운 건물이 채움 건물일 수 있음) | 소품 `kind: "sign"`, `source: "osm"` |
| 서울포이초등학교 | 건물 2동·부지·운동장은 OSM. 4층 높이, 크림색·초록 창틀, 교명 간판·시계, 길 쪽 담장, 교문 위치(은행나무 구간 가운데), 축구 골대는 게임에서 정함 | 건물 `kind: "elementary"`, 소품 `source: "game"` |

## 데이터 받는 원칙

- 데이터는 OSMnx가 Overpass API로 **한 번** 받아 `data/osm/raw/`에 캐시한다. `--refresh` 없이는 다시 받지 않는다.
- OSM 기본 타일 서버(tile.openstreetmap.org)는 쓰지 않는다. 대량 다운로드도 하지 않는다.
- 범위는 등원 경로 주변 100m(그래프는 반경 1.5km)로 제한한다.

## 상업적으로 배포한다면 확인할 것

- 파생 데이터베이스(위 표) 공개 의무와 방식(ODbL 4.4, 4.6)
- 3D 모델(`Map_*.glb`)을 Produced Work로 볼지 파생 데이터베이스로 볼지
- 앱 스토어 등에서 출처 표시 위치(화면 안 표시 + 설명란)
- 채움 건물·추정 값이 실제와 다르다는 안내
