extends Area3D
## 인도 위 고정 장애물: pot(화분) / sign(공사 안내 표지판) / pedestrian(보행자) / fruit_pile(바닥 은행 열매).
## 플레이어(layer 1)만 감지. 부딪히면 player.take_hit() 후 비활성화.

const M = preload("res://scripts/mesh_util.gd")
const ModelLoader = preload("res://scripts/model_loader.gd")
const FONT := preload("res://assets/fonts/Jua-Regular.ttf")  # 웹에는 시스템 한글 글꼴이 없음

const LAYER_OBSTACLE := 8  # layer 4
const LAYER_PLAYER := 1

var kind := "pot"
var active := true

var _visual := Node3D.new()
var _t := 0.0
var _phase := 0.0


func setup(p_kind: String, pos: Vector3, phase := 0.0) -> void:
	kind = p_kind
	position = pos
	_phase = phase


func _ready() -> void:
	collision_layer = LAYER_OBSTACLE
	collision_mask = LAYER_PLAYER
	monitorable = false
	add_child(_visual)
	var size := _build_visual()
	M.merge(_visual)  # 부품을 한 메시로 (draw call 줄이기)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = Vector3(0, size.y / 2.0, 0)
	add_child(shape)
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	_t += delta
	if kind == "pedestrian" and active:
		_visual.rotation.z = sin(_t * 2.0 + _phase) * 0.06
		_visual.position.y = absf(sin(_t * 2.0 + _phase)) * 0.03


func _on_body_entered(body: Node3D) -> void:
	if not active or not body.has_method("take_hit"):
		return
	if body.take_hit(kind):
		active = false
		_react()


func _react() -> void:
	# 부딪힌 장애물은 옆으로 쓰러지듯 기울고 반투명해진다
	var tw := create_tween()
	tw.tween_property(_visual, "rotation:z", -1.2 if kind != "fruit_pile" else 0.0, 0.25)
	tw.parallel().tween_property(_visual, "scale", Vector3(0.8, 0.5 if kind == "fruit_pile" else 0.8, 0.8), 0.25)


## 임시 모델을 만들고 충돌 박스 크기를 돌려준다.
func _build_visual() -> Vector3:
	match kind:
		"pot":
			M.add(_visual, M.cyl(0.32, 0.22, 0.5), Vector3(0, 0.25, 0), Color(0.8, 0.45, 0.3))
			M.add(_visual, M.sphere(0.34), Vector3(0, 0.65, 0), Color(0.35, 0.7, 0.35))
			M.add(_visual, M.sphere(0.1), Vector3(0.12, 0.92, 0.1), Color(1.0, 0.5, 0.6))
			return Vector3(0.7, 0.9, 0.7)
		"sign":
			var orange := Color(1.0, 0.55, 0.1)
			for z in [-0.18, 0.18]:
				var leg := M.add(_visual, M.box(Vector3(0.9, 1.0, 0.05)), Vector3(0, 0.5, z), orange)
				leg.rotation_degrees.x = 12.0 if z > 0 else -12.0
			M.add(_visual, M.box(Vector3(0.92, 0.12, 0.06)), Vector3(0, 0.75, 0.2), Color(1, 1, 1))
			M.add(_visual, M.box(Vector3(0.92, 0.12, 0.06)), Vector3(0, 0.45, 0.25), Color(1, 1, 1))
			var label := Label3D.new()
			label.text = "공사중"
			label.font = FONT
			label.font_size = 48
			label.outline_size = 8
			label.position = Vector3(0, 1.25, 0.2)
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.modulate = Color(1, 0.9, 0.2)
			_visual.add_child(label)
			return Vector3(0.9, 1.0, 0.5)
		"pedestrian":
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(position)
			var shirt := Color.from_hsv(rng.randf(), 0.45, 0.9)
			for x in [-0.1, 0.1]:
				M.add(_visual, M.capsule(0.08, 0.75), Vector3(x, 0.38, 0), Color(0.3, 0.3, 0.4))
			M.add(_visual, M.capsule(0.22, 0.7), Vector3(0, 1.05, 0), shirt)
			M.add(_visual, M.sphere(0.17), Vector3(0, 1.57, 0), Color(1.0, 0.85, 0.72))
			M.add(_visual, M.sphere(0.18), Vector3(0, 1.65, 0.03), Color(0.25, 0.18, 0.12))
			# 휴대폰 보는 팔
			M.add(_visual, M.box(Vector3(0.08, 0.12, 0.02)), Vector3(0.05, 1.2, 0.3), Color(0.1, 0.1, 0.1))
			return Vector3(0.6, 1.7, 0.5)
		"fruit_pile":
			_add_fruit_cluster(_visual, 9, 0.32)
			return Vector3(0.8, 0.3, 0.8)
	return Vector3(0.6, 0.6, 0.6)


static func _add_fruit_cluster(parent: Node3D, count: int, spread: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = count * 7919 + int(spread * 100)
	# 눈에 잘 띄도록 짓눌린 열매 얼룩을 바닥에 깐다
	var splat := M.add(parent, M.cyl(spread + 0.15, spread + 0.15, 0.01, 10), Vector3(0, 0.01, 0), Color(0.55, 0.4, 0.1))
	splat.scale = Vector3(1, 1, 0.8)
	for i in count:
		var p := Vector3(rng.randf_range(-spread, spread), 0.0, rng.randf_range(-spread, spread))
		add_fruit(parent, p, rng)


## 은행 열매 한 알 (GinkgoFruit.glb, 없으면 구).
static func add_fruit(parent: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> Node3D:
	var glb := ModelLoader.instance("GinkgoFruit")
	if glb:
		glb.position = pos
		glb.rotation = Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))
		glb.scale = Vector3.ONE * rng.randf_range(0.9, 1.2)
		parent.add_child(glb)
		return glb
	var f := M.add(parent, M.sphere(0.12, 6), pos + Vector3(0, 0.09, 0), Color(0.95, 0.75, 0.2).lerp(Color(0.85, 0.55, 0.15), rng.randf()))
	f.scale = Vector3(1, 0.8, 1)
	return f
