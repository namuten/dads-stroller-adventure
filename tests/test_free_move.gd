extends SceneTree
## 자유 이동: 길 위치 계산, 입력 없으면 정지, 건물 통과 금지, 지도 밖 금지, 도착.
## godot --headless --path . -s tests/test_free_move.gd

const Course = preload("res://scripts/course.gd")
const Props = preload("res://scripts/props.gd")
var fails := 0
var props: Array = Props.load_props()


func _init() -> void:
	_run.call_deferred()


func _ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: ", what)


func _steps(n: int) -> void:
	for i in n:
		await physics_frame


func _eq_count(poles: Array) -> void:
	var want := 0
	for q in props:
		want += {"ginkgo": 1, "lamp": 1, "signal": 1, "street_sign": 1, "gate": 2}.get(q.kind, 0)
	_ok(poles.size() == want, "pole count %d want %d" % [poles.size(), want])
	print("poles: ", poles.size())


func _put(p: CharacterBody3D, pos: Vector3, heading: float) -> void:
	p.global_position = pos
	p.heading = heading
	p.speed = 0.0
	p._full_search = 0


func _run() -> void:
	var c = Course.load_or_straight("res://data/course.json")
	for s in [5.0, 120.0, 300.0, 600.0]:
		for off in [-3.0, 0.0, 4.0]:
			var r: Vector2 = c.project(c.position_at(s, off))
			_ok(absf(r.x - s) < 1.5 and absf(r.y - off) < 0.4, "project s=%s off=%s -> %s" % [s, off, r])

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _steps(5)
	main._start_game()
	main.cars.process_mode = Node.PROCESS_MODE_DISABLED  # 차는 빼고 움직임만 본다
	for car in main.cars.cars + main.cars.cross_cars:
		car["node"].position.y = -50.0
	var p: CharacterBody3D = main.player
	_ok(p.roam, "roam by default")

	var from := p.global_position
	await _steps(60)
	_ok(p.global_position.distance_to(from) < 0.05, "stands still without input")

	Input.action_press("speed_up")
	await _steps(60)
	_ok(p.global_position.distance_to(from) > 4.0, "walks forward")
	Input.action_release("speed_up")
	await _steps(60)
	_ok(is_zero_approx(p.speed), "stops on release")
	var h: float = p.heading
	Input.action_press("move_left")
	await _steps(20)
	Input.action_release("move_left")
	_ok(wrapf(p.heading - h, -PI, PI) > 0.3, "turns left")
	await _steps(30)

	var space := p.get_world_3d().direct_space_state
	Input.action_press("speed_up")
	# 나무·가로등: 정면으로 걸어가면 앞에서 막힌다 + 인도 가운데(레인 1)는 막지 않는다
	var poles := main.find_children("*", "StaticBody3D", true, false).filter(func(b): return b.collision_layer == 64)
	_eq_count(poles)
	var stopped := 0
	# 나무·가로등은 6개마다, 신호등·도로명판·교문은 전부
	var picks: Array = []
	for i in poles.size():
		var o: Vector3 = poles[i].global_position
		var special: bool = props.any(func(q): return q.kind in ["signal", "street_sign", "gate"] and Vector2(q.x - o.x, q.z - o.z).length() < 3.2)
		if special or i % 6 == 0:
			picks.append(i)
	for i in picks:
		var pole: Vector3 = poles[i].global_position
		var d: Vector3 = c.forward_at(c.project(pole).x)
		_put(p, Vector3(pole.x, 0.15, pole.z) - d * 3.5, atan2(-d.x, -d.z))
		p.safety = 99  # 은행나무 길 장애물에 부딪혀 끝나지 않게
		await _steps(70)
		if not p.active:
			break
		_ok((p.global_position - pole).dot(d) < 0.0 or absf((p.global_position - pole).cross(d).y) > 0.5, "passed through pole %d" % i)
		stopped += 1
	_ok(stopped == picks.size() and stopped >= 25, "poles checked (%d)" % stopped)
	var probe := PhysicsShapeQueryParameters3D.new()
	var body_box := BoxShape3D.new()
	body_box.size = Vector3(0.9, 1.6, 2.1)
	probe.shape = body_box
	probe.collision_mask = 64
	var s2 := 1.0
	while s2 < c.length:
		probe.transform = Transform3D(c.basis_at(s2), c.position_at(s2, c.lane_offset_at(s2, 1)) + Vector3(0, 1.0, 0))
		_ok(space.intersect_shape(probe, 1).is_empty(), "pole blocks sidewalk centre at s=%.0f" % s2)
		s2 += 1.0

	# 여러 지점에서 사방으로 걸어 벽 충돌을 확인: 지나간 선분이 벽을 가로지르면 안 된다
	var blocked := 0
	Input.action_press("speed_up")
	for s in [20.0, 80.0, 150.0, 420.0, 560.0]:
		for k in 8:
			_put(p, c.position_at(s, c.lane_offset_at(s, 1)) + Vector3(0, 0.15, 0), k * TAU / 8.0)
			await _steps(2)
			for i in 40:
				var a := p.global_position + Vector3(0, 1.0, 0)
				await _steps(5)
				if not p.active:
					break
				var q := PhysicsRayQueryParameters3D.create(a, p.global_position + Vector3(0, 1.0, 0), 4)
				_ok(space.intersect_ray(q).is_empty(), "passed through wall s=%s k=%d at %s" % [s, k, a])
				if p.get_slide_collision_count() > 0:
					blocked += 1
				var r2: Vector2 = c.project(p.global_position)
				var ctr: Vector3 = c.position_at(r2.x)
				_ok(Vector2(p.global_position.x - ctr.x, p.global_position.z - ctr.z).length() <= p.ROAM_LIMIT + 0.5, "inside map")
			if not p.active:
				break
	_ok(blocked > 0, "buildings block (blocked=%d)" % blocked)

	if p.active:
		var g: Vector3 = c.position_at(c.length - 12.0)
		var f: Vector3 = c.forward_at(c.length - 12.0)
		_put(p, g + Vector3(0, 0.15, 0), atan2(-f.x, -f.z))
		await _steps(180)
	Input.action_release("speed_up")
	_ok(main.state == main.State.FINISHED, "arrives (state=%s)" % main.state)
	print("blocked samples: ", blocked)
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(1 if fails else 0)
