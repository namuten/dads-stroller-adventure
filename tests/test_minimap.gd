extends SceneTree
## Run: godot --headless --path . -s tests/test_minimap.gd

const Minimap = preload("res://scripts/minimap.gd")

var _failures := 0


func _init() -> void:
	# 가로로 긴 영역(400×100)을 200×200 칸에 여백 10으로: 비율 유지, 가운데 정렬, 북쪽(−z)이 위
	var t: Transform2D = Minimap.fit(Vector2(0, -100), Vector2(400, 0), Vector2(200, 200), 10.0)
	_near(t * Vector2(0, -100), Vector2(10, 77.5), "top-left (north-west)")
	_near(t * Vector2(400, 0), Vector2(190, 122.5), "bottom-right")
	_near(t * Vector2(200, -50), Vector2(100, 100), "center")
	# 남쪽(+z)이 화면 아래
	_true((t * Vector2(0, 0)).y > (t * Vector2(0, -100)).y, "north up")
	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _near(a: Vector2, b: Vector2, label: String) -> void:
	if a.distance_to(b) > 0.01:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, b, a])


func _true(c: bool, label: String) -> void:
	if not c:
		_failures += 1
		printerr("FAIL: " + label)
