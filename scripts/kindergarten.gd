extends Node3D
## 코스 끝 어린이집. Kindergarten.glb가 있으면 사용, 없으면 기본 도형 임시 모델.
## 간판 글자는 한글 폰트 때문에 GLB 대신 Label3D로 붙인다.
## 원점 = 도착선(z=-COURSE_LENGTH) 위 인도 중심. 건물은 원점보다 앞(-Z)에 있다.

const M = preload("res://scripts/mesh_util.gd")
const Fx = preload("res://scripts/fx.gd")
const World = preload("res://scripts/world.gd")
const ModelLoader = preload("res://scripts/model_loader.gd")
const FONT := preload("res://assets/fonts/Jua-Regular.ttf")  # 웹에는 시스템 한글 글꼴이 없음

const SIDEWALK_CENTER_X := (World.SIDEWALK_MIN_X + World.SIDEWALK_MAX_X) / 2.0


## main이 주입 (없으면 직선 코스 끝)
var course = null


func _ready() -> void:
	position = Vector3(SIDEWALK_CENTER_X, World.SIDEWALK_Y, -World.COURSE_LENGTH)
	_place_on_course.call_deferred()
	var glb := ModelLoader.instance("Kindergarten")
	if glb:
		add_child(glb)
		_add_sign(-1.6 + 0.12)
		return
	_build_gate()
	_build_building()


## 지도 코스: 도착점(코스 끝)에 문을 두고, 걸어온 쪽을 바라보게 한다. 건물은 그 뒤(실제 건물 쪽)
func _place_on_course() -> void:
	if course == null or not course.is_map:
		return
	var f: Vector3 = course.forward_at(course.length)
	position = course.position_at(course.length)
	rotation.y = atan2(-f.x, -f.z)
	# 자유 이동: 건물을 뚫고 지나가지 못하게
	for mi in find_children("*", "MeshInstance3D", true, false):
		World._add_colliders(mi)


func celebrate() -> void:
	Fx.confetti(self, Vector3(0, 4.5, -1.0), 7.0)


func _build_gate() -> void:
	var z := -1.6
	var colors := [Color(1.0, 0.45, 0.5), Color(0.4, 0.7, 1.0)]
	for i in 2:
		var x := -2.8 if i == 0 else 2.8
		M.add(self, M.cyl(0.15, 0.15, 3.0, 8), Vector3(x, 1.5, z), colors[i])
		M.add(self, M.sphere(0.25), Vector3(x, 3.1, z), Color(1.0, 0.85, 0.2))
	M.add(self, M.box(Vector3(6.0, 0.7, 0.2)), Vector3(0, 3.0, z), Color(1.0, 0.95, 0.85))
	_add_sign(z + 0.12)


func _add_sign(z: float) -> void:
	var sign := Label3D.new()
	sign.text = "다솔어린이집"
	sign.font = FONT
	sign.font_size = 96
	sign.outline_size = 10
	sign.modulate = Color(1.0, 0.5, 0.2)
	sign.position = Vector3(0, 3.0, z)
	add_child(sign)


func _build_building() -> void:
	var z := -10.0
	var walls := Color(1.0, 0.9, 0.55)
	M.add(self, M.box(Vector3(9.0, 4.0, 7.0)), Vector3(-1.5, 2.0, z), walls)
	# 지붕 (프리즘)
	var roof := PrismMesh.new()
	roof.size = Vector3(10.0, 2.2, 7.6)
	M.add(self, roof, Vector3(-1.5, 5.1, z), Color(0.95, 0.35, 0.3))
	# 문
	M.add(self, M.box(Vector3(1.6, 2.4, 0.1)), Vector3(-1.5, 1.2, z + 3.52), Color(0.55, 0.35, 0.2))
	# 창문 (알록달록)
	var window_colors := [Color(0.5, 0.8, 1.0), Color(0.6, 0.95, 0.7), Color(1.0, 0.7, 0.8), Color(0.8, 0.7, 1.0)]
	var xs := [-4.8, -3.3, 0.3, 1.8]
	for i in xs.size():
		M.add(self, M.box(Vector3(1.0, 1.0, 0.1)), Vector3(xs[i], 2.4, z + 3.52), window_colors[i])
	# 해님 장식
	M.add(self, M.sphere(0.55, 10), Vector3(-1.5, 5.1, z + 3.85), Color(1.0, 0.75, 0.15))
	# 앞마당 미끄럼틀
	M.add(self, M.box(Vector3(0.8, 1.6, 0.8)), Vector3(1.8, 0.8, -4.5), Color(0.4, 0.7, 1.0))
	var slide := M.add(self, M.box(Vector3(0.6, 0.1, 2.2)), Vector3(1.8, 0.85, -3.3), Color(1.0, 0.45, 0.5))
	slide.rotation_degrees.x = -40.0

