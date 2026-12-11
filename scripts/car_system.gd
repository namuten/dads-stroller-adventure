extends Node3D
## 차도 자동차. 길(course)의 단면 car_lanes를 따라 달린다 (dir +1 = 플레이어와 같은 방향, −1 = 마주 오는 차).
## 각 차는 Area3D(layer 5 "car")로 플레이어와 닿으면 player.hit_by_car() → 실패.
## 차선이 없는 곳(보행로·횡단보도 구간)에는 차를 두지 않는다. 플레이어 주변에서 재활용.

signal honk

const M = preload("res://scripts/mesh_util.gd")
const Audio = preload("res://scripts/audio.gd")
const Course = preload("res://scripts/course.gd")

const CAR_COUNT := 10
const MIN_SPEED := 9.0
const MAX_SPEED := 16.0
const ALLEY_SPEED := Vector2(5.0, 8.0)  # 차선 1개(골목) 속도
const AHEAD := 160.0   # 플레이어 앞쪽 재배치 범위
const BEHIND := 40.0   # 플레이어 뒤쪽 이 거리 넘으면 재배치
const MIN_CAR_GAP := 12.0
const START_CLEAR := 60.0  # 시작할 때 플레이어 앞 이 거리 안엔 마주 오는 차를 두지 않음
const HONK_DIST := 25.0
const WHEEL_R := 0.32
const LAYER_CAR := 16
const LAYER_PLAYER := 1
const CAR_SIZE := Vector3(1.8, 1.5, 4.0)
const STOP_LOOK := 10.0     # 정지선 이 거리 안이면 초록불에 멈춤
const CROSS_CARS := 3       # cross_paths 하나당 차 수
const CROSS_ACTIVE := 80.0  # 플레이어가 횡단보도 이 거리 안일 때만 교차 차량 운행
const CROSS_WAIT := Vector2(1.0, 3.0)
const CROSS_SPEED := Vector2(8.0, 12.0)
const CROSS_KEEP_RIGHT := 2.0  # 경로(도로 중심선)에서 진행 방향 오른쪽으로

const COLORS := [
	Color(0.95, 0.35, 0.35), Color(0.35, 0.6, 0.95), Color(1.0, 0.85, 0.3),
	Color(0.95, 0.95, 0.95), Color(0.4, 0.8, 0.5), Color(0.25, 0.25, 0.3),
]

@export var player_path: NodePath

## main이 주입 (없으면 직선)
var course = Course.straight()
var cars: Array = []  # [{node, wheels, speed, dir, s, lane, t, honked}]
## main이 넣는 횡단보도 노드들 (crosswalk.gd)
var crosswalks: Array = []
var cross_cars: Array = []  # [{node, wheels, pts, cum, d, speed, wait, cw, stop_at, t}]
var _player: Node3D
var _rng := RandomNumberGenerator.new()
var _started := false


func _ready() -> void:
	_rng.seed = 424242
	_player = get_node(player_path)
	for i in CAR_COUNT:
		var car := _make_car(COLORS[i % COLORS.size()])
		add_child(car["node"])
		car["dir"] = 1 if i % 2 == 0 else -1
		car["lane"] = 0
		car["s"] = 0.0
		car["speed"] = MIN_SPEED
		car["t"] = _rng.randf() * TAU
		car["honked"] = false
		cars.append(car)
		var engine := Audio.make_3d(Audio.make_loop(Audio.ENGINE), Audio.ENGINE_VOLUME_DB, Audio.ENGINE_MAX_DISTANCE)
		car["node"].add_child(engine)
		car["engine"] = engine
		engine.play(_rng.randf())
		_add_hitbox(car["node"])
	_start.call_deferred()


## course 주입 뒤 첫 배치
func _start() -> void:
	var ps: float = _player.s
	for car in cars:
		var lo := ps - BEHIND if car["dir"] > 0 else ps + START_CLEAR
		_place(car, _rng.randf_range(lo, ps + AHEAD))
	_build_cross_traffic()
	_started = true


func _physics_process(delta: float) -> void:
	if not _started:
		return
	var ps: float = _player.s
	for car in cars:
		var node: Node3D = car["node"]
		car["t"] += delta
		car["s"] += car["dir"] * _step_to_stop(car["s"], car["dir"], car["speed"] * delta)
		var offset = _lane_offset(car)
		if offset == null or car["s"] < 0.0 or car["s"] > course.length:
			_respawn(car, ps)
			continue
		_set_transform(car, offset)
		# 차체 살짝 출렁임 + 바퀴 회전
		node.get_child(0).position.y = 0.05 * sin(car["t"] * 9.0) * 0.3
		for w in car["wheels"]:
			w.rotate_object_local(Vector3.UP, -car["speed"] * delta / WHEEL_R)
		# 같은 방향 차가 뒤에서 가까이 오면 경적 한 번
		var behind: float = ps - car["s"]
		if car["dir"] > 0 and behind > 0.0 and behind < HONK_DIST and not car["honked"]:
			car["honked"] = true
			honk.emit()
		if car["s"] > ps + AHEAD + 40.0 or car["s"] < ps - BEHIND:
			_respawn(car, ps)


	_update_cross_traffic(delta, ps)


## 초록불인 횡단보도 정지선 앞이면 거기까지만 간다
func _step_to_stop(s: float, dir: int, step: float) -> float:
	for cw in crosswalks:
		if not cw.cars_must_stop():
			continue
		var dist: float = (cw.stop_line(dir) - s) * dir
		if dist >= 0.0 and dist <= STOP_LOOK + step:
			step = minf(step, dist)
	return step


# ---------- 교차 차량 (횡단보도를 가로지르는 차) ----------

func _crosswalk(i: int):
	for cw in crosswalks:
		if cw.index == i:
			return cw
	return null


func _build_cross_traffic() -> void:
	for p in course.cross_paths:
		var cw = _crosswalk(int(p.crosswalk))
		if cw == null or p.points.size() < 2:
			continue
		var pts := PackedVector3Array()
		var cum := PackedFloat32Array()
		for q in p.points:
			var v := Vector3(q[0], 0.0, q[1])
			cum.append(0.0 if pts.is_empty() else cum[cum.size() - 1] + v.distance_to(pts[pts.size() - 1]))
			pts.append(v)
		for k in CROSS_CARS:
			var car := _make_car(COLORS[(cross_cars.size() + 3) % COLORS.size()])
			add_child(car["node"])
			_add_hitbox(car["node"], "cross%d/%+d" % [cw.index, int(p.dir)])
			car.merge({"pts": pts, "cum": cum, "d": cum[cum.size() - 1] * k / CROSS_CARS, "wait": 0.0, "cw": cw,
				# 데이터의 stop_at = 중심 − 3.5 → 실제 정지 위치는 중심 − cw.cross_clearance()
				"stop_at": float(p.stop_at) + 3.5 - cw.cross_clearance(), "t": 0.0, "speed": _rng.randf_range(CROSS_SPEED.x, CROSS_SPEED.y)})
			car["node"].visible = false
			cross_cars.append(car)


func _update_cross_traffic(delta: float, ps: float) -> void:
	for car in cross_cars:
		var cw = car["cw"]
		var node: Node3D = car["node"]
		var center: float = (cw.section.from + cw.section.to) / 2.0
		if absf(ps - center) > CROSS_ACTIVE:
			node.visible = false
			continue
		if car["wait"] > 0.0 or (car["d"] == 0.0 and car["stop_at"] < 1.0 and cw.cars_must_stop()):
			# 정지선이 경로 시작보다 앞이면(경로가 짧음) 초록불 동안엔 출발하지 않는다
			car["wait"] -= delta
			node.visible = false
			continue
		var step: float = car["speed"] * delta
		if cw.cars_must_stop():
			var dist: float = car["stop_at"] - car["d"]
			if dist >= 0.0 and dist <= STOP_LOOK + step:
				step = minf(step, dist)
		car["d"] += step
		var total: float = car["cum"][car["cum"].size() - 1]
		if car["d"] >= total:
			car["d"] = 0.0
			car["wait"] = _rng.randf_range(CROSS_WAIT.x, CROSS_WAIT.y)
			car["speed"] = _rng.randf_range(CROSS_SPEED.x, CROSS_SPEED.y)
			node.visible = false
			continue
		node.visible = true
		node.global_transform = _path_transform(car["pts"], car["cum"], car["d"])
		for w in car["wheels"]:
			w.rotate_object_local(Vector3.UP, -step / WHEEL_R)


func _path_transform(pts: PackedVector3Array, cum: PackedFloat32Array, d: float) -> Transform3D:
	var i := 0
	while i < cum.size() - 2 and cum[i + 1] < d:
		i += 1
	var seg := cum[i + 1] - cum[i]
	var t := (d - cum[i]) / seg if seg > 0.0 else 0.0
	var f := (pts[i + 1] - pts[i]).normalized()
	var right := Vector3(-f.z, 0.0, f.x)
	var pos := pts[i].lerp(pts[i + 1], t) + right * CROSS_KEEP_RIGHT
	return Transform3D(Basis(right, Vector3.UP, -f), pos)


func _respawn(car: Dictionary, ps: float) -> void:
	if car["dir"] > 0:
		# 같은 방향 차: 플레이어보다 빠르니 뒤에서 다시 출발 (앞으로 지나쳤거나 차선이 끝난 경우)
		_place(car, ps - BEHIND + 5.0 if car["s"] > ps else ps + AHEAD - _rng.randf_range(0.0, 30.0))
	else:
		_place(car, ps + AHEAD - _rng.randf_range(0.0, 30.0))


## s 근처에서 그 차의 방향 차선이 있는 자리를 찾아 놓는다. 없으면 숨긴다.
func _place(car: Dictionary, s: float) -> void:
	var node: Node3D = car["node"]
	for attempt in 8:
		var ss := clampf(s - attempt * MIN_CAR_GAP * car["dir"], 0.0, course.length)
		if _lanes_for(car["dir"], ss).is_empty() or _too_close(car, ss):
			continue
		car["s"] = ss
		var lanes := _lanes_for(car["dir"], ss)
		car["lane"] = _rng.randi() % lanes.size()
		var alley: bool = course.cross_at(ss).car_lanes.size() == 1
		car["speed"] = _rng.randf_range(ALLEY_SPEED.x, ALLEY_SPEED.y) if alley else _rng.randf_range(MIN_SPEED, MAX_SPEED)
		car["honked"] = false
		node.visible = true
		_set_transform(car, _lane_offset(car))
		if car.has("engine"):
			# 빠른 차일수록 엔진음이 높다
			(car["engine"] as AudioStreamPlayer3D).pitch_scale = 0.7 + car["speed"] / 30.0
		return
	node.visible = false
	car["s"] = -1000.0


func _too_close(car: Dictionary, s: float) -> bool:
	for other in cars:
		if other != car and other["dir"] == car["dir"] and absf(other["s"] - s) < MIN_CAR_GAP:
			return true
	return false


func _lanes_for(dir: int, s: float) -> Array:
	return course.cross_at(s).car_lanes.filter(func(c): return int(c.dir) == dir)


## 지금 s에서 차선 오프셋. 차선이 사라졌으면 null, 개수가 바뀌었으면 클램프
func _lane_offset(car: Dictionary):
	var lanes := _lanes_for(car["dir"], car["s"])
	if lanes.is_empty():
		return null
	car["lane"] = clampi(car["lane"], 0, lanes.size() - 1)
	return float(lanes[car["lane"]].offset)


func _set_transform(car: Dictionary, offset: float) -> void:
	var node: Node3D = car["node"]
	var b: Basis = course.basis_at(car["s"])
	if car["dir"] < 0:
		b = b.rotated(Vector3.UP, PI)
	node.global_transform = Transform3D(b, course.position_at(car["s"], offset))


func _add_hitbox(node: Node3D, label := "route") -> void:
	var area := Area3D.new()
	area.collision_layer = LAYER_CAR
	area.collision_mask = LAYER_PLAYER
	area.monitorable = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = CAR_SIZE
	shape.shape = box
	shape.position = Vector3(0, CAR_SIZE.y / 2.0, 0)
	area.add_child(shape)
	node.add_child(area)
	area.body_entered.connect(func(body: Node3D) -> void:
		if node.visible and body.has_method("hit_by_car"):
			print("CAR: %s car at %s hit player" % [label, node.global_position])
			body.hit_by_car())


func _make_car(color: Color) -> Dictionary:
	var root := Node3D.new()
	var body := Node3D.new()  # child(0): 출렁임 대상
	root.add_child(body)
	M.add(body, M.box(Vector3(1.8, 0.6, 4.0)), Vector3(0, 0.6, 0), color)
	M.add(body, M.box(Vector3(1.6, 0.55, 2.2)), Vector3(0, 1.17, 0.2), color.lightened(0.15))
	# 창문
	M.add(body, M.box(Vector3(1.62, 0.4, 0.05)), Vector3(0, 1.2, -0.9), Color(0.55, 0.75, 0.9))
	M.add(body, M.box(Vector3(1.62, 0.4, 0.05)), Vector3(0, 1.2, 1.3), Color(0.55, 0.75, 0.9))
	# 후미등 (+z가 뒤쪽: 차는 -z로 진행)
	for x in [-0.7, 0.7]:
		M.add(body, M.box(Vector3(0.3, 0.15, 0.05)), Vector3(x, 0.7, 2.01), Color(1, 0.2, 0.2))
		M.add(body, M.box(Vector3(0.3, 0.15, 0.05)), Vector3(x, 0.7, -2.01), Color(1, 1, 0.8))
	M.merge(body)  # 몸체 부품을 한 메시로 (draw call 줄이기). 바퀴는 따로 돈다
	var wheels: Array = []
	for p in [Vector3(-0.9, WHEEL_R, -1.3), Vector3(0.9, WHEEL_R, -1.3), Vector3(-0.9, WHEEL_R, 1.3), Vector3(0.9, WHEEL_R, 1.3)]:
		var w := M.add(root, M.cyl(WHEEL_R, WHEEL_R, 0.25, 10), p, Color(0.15, 0.15, 0.18))
		w.rotation_degrees = Vector3(0, 0, 90)
		wheels.append(w)
	return {"node": root, "wheels": wheels}

