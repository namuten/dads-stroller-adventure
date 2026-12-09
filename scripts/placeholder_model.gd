extends Node3D
## 아빠 + 유모차 + 딸 모델. Blender GLB(Dad/Stroller/Daughter)가 있으면 그것을 쓰고,
## 없으면 기본 도형 임시 모델을 만든다.
## 원점 = 플레이어 발밑. 진행 방향 = -Z (유모차가 앞, 아빠가 뒤).

const ModelLoader = preload("res://scripts/model_loader.gd")

const SKIN := Color(1.0, 0.85, 0.72)
const DAD_POS := Vector3(0, 0, 0.55)
const DAUGHTER_SEAT := Vector3(0, 0.72, -0.95)
const WHEEL_CIRCUMFERENCE := 0.94  # 2π × 0.15m: Roll 1회 = 0.94m
const WALK_SPEED_DIVISOR := 3.0    # Walk 재생 속도 = 이동 속도 / 3 (최대 3.5배)

var using_glb := false

var _walk: AnimationPlayer
var _roll: AnimationPlayer


func _ready() -> void:
	if _load_glb():
		return
	_build_stroller()
	_build_daughter()
	_build_dad()


## 이동 속도(m/s)에 맞춰 걷기/바퀴 애니메이션 속도 조절. 0이면 멈춤.
func set_move_speed(speed: float) -> void:
	if _walk:
		_walk.speed_scale = clampf(speed / WALK_SPEED_DIVISOR, 0.0, 3.5)
	if _roll:
		_roll.speed_scale = speed / WHEEL_CIRCUMFERENCE


func _load_glb() -> bool:
	var dad := ModelLoader.instance("Dad")
	var stroller := ModelLoader.instance("Stroller")
	var daughter := ModelLoader.instance("Daughter")
	if dad == null or stroller == null or daughter == null:
		for n in [dad, stroller, daughter]:
			if n:
				n.free()
		return false
	dad.position = DAD_POS
	daughter.position = DAUGHTER_SEAT
	for n in [stroller, daughter, dad]:
		add_child(n)
	_walk = ModelLoader.play_loop(dad)
	_roll = ModelLoader.play_loop(stroller)
	ModelLoader.play_loop(daughter)
	using_glb = true
	return true


func _build_stroller() -> void:
	var body := Color(1.0, 0.62, 0.72)
	var dark := Color(0.2, 0.2, 0.25)
	# 바구니
	_add(_box_mesh(Vector3(0.6, 0.45, 0.8)), Vector3(0, 0.6, -0.9), body)
	# 차양
	var hood := _add(_sphere_mesh(0.42, 0.5), Vector3(0, 0.85, -0.65), body.darkened(0.15))
	hood.rotation_degrees = Vector3(-30, 0, 0)
	# 바퀴 4개
	for p in [Vector3(-0.32, 0.15, -1.2), Vector3(0.32, 0.15, -1.2), Vector3(-0.32, 0.15, -0.6), Vector3(0.32, 0.15, -0.6)]:
		var w := _add(_cyl_mesh(0.15, 0.08), p, dark)
		w.rotation_degrees = Vector3(0, 0, 90)
	# 손잡이 기둥 + 가로대
	for x in [-0.25, 0.25]:
		var pole := _add(_cyl_mesh(0.025, 0.82), Vector3(x, 1.02, -0.16), dark)
		pole.rotation_degrees = Vector3(56, 0, 0)
	var bar := _add(_cyl_mesh(0.03, 0.6), Vector3(0, 1.25, 0.18), dark)
	bar.rotation_degrees = Vector3(0, 0, 90)


func _build_daughter() -> void:
	_add(_sphere_mesh(0.16, 0.32), Vector3(0, 0.98, -0.95), SKIN)
	# 노란 모자
	_add(_sphere_mesh(0.17, 0.17), Vector3(0, 1.06, -0.95), Color(1.0, 0.85, 0.2))


func _build_dad() -> void:
	var shirt := Color(0.35, 0.55, 0.9)
	var pants := Color(0.25, 0.27, 0.35)
	# 다리
	for x in [-0.13, 0.13]:
		_add(_capsule_mesh(0.1, 0.8), Vector3(x, 0.4, 0.55), pants)
	# 몸통
	_add(_capsule_mesh(0.25, 0.8), Vector3(0, 1.15, 0.55), shirt)
	# 머리
	_add(_sphere_mesh(0.2, 0.4), Vector3(0, 1.75, 0.55), SKIN)
	_add(_sphere_mesh(0.21, 0.2), Vector3(0, 1.84, 0.57), Color(0.2, 0.15, 0.1))
	# 팔 (손잡이 쪽으로 뻗음)
	for x in [-0.28, 0.28]:
		var arm := _add(_capsule_mesh(0.07, 0.55), Vector3(x, 1.28, 0.38), shirt)
		arm.rotation_degrees = Vector3(70, 0, 0)


# ---------- helpers ----------

func _add(mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.8
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi


func _box_mesh(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _sphere_mesh(radius: float, height: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = height
	s.radial_segments = 12
	s.rings = 6
	if height < radius * 2.0:
		s.is_hemisphere = true
	return s


func _cyl_mesh(radius: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = 10
	return c


func _capsule_mesh(radius: float, height: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = radius
	c.height = height
	c.radial_segments = 10
	c.rings = 4
	return c
