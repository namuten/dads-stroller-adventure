extends Node3D
## 차도 자동차. 플레이어와 별개 이동 시스템, 충돌체 없음.
## x는 차도 차선 중심에 고정 → 차도 밖으로 나가지 않는다. 플레이어 주변에서 재활용.

const M = preload("res://scripts/mesh_util.gd")
const World = preload("res://scripts/world.gd")
const Audio = preload("res://scripts/audio.gd")

const LANE_X := [4.0, 8.0]
const CAR_COUNT := 10
const MIN_SPEED := 9.0
const MAX_SPEED := 16.0
const AHEAD := 160.0   # 플레이어 앞쪽 재배치 범위
const BEHIND := 40.0   # 플레이어 뒤쪽 이 거리 넘으면 재배치
const MIN_CAR_GAP := 12.0
const WHEEL_R := 0.32

const COLORS := [
	Color(0.95, 0.35, 0.35), Color(0.35, 0.6, 0.95), Color(1.0, 0.85, 0.3),
	Color(0.95, 0.95, 0.95), Color(0.4, 0.8, 0.5), Color(0.25, 0.25, 0.3),
]

@export var player_path: NodePath

var cars: Array = []  # [{node, wheels, speed, lane, t}]
var _player: Node3D
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 424242
	_player = get_node(player_path)
	for i in CAR_COUNT:
		var lane := i % LANE_X.size()
		var car := _make_car(COLORS[i % COLORS.size()])
		add_child(car["node"])
		car["lane"] = lane
		car["speed"] = _rng.randf_range(MIN_SPEED, MAX_SPEED)
		car["t"] = _rng.randf() * TAU
		cars.append(car)
		var engine := Audio.make_3d(Audio.make_loop(Audio.ENGINE), -8.0, 45.0)
		car["node"].add_child(engine)
		car["engine"] = engine
		engine.play(_rng.randf())
		_place(car, _player.position.z + BEHIND - _rng.randf_range(0.0, AHEAD + BEHIND))


func _physics_process(delta: float) -> void:
	var pz := _player.position.z
	for car in cars:
		var node: Node3D = car["node"]
		node.position.z -= car["speed"] * delta
		car["t"] += delta
		# 차체 살짝 출렁임 + 바퀴 회전
		node.get_child(0).position.y = 0.05 * sin(car["t"] * 9.0) * 0.3
		for w in car["wheels"]:
			w.rotate_object_local(Vector3.UP, -car["speed"] * delta / WHEEL_R)
		if node.position.z > pz + BEHIND:
			_place(car, pz - AHEAD + _rng.randf_range(0.0, 30.0))
		elif node.position.z < pz - AHEAD - 40.0:
			_place(car, pz + BEHIND - 5.0)


func _place(car: Dictionary, z: float) -> void:
	var node: Node3D = car["node"]
	# 같은 차선 다른 차와 너무 가까우면 앞뒤로 밀어서 배치
	for attempt in 6:
		var ok := true
		for other in cars:
			if other == car or other["lane"] != car["lane"]:
				continue
			if absf((other["node"] as Node3D).position.z - z) < MIN_CAR_GAP:
				ok = false
				break
		if ok:
			break
		z -= MIN_CAR_GAP
	node.position = Vector3(LANE_X[car["lane"]], 0.0, z)
	car["speed"] = _rng.randf_range(MIN_SPEED, MAX_SPEED)
	if car.has("engine"):
		# 빠른 차일수록 엔진음이 높다
		(car["engine"] as AudioStreamPlayer3D).pitch_scale = 0.7 + car["speed"] / 30.0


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
	var wheels: Array = []
	for p in [Vector3(-0.9, WHEEL_R, -1.3), Vector3(0.9, WHEEL_R, -1.3), Vector3(-0.9, WHEEL_R, 1.3), Vector3(0.9, WHEEL_R, 1.3)]:
		var w := M.add(root, M.cyl(WHEEL_R, WHEEL_R, 0.25, 10), p, Color(0.15, 0.15, 0.18))
		w.rotation_degrees = Vector3(0, 0, 90)
		wheels.append(w)
	return {"node": root, "wheels": wheels}

