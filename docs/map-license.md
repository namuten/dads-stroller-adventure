# 지도 데이터 라이선스와 출처

## 출처

게임 배경(지도 코스)은 OpenStreetMap 데이터로 만들었다.

> Map data © OpenStreetMap contributors
> https://www.openstreetmap.org/copyright

OpenStreetMap 데이터는 **Open Database License (ODbL) 1.0**으로 제공된다.

건물 외곽선·지상층수·용도는 **국토교통부 GIS건물통합정보**(국가공간정보센터, 공공데이터포털 "전국GIS건물통합정보", 기준일 2026-12-09)를 쓴다.

> 건물: 국토교통부 GIS건물통합정보
> 공공누리 제1유형(출처표시) — https://www.kogl.or.kr/info/licenseType1.do

땅 높이는 **AWS Terrain Tiles**(Mapzen terrarium, https://registry.opendata.aws/terrain-tiles/)를 쓴다. 이 지역 원자료는 NASA SRTM(약 30m 간격)이다.

> 지형: NASA SRTM — SRTM data courtesy of the U.S. Geological Survey

공공누리 제1유형은 출처를 표시하면 상업적 이용, 변경, 2차적 저작물 작성, 재배포를 허용한다. 화면(시작 패널·미니맵)에 위 출처를 표시한다.

## 이 저장소에서 OSM에서 나온 것

| 파일 | 성격 |
|---|---|
| `data/osm/*.geojson`, `data/osm/map_metadata.json`, `data/osm/mesh_input.json` | OSM 데이터를 좌표만 바꾼 것 → 파생 데이터베이스 |
| `data/course.json`, `data/props.json` | 위 데이터로 계산한 코스·소품 위치 → 파생 데이터베이스일 수 있음 |
| `data/buildings_kr/buildings.geojson`, `metadata.json` | 국토부 GIS건물통합정보에서 경로 주변 100m만 잘라 좌표를 바꾼 것(공공누리 제1유형, 출처 표시). 주소 필드(고유번호·법정동·지번·참조키)는 버리고 식별번호·지상층수·용도·건물명만 남김 |
| `data/terrain.json` | SRTM 높이를 10m 격자로 다시 뽑고 다듬은 것(출발점 = 0). 타일 원본은 `data/osm/raw/terrain/`(git 제외) |
| `data/map_credit.json` | 화면에 표시할 추가 출처 문구 |
| `assets/models/map/Map_*.glb` | 위 데이터로 만든 3D 모델 → 파생 데이터베이스일 수 있음 |
| 게임 화면 (실행 화면·스크린샷·웹 빌드) | Produced Work → 출처 표시 필요 |

- 공개 저장소에서는 위 데이터 파일을 **ODbL 1.0**으로 제공한다(코드 라이선스와 별개).
- 게임 화면에는 시작·도착 패널 하단에 `Map data © OpenStreetMap contributors`를 표시한다. 직선 코스(`--no-map`)에서는 표시하지 않는다.
- `data/osm/raw/`(Overpass 응답 캐시)는 저장소와 웹 빌드에 넣지 않는다(`.gitignore`, `export_presets.cfg`).
- 국토부 원본 SHP(`data/buildings_kr/raw/`)는 저장소와 웹 빌드에 넣지 않는다. `data/buildings_kr/*`도 웹 빌드에서 뺀다.

## 게임에서 보완한 값 (실제 정보가 아님)

OSM에 없는 값은 아래처럼 채웠다. 실제 정보처럼 보이지 않도록 데이터에 표시를 남긴다.

| 항목 | 채운 방법 | 표시 |
|---|---|---|
| 도로 폭 | 도로 등급 기본값 (tertiary 9m, residential 6m, service 4m) | `map_metadata.json` `estimated` |
| 땅 높이(경사) | SRTM은 약 30m 간격이고 건물·나무 높이가 섞여 있어 20m 가우시안으로 다듬음. 큰 흐름만 실제와 비슷하고 골목 하나하나의 경사는 다를 수 있음. 건물 바닥은 수평으로 두고 내리막 쪽은 기초 벽으로 채움(게임 값) | `terrain.json` `estimated: true` |
| 인도 | 간선도로(tertiary 이상)에 폭 3.5m | `estimated` |
| 건물 높이 | 국토부 건물: 지상층수×3m, 층수가 비어 있으면(2011 갱신 기록 등) 종류 기본값. OSM 건물: `height` → `building:levels`×3m → 종류 기본값 (아파트 45, 학교 15, 상가 9, 주택 7, 기타 6) | 건물 `estimated: true` |
| 건물 종류 | 국토부 용도 코드 → 아파트(02001)·주택(01, 02)·상가(03, 04, 07, 14)·학교(10)·기타 | 건물 `source: "molit"` |
| OSM 건물 보조 | 국토부 건물과 30% 이상 겹치지 않는 OSM 건물만 남김 | 건물 `source: "osm"` |
| 철거된 단지 | 국토부 데이터에 남아 있는 재건축 전 **개포시영아파트**(5층, 1984)를 빼고 그 자리는 OSM 새 건물로 채움 | `config.json` `stale_complexes`, `source: "user"` |
| 출발점 주변 건물명 | 출발 교차로에서 반경 `start_trim_m`+150m(269m) 안 건물은 이름을 버림(집 위치 보호) | `buildings.geojson` `name: null` |
| 도착 어린이집 자리 | OSM 어린이집과 30% 이상 겹치는 국토부 건물은 뺌(Godot이 어린이집을 따로 세움) | — |
| 건물 모습(외벽·창문·1층) | 사용자 거리뷰 캡처 9장으로 맞춘 길가 건물 19채는 `data/building_styles.json`(사진 파일 이름·메모 기록). 나머지는 국토부 용도·층수·구조·사용승인 연도 규칙으로 고름(`tools/gis/building_style.py`). 색 값은 게임에서 정함 | 건물 `style.source: "user-photo"` / `"rule"`(`estimated`) |
| 거리뷰 사진 | 색·재료·형태를 정하는 참고로만 씀. 저장소·게임·웹 빌드에 넣지 않음(`data/buildings_kr/raw/`, git 제외) | — |
| 도착 어린이집 모델 겉모습 | 사진처럼 평지붕 2층(적갈색 패널·베이지 석재·초록 유리 띠). 위치·문·도착 게이트는 게임 값 | `source: "game"` |
| 빈 블록의 건물 | **국토부 건물 데이터가 없을 때만** OSM에 건물이 없는 길가에 낮은 빌라(9~15m)를 채움 | 건물 `source: "game"` |
| 걷는 길에 걸친 실제 건물 | 추정 도로 폭 때문에 겹친 부분만 잘라냄 (국토부 건물 포함) | 건물 `clipped: true` |
| 학교 담장·교문 위치 | 선은 OSM 학교 경계. 추정 도로 폭·인도(차도+인도 3.5m) 안에 들어온 부분은 인도 바깥 끝 +0.3m로 밀어냄(걷지 않는 쪽도 같은 폭 인도로 봄). 교문도 밀어낸 선 기준. 모양(0.5m 콘크리트 턱 + 0.5~1.8m 철망 한 장)도 게임에서 정함 | `mesh_input.json` `fence.source: "game"`, `estimated: true`, 교문 소품 `source: "game"` |
| 은행나무·가로등 | 은행나무 길(학교 30m 이내) 7.5m 간격, 가로등 30m 간격 | 소품 `source: "game"` |
| 어린이보호구역 빨간 포장 범위 | 사용자 거리뷰 사진으로 정한 코스 구간 2곳(s 15~60, s 196~614). 실제 구역 경계는 공공데이터로 확인하지 않음. 포장 색·중앙선 두 줄(간선 tertiary만)·노란 횡단보도 줄은 사진을 보고 게임에서 정함 | `config.json` `school_zones`, `source: "user-photo"` |
| 어린이집 앞마당·옆 공터 빨간 포장 | OSM에 포장 정보가 없어 사용자 요청(2026-12-11)으로 코스 마지막 25m와 그 너머 12m(어린이집 건물 앞까지)를 폭 24m 띠로 깖. 길가 인도는 덮지 않음. 모양·폭은 게임 값 | `config.json` `forecourt`, `source: "user"` |
| 노면 표시("30" 원판, "어린이 보호구역" 글자) | 구간 시작 +8m·+12m, 걷는 쪽 반대 차선, 횡단보도 ±5m는 피해 뒤로 옮김. 실제 위치는 모름 | 소품 `kind: "road_mark"`, `source: "user-photo"`, `estimated: true` |
| 코스 차도 면 | OSM 도로선과 코스 차도가 어긋난 곳(학교 앞)은 코스 차도 띠를 차도 면에 더함 | `estimated` |
| 옥상 물체(옥탑·물탱크·실외기·아파트 기계실) | 평지붕 위에 상자로 놓음. 종류·크기·개수는 건물 중심 좌표로 정한 결정적 값(`tools/gis/building_style.py` `roof_items`). 외곽 안쪽 0.6m 이상, 서로 간격 0.4m. 실제 옥상 시설은 모름 | 건물 옥상, `source: "game"`, `estimated: true` |
| 옥상 난간·지붕 색 | 난간 0.3m 띠, 지붕 색 3가지(회색·적갈·짙은 남색) 중 건물 중심 좌표로 고름 | `source: "game"`, `estimated: true` |
| 외벽 색 차이 | 건물마다 색 곱 0.93~1.06(살짝 따뜻하거나 차갑게), 층 구분선 띠. 거리뷰 19채는 원래 색 그대로 | 건물 `source: "game"`(색 곱은 정점 색) |
| 상가 1층 진열창·셔터·현관 | 진열창 칸(1.6m 기둥)·석재 턱·간판 띠, 약 40%는 셔터. 필로티 건물은 6m마다 현관문 한 짝. 모두 게임에서 정함 | `source: "game"`, `estimated: true` |
| 신호등 | OSM에 신호 태그가 없어 사용자가 현장 확인한 횡단보도 3곳에 설치 | `config.json` `signals_user_confirmed`, 구간 `source: "user"` |
| 출발점 | 집 주소 대신 등원길의 첫 교차로 | `config.json` `start_trim_m` |
| 가게 간판 | 이름·위치·업종은 OSM 실제 값(`data/osm/pois.geojson`). 간판 모양·색·붙는 벽은 게임에서 정함(가까운 건물이 채움 건물일 수 있음) | 소품 `kind: "sign"`, `source: "osm"` |
| 교차로 도로명판 | 도로명은 OSM `name` 그대로(건물번호 없음). 이름 있는 도로끼리 만나는 교차로 3곳(s≈45·177·471)만. 출발 교차로(집 근처)·이름 없는 골목은 뺌(사용자 결정 2026-12-14). 기둥 위치·판 방향·높이(2.5m)·크기(실제의 약 2.5~3배)·파란 바탕 색·화살표는 게임에서 정함 | 소품 `kind: "street_sign"`, `source: "game"`, `estimated: true`, `name_source: "osm"`, `osm`(도로 way 목록) |
| 서울포이초등학교 | 건물 2동·부지·운동장은 OSM. 4층 높이, 크림색·초록 창틀, 교명 간판·시계, 길 쪽 담장, 교문 위치(은행나무 구간 가운데), 축구 골대는 게임에서 정함 | 건물 `kind: "elementary"`, 소품 `source: "game"` |
| 지도 밖 원경(`scripts/backdrop.gd`) | 실제 자료가 아님. 사방을 둘러싼 고리 지형, 북쪽 먼 언덕, 북동쪽 고층 아파트 실루엣, 나머지 방향 저층 주택 띠를 시드 고정 난수로 게임에서 만든 Low Poly 모양. 코스 선에서 150m 이상 떨어뜨려 놓고, 위치만 동네 방향(사진 참고: 북쪽 나무 언덕, 북동쪽 고층 단지, 나머지 저층 주택가)을 따름. 실제 건물·번지·높이와 무관 | 게임 `source: "game"`, `estimated: true`. 데이터 파일 없음(코드로 생성) |

## 데이터 받는 원칙

- 데이터는 OSMnx가 Overpass API로 **한 번** 받아 `data/osm/raw/`에 캐시한다. `--refresh` 없이는 다시 받지 않는다.
- OSM 기본 타일 서버(tile.openstreetmap.org)는 쓰지 않는다. 대량 다운로드도 하지 않는다.
- 범위는 등원 경로 주변 100m(그래프는 반경 1.5km)로 제한한다.

## 상업적으로 배포한다면 확인할 것

- 파생 데이터베이스(위 표) 공개 의무와 방식(ODbL 4.4, 4.6)
- 3D 모델(`Map_*.glb`)을 Produced Work로 볼지 파생 데이터베이스로 볼지
- 앱 스토어 등에서 출처 표시 위치(화면 안 표시 + 설명란)
- 채움 건물·추정 값이 실제와 다르다는 안내
