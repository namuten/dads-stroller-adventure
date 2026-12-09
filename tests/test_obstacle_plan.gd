extends SceneTree
## Run: godot --headless --path . -s tests/test_obstacle_plan.gd

const Plan = preload("res://scripts/obstacle_plan.gd")

var _failures := 0


func _init() -> void:
	var course := 600.0
	for seed in range(1, 51):
		var rows: Array = Plan.generate(seed, course)
		_true(rows.size() > 15, "seed %d has enough rows (%d)" % [seed, rows.size()])
		_true(Plan.is_passable(rows), "seed %d passable" % seed)
		var prev := -INF
		for row in rows:
			var d: float = row["distance"]
			_true(d >= Plan.START_SAFE and d <= course - Plan.END_SAFE, "seed %d row in range (%.1f)" % [seed, d])
			_true(d - prev >= Plan.MIN_GAP, "seed %d gap >= MIN_GAP" % seed)
			prev = d
			var items: Array = row["items"]
			_true(items.size() >= 1 and items.size() <= 2, "seed %d row blocks 1..2 lanes" % seed)
			var lanes := {}
			for it in items:
				_true(it["lane"] in [0, 1, 2], "lane valid")
				_true(it["kind"] in Plan.KINDS, "kind valid (%s)" % it["kind"])
				lanes[it["lane"]] = true
			_true(lanes.size() == items.size(), "seed %d lanes unique in row" % seed)
			_true(Plan.free_lanes(row).size() >= 1, "row has free lane")

	# 결정성
	_true(Plan.generate(7, course) == Plan.generate(7, course), "same seed same plan")
	_true(Plan.generate(7, course) != Plan.generate(8, course), "different seed different plan")

	# is_passable 은 잘못된 계획을 거부해야 함
	var blocked := [{"distance": 40.0, "items": [{"lane": 0, "kind": "pot"}, {"lane": 1, "kind": "pot"}, {"lane": 2, "kind": "pot"}]}]
	_true(not Plan.is_passable(blocked), "3 lanes blocked -> not passable")
	var too_close := [{"distance": 40.0, "items": [{"lane": 0, "kind": "pot"}]}, {"distance": 45.0, "items": [{"lane": 2, "kind": "pot"}]}]
	_true(not Plan.is_passable(too_close), "rows too close -> not passable")
	_true(Plan.free_lanes({"distance": 1.0, "items": [{"lane": 1, "kind": "sign"}]}) == [0, 2], "free_lanes")

	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _true(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: " + label)
