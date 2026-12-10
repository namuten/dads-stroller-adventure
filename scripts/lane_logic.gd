extends RefCounted
## 레인/속도 계산 순수 함수. 씬에 의존하지 않아 headless 테스트 가능.

## 인도 안 3레인 x 좌표 (0: 건물 쪽, 2: 차도 쪽)
const LANE_X: Array[float] = [-3.0, -1.5, 0.0]
## 차도 쪽 끝 레인에서 한 번 더 이동했을 때의 가상 레인 (B안: 연석을 넘어 차도로)
const ROAD_LANE := 3
const ROAD_X := 3.2

const BASE_SPEED := 8.0
const MIN_SPEED := 4.0
const MAX_SPEED := 14.0


static func next_lane(current: int, dir: int) -> int:
	return clampi(current + dir, 0, ROAD_LANE)


static func lane_to_x(lane: int) -> float:
	if lane >= ROAD_LANE:
		return ROAD_X
	return LANE_X[clampi(lane, 0, LANE_X.size() - 1)]


static func clamp_speed(v: float) -> float:
	return clampf(v, MIN_SPEED, MAX_SPEED)

## 정지 후 다시 출발할 때 가속도 (m/s²)
const ACCELERATION := 6.0


## 경로 단면의 레인 오프셋. lanes_to가 있으면 from→to 구간에서 s로 선형 보간한다.
static func lane_offset(cross: Dictionary, lane: int, s := -1.0) -> float:
	var lanes: Array = cross.lanes
	var i := clampi(lane, 0, lanes.size() - 1)
	var o: float = lanes[i]
	if s >= 0.0 and cross.has("lanes_to") and cross.lanes_to != null:
		var span: float = cross.to - cross.from
		var t := clampf((s - cross.from) / span, 0.0, 1.0) if span > 0.0 else 1.0
		o = lerpf(o, cross.lanes_to[i], t)
	return o


## 키 방향(+1 = 실제 오른쪽)을 레인 인덱스 방향으로. 오프셋이 줄어드는 단면이면 뒤집는다.
static func index_dir(cross: Dictionary, dir: int) -> int:
	var lanes: Array = cross.lanes
	return dir if lanes[lanes.size() - 1] >= lanes[0] else -dir


## allow_stop(횡단보도 앞)이면 0까지 감속 가능. 아니면 최저 속도 아래에서는 ACCELERATION으로 부드럽게 올라온다.
static func next_speed(v: float, accel: float, dt: float, allow_stop: bool) -> float:
	var v2 := v + accel * dt
	if allow_stop:
		return clampf(v2, 0.0, MAX_SPEED)
	if v < MIN_SPEED:
		if v2 >= MIN_SPEED:
			return minf(v2, MAX_SPEED)
		return minf(maxf(v2, v + ACCELERATION * dt), MIN_SPEED)
	return clampf(v2, MIN_SPEED, MAX_SPEED)


## 횡단보도 건너기 한 걸음: 옆으로 step만큼 target 쪽으로 걷고, s는 진행 비율만큼 [from, to] 안에서 나아간다.
## 반환 Vector2(s, lateral)
static func crossing_step(lateral: float, start_lat: float, target_lat: float, from: float, to: float, step: float) -> Vector2:
	var lat := move_toward(lateral, target_lat, step)
	var span := target_lat - start_lat
	var p := clampf((lat - start_lat) / span, 0.0, 1.0) if absf(span) > 1e-4 else 1.0
	return Vector2(from + (to - from) * p, lat)


## 길 기준 움직임(옆 d_lat, 앞 d_s) → 몸을 돌릴 Y 회전 (오른쪽이 음수)
static func crossing_yaw(d_lat: float, d_s: float) -> float:
	return -atan2(d_lat, d_s)
