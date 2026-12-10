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

	# 짧은 은행나무 구간 (지도 코스): 여유 거리를 길이에 맞춰 줄인다
	var length := 60.0
	while length <= 300.0:
		var m: Vector2 = Plan.margins_for(length)
		for seed in range(1, 51):
			var r: Array = Plan.generate(seed, length, m.x, m.y)
			_true(Plan.is_passable(r), "len %d seed %d passable" % [length, seed])
			_true(r.size() >= 1, "len %d seed %d has rows" % [length, seed])
			for row in r:
				_true(row["distance"] >= m.x and row["distance"] <= length - m.y, "len %d row in margins" % length)
		length += 20.0
	_true(Plan.margins_for(600.0) == Vector2(30, 25), "margins_for(600)")
	_true(Plan.margins_for(100.0) == Vector2(15, 10), "margins_for(100)")

	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _true(cond: bool, label: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: " + label)
