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
