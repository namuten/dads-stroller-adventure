extends Area3D
## 은행나무에서 떨어지는 은행 열매.
## 대기(그림자만) → 플레이어가 TRIGGER_AHEAD 앞에 오면 낙하 → 착지 후 바닥 장애물로 LINGER 동안 남음 → 사라짐.

const M = preload("res://scripts/mesh_util.gd")
const Obstacle = preload("res://scripts/obstacle.gd")
const Audio = preload("res://scripts/audio.gd")

const TRIGGER_AHEAD := 22.0
const DROP_HEIGHT := 4.5
const GRAVITY := 9.8
const LINGER := 10.0
const HIT_HEIGHT := 1.4  # 이 높이 아래로 내려오면 충돌 판정 시작

enum Phase { WAITING, FALLING, LANDED, GONE }

var kind := "falling_fruit"
var active := true
var player: Node3D
var phase: Phase = Phase.WAITING

var _distance := 0.0
var _fall_v := 0.0
var _linger_t := 0.0
var _fruit: Node3D
var _shadow: MeshInstance3D
var _shadow_mat: StandardMaterial3D
var _pile := Node3D.new()


## distance: 출발점부터 길을 따라 잰 거리 (생략하면 직선 코스의 −z)
func setup(pos: Vector3, p_player: Node3D, distance := -1.0) -> void:
	position = pos
	_distance = distance if distance >= 0.0 else -pos.z
	player = p_player


func _ready() -> void:
	collision_layer = Obstacle.LAYER_OBSTACLE
	collision_mask = Obstacle.LAYER_PLAYER
	monitorable = false
	monitoring = false

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.7, 0.6, 0.7)
	shape.shape = box
	shape.position = Vector3(0, 0.3, 0)
	add_child(shape)

	# 바닥 그림자 경고
	_shadow = MeshInstance3D.new()
	_shadow.mesh = M.cyl(0.35, 0.35, 0.01, 12)
	_shadow_mat = StandardMaterial3D.new()
	_shadow_mat.albedo_color = Color(0, 0, 0, 0.0)
	_shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_shadow.material_override = _shadow_mat
	_shadow.position.y = 0.02
	add_child(_shadow)

	# 떨어지는 열매 (나뭇잎 위에 숨어 있음)
	_fruit = Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_distance * 10.0)
	for p in [Vector3(-0.1, -0.09, 0), Vector3(0.1, -0.04, 0.05), Vector3(0.02, -0.13, -0.1)]:
		Obstacle.add_fruit(_fruit, p, rng)
	_fruit.position.y = DROP_HEIGHT
	_fruit.visible = false
	add_child(_fruit)

	_pile.visible = false
	add_child(_pile)
	Obstacle._add_fruit_cluster(_pile, 6, 0.3)
	M.merge(_fruit)  # 열매 부품을 한 메시로 (draw call 줄이기)
	M.merge(_pile)

	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	match phase:
		Phase.WAITING:
			if player == null:
				return
			var ahead: float = _distance - player.distance_travelled()
			# 다가올수록 그림자가 진해짐 (경고)
			_shadow_mat.albedo_color.a = clampf(1.0 - (ahead - TRIGGER_AHEAD) / 25.0, 0.0, 1.0) * 0.25
			if ahead <= TRIGGER_AHEAD:
				phase = Phase.FALLING
				_fruit.visible = true
		Phase.FALLING:
			_fall_v += GRAVITY * delta
			_fruit.position.y = maxf(0.1, _fruit.position.y - _fall_v * delta)
			_fruit.rotation.x += delta * 6.0
			_shadow_mat.albedo_color.a = lerpf(0.25, 0.5, 1.0 - _fruit.position.y / DROP_HEIGHT)
			if _fruit.position.y <= HIT_HEIGHT and not monitoring:
				monitoring = true
			if _fruit.position.y <= 0.1:
				_land()
		Phase.LANDED:
			_linger_t += delta
			if _linger_t >= LINGER:
				_disappear()


func _land() -> void:
	phase = Phase.LANDED
	_fruit.visible = false
	_pile.visible = true
	_shadow.visible = false
	var plop := Audio.make_3d(Audio.STREAMS["plop"], 2.0, 30.0)
	add_child(plop)
	plop.play()


func _disappear() -> void:
	phase = Phase.GONE
	active = false
	set_deferred("monitoring", false)
	var tw := create_tween()
	tw.tween_property(_pile, "scale", Vector3(0.01, 0.01, 0.01), 0.4)


func _on_body_entered(body: Node3D) -> void:
	if not active or not body.has_method("take_hit"):
		return
	if body.take_hit(kind):
		active = false
		_pile.scale = Vector3(1.2, 0.4, 1.2)  # 밟혀서 납작
		_fruit.visible = false
		_pile.visible = true
		_shadow.visible = false
