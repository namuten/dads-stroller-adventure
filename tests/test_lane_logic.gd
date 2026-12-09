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

	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _eq(actual, expected, label: String) -> void:
	if actual != expected:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, expected, actual])
