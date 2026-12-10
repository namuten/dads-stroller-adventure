extends RefCounted
## data/props.json의 소품을 배치한다. GLB 모델(가로등·신호등 등)과 코드로 만드는 것(간판·교문·시계·골대).
## 좌표 x, z는 Godot 월드, yaw는 +Z(앞)이 바라보는 Y 회전.

const ModelLoader = preload("res://scripts/model_loader.gd")
const M = preload("res://scripts/mesh_util.gd")
const FONT := preload("res://assets/fonts/Jua-Regular.ttf")
const MODEL := {"lamp": "StreetLamp", "tree": "StreetTree", "signal": "TrafficLight", "ginkgo": "GinkgoTree"}
## 간판 바탕색 (업종별)
const SIGN_COLORS := {
	"mart": Color(0.15, 0.55, 0.35), "food": Color(0.75, 0.25, 0.2), "beauty": Color(0.55, 0.3, 0.6),
	"church": Color(0.25, 0.3, 0.55), "public": Color(0.8, 0.2, 0.15), "health": Color(0.2, 0.55, 0.5),
	"school": Color(0.15, 0.4, 0.3), "etc": Color(0.3, 0.35, 0.4),
}


static func load_props(path := "res://data/props.json") -> Array:
	if not FileAccess.file_exists(path):
		return []
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if typeof(data) == TYPE_ARRAY else []


static func place(parent: Node3D, props: Array, kinds: Array) -> Array:
	var placed: Array = []
	for p in props:
		if not p.kind in kinds:
			continue
		var node: Node3D
		match p.kind:
			"sign":
				node = _sign(p)
			"gate":
				node = _gate(p)
			"clock":
				node = _clock(p)
			"goal":
				node = _goal()
			_:
				node = ModelLoader.instance(MODEL.get(p.kind, ""))
		if node == null:
			continue
		node.position = Vector3(p.x, 0.0, p.z)
		node.rotation.y = p.yaw
		parent.add_child(node)
		placed.append(node)
	return placed


static func _text(text: String, size: int, pos: Vector3, color := Color.WHITE) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = FONT
	l.font_size = size
	l.pixel_size = 0.004
	l.outline_size = 0
	l.modulate = color
	l.position = pos
	l.double_sided = false
	return l


## 가게 간판: 벽에 붙은 판(+Z가 길 쪽) 또는 기둥 간판
static func _sign(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var w: float = p.get("w", 2.5)
	var h: float = p.get("h", 3.2)
	var color: Color = SIGN_COLORS.get(p.get("cat", "etc"), SIGN_COLORS.etc)
	var board_h := 0.8 if p.get("cat") != "school" else 1.4
	if p.get("pole", false):
		M.add(root, M.cyl(0.06, 0.06, h, 6), Vector3(0, h / 2.0, 0), Color(0.4, 0.4, 0.42))
	M.add(root, M.box(Vector3(w, board_h, 0.12)), Vector3(0, h, 0), color)
	var size := 110 if p.get("cat") != "school" else 190
	root.add_child(_text(p.text, size, Vector3(0, h, 0.07)))
	if p.get("pole", false):  # 뒤에서도 보이게
		var back := _text(p.text, size, Vector3(0, h, -0.07))
		back.rotation.y = PI
		root.add_child(back)
	return root


## 교문: 기둥 2개 + 위 가로판에 교명
static func _gate(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var w: float = p.get("w", 6.0)
	var pillar := Color(0.8, 0.76, 0.7)
	for x in [-w / 2.0, w / 2.0]:
		M.add(root, M.box(Vector3(0.6, 2.6, 0.6)), Vector3(x, 1.3, 0), pillar)
	M.add(root, M.box(Vector3(w + 0.6, 0.7, 0.3)), Vector3(0, 2.95, 0), SIGN_COLORS.school)
	root.add_child(_text(p.get("text", ""), 120, Vector3(0, 2.95, 0.17)))
	return root


## 학교 벽시계
static func _clock(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var h: float = p.get("h", 10.0)
	var face := M.add(root, M.cyl(0.7, 0.7, 0.1, 20), Vector3(0, h, 0.05), Color(0.97, 0.97, 0.95))
	face.rotation_degrees.x = 90
	var hour := M.add(root, M.box(Vector3(0.08, 0.4, 0.04)), Vector3(0, h + 0.18, 0.12), Color(0.1, 0.1, 0.1))
	var minute := M.add(root, M.box(Vector3(0.05, 0.55, 0.04)), Vector3(0.2, h + 0.12, 0.13), Color(0.1, 0.1, 0.1))
	minute.rotation_degrees.z = -60
	hour.rotation_degrees.z = 0
	return root


## 축구 골대 (흰 틀 + 그물 느낌의 반투명 판)
static func _goal() -> Node3D:
	var root := Node3D.new()
	var white := Color(0.95, 0.95, 0.95)
	for x in [-3.6, 3.6]:
		M.add(root, M.cyl(0.06, 0.06, 2.4, 6), Vector3(x, 1.2, 0), white)
	var bar := M.add(root, M.cyl(0.06, 0.06, 7.3, 6), Vector3(0, 2.4, 0), white)
	bar.rotation_degrees.z = 90
	var net := M.add(root, M.box(Vector3(7.2, 2.3, 0.02)), Vector3(0, 1.15, -1.2), Color(1, 1, 1))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, 0.25)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	net.material_override = mat
	return root
