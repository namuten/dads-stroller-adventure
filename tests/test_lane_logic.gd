extends SceneTree
## Run: godot --headless --path . -s tests/test_lane_logic.gd

const LaneLogic = preload("res://scripts/lane_logic.gd")

var _failures := 0


func _init() -> void:
	# 건물 쪽 끝(L0)에서는 더 못 감
	_eq(LaneLogic.next_lane(0, -1), 0, "L0 left stays")
	_eq(LaneLogic.next_lane(0, 1), 1, "L0 right -> L1")
	_eq(LaneLogic.next_lane(1, -1), 0, "L1 left -> L0")
	# 차도 쪽 끝(L2)에서 오른쪽 -> 차도 이탈 (B안)
	_eq(LaneLogic.next_lane(2, 1), LaneLogic.ROAD_LANE, "L2 right -> road")
	# 차도 닿기 전 되돌리기 허용
	_eq(LaneLogic.next_lane(LaneLogic.ROAD_LANE, -1), 2, "road left -> L2")
	_eq(LaneLogic.next_lane(LaneLogic.ROAD_LANE, 1), LaneLogic.ROAD_LANE, "road right stays")
	_eq(LaneLogic.next_lane(1, 0), 1, "no dir stays")

	_eq(LaneLogic.lane_to_x(0), -3.0, "L0 x")
	_eq(LaneLogic.lane_to_x(1), -1.5, "L1 x")
	_eq(LaneLogic.lane_to_x(2), 0.0, "L2 x")
	_eq(LaneLogic.lane_to_x(LaneLogic.ROAD_LANE), 3.2, "road x")

	_eq(LaneLogic.clamp_speed(20.0), 14.0, "speed max")
	_eq(LaneLogic.clamp_speed(1.0), 4.0, "speed min")
	_eq(LaneLogic.clamp_speed(8.0), 8.0, "speed in range")

	# 경로 단면 기반
	var straight_cross := {"lanes": [-3.0, -1.5, 0.0, 3.2]}
	_eq(LaneLogic.lane_offset(straight_cross, 3), 3.2, "lane_offset road")
	_eq(LaneLogic.lane_offset(straight_cross, 9), 3.2, "lane_offset clamps")
	var blend := {"from": 10.0, "to": 20.0, "lanes": [0.0, 1.0, 2.0, 3.0], "lanes_to": [10.0, 11.0, 12.0, 13.0]}
	_eq(LaneLogic.lane_offset(blend, 1, 15.0), 6.0, "lane_offset blends with s")
	_eq(LaneLogic.lane_offset(blend, 1), 1.0, "lane_offset without s")
	# 오른쪽 키 = 실제 오른쪽: 레인 오프셋이 줄어드는 단면(오른쪽 인도)에선 인덱스 방향을 뒤집는다
	_eq(LaneLogic.index_dir({"lanes": [-7.5, -6.25, -5.0, -3.3]}, 1), 1, "left walk: right key → +index")
	_eq(LaneLogic.index_dir({"lanes": [7.5, 6.25, 5.0, 3.3]}, 1), -1, "right walk: right key → -index")
	# 속도
	_eq(LaneLogic.next_speed(0.0, 0.0, 0.1, true), 0.0, "stop allowed stays 0")
	_eq(LaneLogic.next_speed(0.0, 0.0, 0.1, false), 0.6, "leaves stop smoothly")
	_eq(LaneLogic.next_speed(3.9, 0.0, 0.1, false), 4.0, "reaches min")
	_eq(LaneLogic.next_speed(20.0, 0.0, 0.1, false), 14.0, "max clamp")
	_eq(LaneLogic.next_speed(8.0, -100.0, 0.1, true), 0.0, "brake to 0 when allowed")
	_eq(LaneLogic.next_speed(8.0, 10.0, 0.1, false), 9.0, "accelerate")

	# 횡단보도 건너기: 옆(lateral)으로 걷는 만큼 s는 구간 안에서 비례해 나아간다
	var r: Vector2 = LaneLogic.crossing_step(-7.5, -7.5, 7.5, 100.0, 106.0, 3.0)
	_eq(r.y, -4.5, "crossing lateral step")
	_eq(r.x, 101.2, "crossing s proportional")
	var end: Vector2 = LaneLogic.crossing_step(7.0, -7.5, 7.5, 100.0, 106.0, 3.0)
	_eq(end.y, 7.5, "crossing clamps at target")
	_eq(end.x, 106.0, "crossing ends at section end")
	# 걷는 방향 → 몸 돌림: 오른쪽으로 건너면 오른쪽(음의 Y 회전)
	_eq(LaneLogic.crossing_yaw(1.0, 0.0) < -1.5, true, "facing right while crossing right")
	_eq(LaneLogic.crossing_yaw(-1.0, 0.0) > 1.5, true, "facing left while crossing left")

	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _eq(actual, expected, label: String) -> void:
	if typeof(actual) == TYPE_FLOAT and typeof(expected) == TYPE_FLOAT:
		if absf(actual - expected) > 1e-4:
			_failures += 1
			printerr("FAIL: %s — expected %s, got %s" % [label, expected, actual])
		return
	if actual != expected:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, expected, actual])
