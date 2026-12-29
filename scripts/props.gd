extends RefCounted
## data/props.json의 소품을 배치한다. GLB 모델(가로등·신호등 등)과 코드로 만드는 것(간판·교문·시계·골대).
## 좌표 x, z는 Godot 월드, yaw는 +Z(앞)이 바라보는 Y 회전.

const ModelLoader = preload("res://scripts/model_loader.gd")
const Terrain = preload("res://scripts/terrain.gd")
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


const LAYER_POLE := 64  # bit value of layer 7: 나무·가로등 기둥 (벽 layer와 달라 카메라는 가리지 않는다)
const POLE_RADIUS := {"lamp": 0.12, "tree": 0.2, "signal": 0.12, "street_sign": 0.12, "sign": 0.12, "gate": 0.38}


## 자유 이동용: 기둥(나무 줄기·가로등·신호등·도로명판·교문 기둥)을 못 지나가게 하는 원기둥 충돌체
static func add_pole(parent: Node3D, pos: Vector3, radius: float) -> void:
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = 3.0
	var shape := CollisionShape3D.new()
	shape.shape = cyl
	shape.position.y = 1.5
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_POLE
	body.collision_mask = 0
	body.position = pos
	body.add_child(shape)
	parent.add_child(body)


## 소품 안에서 기둥이 서 있는 x 위치들. 교문은 양쪽 기둥(가운데로는 드나들 수 있음), 벽에 붙은 간판은 기둥이 없다
static func _pole_offsets(p: Dictionary) -> Array:
	if not POLE_RADIUS.has(p.kind) or (p.kind == "sign" and not p.get("pole", false)):
		return []
	if p.kind == "gate":
		var half: float = p.get("w", 6.0) / 2.0
		return [-half, half]
	return [0.0]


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
			"label":
				node = _label(p)
			"road_mark":
				node = _road_mark(p)
			"street_sign":
				node = _street_sign(p)
			_:
				node = ModelLoader.instance(MODEL.get(p.kind, ""))
		if node == null:
			continue
		node.position = Terrain.on_ground(Vector3(p.x, 0.0, p.z))
		node.rotation.y = p.yaw
		if p.kind == "road_mark" and Terrain.active:  # 노면 글자는 경사에 맞춰 눕힌다. 격자 꺾임에 묻히지 않게 조금 띄움
			var sc := node.scale
			node.basis = Terrain.align(Basis(Vector3.UP, p.yaw), node.position, 1.5).scaled_local(sc)
			node.position.y += 0.03
		parent.add_child(node)
		for x in _pole_offsets(p):
			add_pole(parent, node.transform * Vector3(x, 0, 0), POLE_RADIUS[p.kind])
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
## 어린이보호구역 노면 표시 (바닥에 눕힌 판·글자, 진행 방향에서 읽힘). "30": 빨간 원 안 흰 30, "zone_text": "어린이 보호구역"
static func _road_mark(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var white := Color(0.95, 0.95, 0.93)
	if p.mark == "30":
		root.add_child(_disc(1.6, 0.035, white))
		root.add_child(_disc(1.35, 0.04, Color(0.85, 0.15, 0.15)))
		root.add_child(_flat_text("30", 0.06, 0.01, white))
	else:
		# 다가오는 쪽(-z)에서 먼저 "어린이", 그 너머 "보호구역"
		var a := _flat_text("어린이", 0.045, 0.008, white)
		a.position.z = -1.0
		root.add_child(a)
		var b := _flat_text("보호구역", 0.045, 0.008, white)
		b.position.z = 1.0
		root.add_child(b)
	# 좁은 차선이면 표시를 줄여 차도 밖(연석·땅)으로 나가지 않게. 기준: 차선 4m ("보호구역" 글자 폭 ~4m)
	var k := clampf((float(p.get("lane_w", 4.3)) - 0.3) / 4.0, 0.5, 1.0)
	root.scale = Vector3(k, 1.0, k)
	return root


static func _disc(r: float, h: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = 0.01
	m.radial_segments = 24
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	m.material = mat
	mi.mesh = m
	mi.position.y = h
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## 바닥에 눕힌 글자: x축 -90°로 눕히고 y축 180° — 글자 위쪽이 진행 방향(+z), 다가오는 사람이 바로 읽음
static func _flat_text(text: String, h: float, pixel: float, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = FONT
	l.font_size = 128
	l.pixel_size = pixel
	l.modulate = color
	l.outline_size = 0
	l.double_sided = false
	l.rotation = Vector3(-PI / 2, PI, 0)
	l.position.y = h
	return l


## 건물 벽 큰 글자 (아파트 동 번호 등). 길 쪽 벽 맨 위 2m 아래.
static func _label(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var l := Label3D.new()
	l.text = str(p.text)
	l.font = FONT
	l.font_size = 256
	l.pixel_size = 0.01  # 글자 높이 약 2.5m
	l.modulate = Color(0.25, 0.27, 0.3)
	l.outline_size = 0
	l.double_sided = false
	l.position = Vector3(0, float(p.get("h", 10.0)), 0)
	root.add_child(l)
	return root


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


## 도로명판 (한국 양방향용 모양): 파란 바탕·흰 테두리·흰 도로명·양 끝 흰 화살표, 회색 기둥.
## 판마다 yaw(절대 방향, 판이 그 도로와 나란함)가 있고 양면에 글자. 첫 판이 맨 위.
## 화살표는 메시로 그린다(Jua 글꼴에 ← → 글자가 없음). 모양·크기·높이는 게임 값(source "game").
const STREET_BLUE := Color(0.12, 0.31, 0.63)
const PLATE_H := 0.5
const PLATE_GAP := 0.15


static func _street_sign(p: Dictionary) -> Node3D:
	var root := Node3D.new()
	var plates: Array = p.get("plates", [])
	var base: float = p.get("h", 2.5)
	var n := plates.size()
	var top := base + n * PLATE_H + (n - 1) * PLATE_GAP
	M.add(root, M.cyl(0.05, 0.05, top + 0.15, 8), Vector3(0, (top + 0.15) / 2.0, 0), Color(0.55, 0.56, 0.58))
	var white := Color(0.96, 0.96, 0.96)
	for i in n:
		var pl: Dictionary = plates[i]
		var w: float = pl.get("w", 1.8)
		var holder := Node3D.new()
		holder.rotation.y = float(pl.get("yaw", 0.0)) - float(p.get("yaw", 0.0))
		holder.position.y = top - PLATE_H / 2.0 - i * (PLATE_H + PLATE_GAP)
		root.add_child(holder)
		var plate := Node3D.new()
		plate.position.z = 0.1  # 기둥 앞에 붙임
		holder.add_child(plate)
		M.add(plate, M.box(Vector3(w, PLATE_H, 0.05)), Vector3.ZERO, white)
		M.add(plate, M.box(Vector3(w - 0.06, PLATE_H - 0.06, 0.07)), Vector3.ZERO, STREET_BLUE)
		for sx in [-1.0, 1.0]:
			var arrow := M.add(plate, _arrow_mesh(), Vector3(sx * (w / 2.0 - 0.2), 0, 0), white)
			arrow.rotation.z = -sx * PI / 2.0  # 꼭짓점이 바깥(sx)쪽
		for side in [1.0, -1.0]:
			var l := _text(str(pl.text), 72, Vector3(0, 0, side * 0.04), white)
			l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
			if side < 0.0:
				l.rotation.y = PI
			plate.add_child(l)
	return root


static func _arrow_mesh() -> PrismMesh:
	var m := PrismMesh.new()
	m.size = Vector3(0.26, 0.2, 0.08)
	return m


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
