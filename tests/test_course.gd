extends SceneTree
## Run: godot --headless --path . -s tests/test_course.gd

const Course = preload("res://scripts/course.gd")
const FIXTURE := "res://tests/fixtures/course_l.json"

var _failures := 0


func _init() -> void:
	_straight_matches_old()
	_l_shape()
	_corner_no_fold()
	_fallbacks()
	_approach_zone()
	_lanes_to_blend()
	_ground_y()
	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _straight_matches_old() -> void:
	var c = Course.straight()
	_near(c.position_at(10.0, 3.2), Vector3(3.2, 0, -10), "straight pos")
	_near(c.forward_at(5.0), Vector3(0, 0, -1), "straight fwd")
	_near(c.right_at(5.0), Vector3(1, 0, 0), "straight right")
	_eq(c.cross_at(0.0).lanes, [-3.0, -1.5, 0.0, 3.2], "straight lanes")
	var g = c.sections_of("ginkgo")
	_eq(g.size(), 1, "straight one ginkgo")
	_eq([g[0].from, g[0].to], [0.0, 600.0], "straight ginkgo range")
	_eq(c.is_map, false, "straight not map")
	_eq(c.length, 600.0, "straight length")


func _l_shape() -> void:
	var c = Course.load_or_straight(FIXTURE)
	_eq(c.is_map, true, "fixture loads")
	_near(c.position_at(0.0), Vector3.ZERO, "L start")
	_near(c.forward_at(10.0), Vector3(0, 0, -1), "L fwd north")
	_near(c.forward_at(c.length - 5.0), Vector3(1, 0, 0), "L fwd east")
	_near(c.right_at(c.length - 5.0), Vector3(0, 0, 1), "L right east")
	var b = c.basis_at(10.0)
	_near(-b.z, Vector3(0, 0, -1), "basis -Z forward")
	_near(c.position_at(10.0, 2.0), Vector3(2, 0, -10), "L offset right")


func _corner_no_fold() -> void:
	var c = Course.load_or_straight(FIXTURE)
	for off in [-3.0, 3.2]:
		var prev = c.position_at(0.0, off)
		var s := 0.25
		var ok := true
		while s <= c.length:
			var p = c.position_at(s, off)
			var d: float = p.distance_to(prev)
			if d <= 0.0 or d > 0.6:
				ok = false
				printerr("fold at s=%.2f off=%.1f d=%.3f" % [s, off, d])
				break
			prev = p
			s += 0.25
		_eq(ok, true, "corner no fold off=%s" % off)


func _fallbacks() -> void:
	var a = Course.load_or_straight("res://nope.json")
	_eq(a.is_map, false, "missing → straight")
	_eq(a.length, 600.0, "missing length")
	var b = Course.load_or_straight("res://tests/fixtures/bad.json")
	_eq(b.is_map, false, "bad json → straight")


func _approach_zone() -> void:
	var c = Course.load_or_straight(FIXTURE)
	# 접근 구간 20m: 최고 속도 14m/s에서 6m/s²로 멈추는 거리(16.3m)보다 길게
	_eq(c.in_crosswalk_approach(19.0), -1, "before zone")
	_eq(c.in_crosswalk_approach(21.0), 1, "zone start")
	_eq(c.in_crosswalk_approach(44.0), 1, "zone end")
	_eq(c.in_crosswalk_approach(45.0), -1, "after zone")
	_eq(c.section_at(42.0).type, "crosswalk", "section_at")


func _lanes_to_blend() -> void:
	var c = Course.load_or_straight(FIXTURE)
	_near_f(c.lane_offset_at(42.0, 0), 0.0, "blend mid lane0")   # -3 → 3 의 중간
	_near_f(c.lane_offset_at(40.0, 3), 3.2, "blend start lane3")
	_near_f(c.lane_offset_at(44.0, 3), 9.2, "blend end lane3")
	_near_f(c.lane_offset_at(20.0, 1), -1.5, "no blend")


func _ground_y() -> void:
	var c = Course.load_or_straight(FIXTURE)
	_near_f(c.ground_y(20.0, -1.5), 0.15, "on sidewalk")
	_near_f(c.ground_y(20.0, 4.0), 0.0, "on road")


func _near(a: Vector3, b: Vector3, label: String) -> void:
	if a.distance_to(b) > 0.05:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, b, a])


func _near_f(a: float, b: float, label: String) -> void:
	if absf(a - b) > 0.05:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, b, a])


func _eq(actual, expected, label: String) -> void:
	if actual != expected:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, expected, actual])
