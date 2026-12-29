extends Node3D
## obstacle_plan 계획대로 인도 장애물을 배치하고, 은행나무를 심는다.
## 장애물은 은행나무 구간(course의 ginkgo 섹션)에만 둔다. 지도 코스면 나무는 props.json의 ginkgo 위치.

const Plan = preload("res://scripts/obstacle_plan.gd")
const LaneLogic = preload("res://scripts/lane_logic.gd")
const World = preload("res://scripts/world.gd")
const M = preload("res://scripts/mesh_util.gd")
const Obstacle = preload("res://scripts/obstacle.gd")
const FallingFruit = preload("res://scripts/falling_fruit.gd")
const ModelLoader = preload("res://scripts/model_loader.gd")
const Course = preload("res://scripts/course.gd")
const Props = preload("res://scripts/props.gd")
const Terrain = preload("res://scripts/terrain.gd")

const TREE_SPACING := 15.0
const TREE_X_CURB := 1.2
const TREE_X_WALL := -4.0
const MIN_SECTION := 40.0   # 이보다 짧은 은행나무 구간엔 장애물 없음 (횡단보도 사이 짧은 조각)
const MAP_TREE_SCALE := 1.8  # 실제 가로수 크기(약 8m)에 맞춤
const MAP_TREE_Y := 0.12
const TRUNK_RADIUS := 0.17  # 은행나무 줄기 굵기(배율 1일 때)

@export var player_path: NodePath
@export var plan_seed := 20261209

## 전체 장애물 줄(거리 순). 자동 조종이 쓴다
var plan: Array = []
## main이 주입 (없으면 직선)
var course = null
var _tree_scale := 1.0


func _ready() -> void:
	_build.call_deferred()


func _build() -> void:
	var player: Node3D = get_node(player_path)
	if course == null:
		course = Course.straight()
	plan = []
	var sections: Array = course.sections_of("ginkgo")
	for i in sections.size():
		var sec: Dictionary = sections[i]
		var length: float = sec.to - sec.from
		if course.is_map and length < MIN_SECTION:
			continue
		var m: Vector2 = Plan.margins_for(length)
		var rows: Array = Plan.generate(plan_seed + i, length, m.x, m.y) if course.is_map else Plan.generate(plan_seed, length)
		for row in rows:
			row["distance"] += sec.from
			plan.append(row)
	for row in plan:
		var d: float = row["distance"]
		for it in row["items"]:
			var off: float = course.lane_offset_at(d, it["lane"])
			var pos: Vector3 = course.position_at(d, off) + Vector3(0, course.ground_y(d, off), 0)
			if it["kind"] == "falling_fruit":
				var ff := FallingFruit.new()
				ff.setup(pos, player, d)
				add_child(ff)
			else:
				var ob := Obstacle.new()
				ob.setup(it["kind"], pos, d)
				add_child(ob)
				ob.basis = course.basis_at(d)
	if course.is_map:
		_tree_scale = MAP_TREE_SCALE
		for p in Props.load_props():
			if p.kind == "ginkgo":
				_ginkgo_tree(Terrain.on_ground(Vector3(p.x, MAP_TREE_Y, p.z)), absf(p.x * 7.0 + p.z))
	else:
		_plant_trees()
	_flush_batches()


func _plant_trees() -> void:
	var d := 8.0
	var i := 0
	while d < World.COURSE_LENGTH - 4.0:  # 어린이집 앞까지만
		var x := TREE_X_CURB if i % 2 == 0 else TREE_X_WALL
		_ginkgo_tree(Vector3(x, World.SIDEWALK_Y, -d), d)
		d += TREE_SPACING / 2.0
		i += 1


## 나무 수십 그루를 노드로 하나씩 만들면 부위마다 draw call이 생겨(그림자·보조 화면까지 곱해짐) 웹에서 무겁다.
## 같은 메시·재질끼리 위치만 모았다가 _flush_batches()에서 MultiMesh 하나로 그린다. 모양은 노드로 만들 때와 같다.
var _batches := {}  # key -> {mesh, mat, xforms: Array[Transform3D]}
var _ginkgo_parts = null  # [{mesh, mat, xf}] GinkgoTree.glb 부위 (모델 기준 변환). 없으면 []
var _mats := {}  # 색 -> 공유 재질
var _pit_mesh: Mesh = M.box(Vector3(0.9, 0.02, 0.9))
var _leaf_mesh: Mesh = M.box(Vector3(0.12, 0.01, 0.1))


func _ginkgo_tree(pos: Vector3, seed_value: float) -> void:
	Props.add_pole(self, pos, TRUNK_RADIUS * _tree_scale)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed_value * 13.0)
	var yellows := [Color(1.0, 0.82, 0.2), Color(0.98, 0.75, 0.15), Color(1.0, 0.88, 0.35)]
	var parts: Array = _load_ginkgo_parts()
	if parts.is_empty():
		_ginkgo_tree_nodes(pos, rng, yellows)
		return
	var base := Transform3D(Basis(), pos)
	# 나무 구덩이 + 모델(줄기·가지·잎)
	_batch("pit", _pit_mesh, _color_mat(Color(0.45, 0.35, 0.25)), base.translated_local(Vector3(0, 0.01, 0)))
	var rot := rng.randf() * TAU
	var sc := rng.randf_range(0.85, 1.05) * _tree_scale
	var model := base * Transform3D(Basis(Vector3.UP, rot).scaled(Vector3.ONE * sc), Vector3.ZERO)
	for i in parts.size():
		_batch("ginkgo%d" % i, parts[i].mesh, parts[i].mat, model * parts[i].xf)
	# 나무 밑에 떨어진 잎
	for k in 5:
		var lp := Vector3(rng.randf_range(-0.8, 0.8), 0.02, rng.randf_range(-0.8, 0.8))
		var c: Color = yellows[k % yellows.size()]
		_batch("leaf%d" % (k % yellows.size()), _leaf_mesh, _color_mat(c), base.translated_local(lp))


## GLB가 없을 때(기본 도형 나무): 예전처럼 노드로 만든다.
func _ginkgo_tree_nodes(pos: Vector3, rng: RandomNumberGenerator, yellows: Array) -> void:
	var tree := Node3D.new()
	tree.position = pos
	add_child(tree)
	M.add(tree, M.box(Vector3(0.9, 0.02, 0.9)), Vector3(0, 0.01, 0), Color(0.45, 0.35, 0.25))
	_placeholder_tree(tree, rng, yellows)
	for k in 5:
		var lp := Vector3(rng.randf_range(-0.8, 0.8), 0.02, rng.randf_range(-0.8, 0.8))
		M.add(tree, M.box(Vector3(0.12, 0.01, 0.1)), lp, yellows[k % yellows.size()])


func _load_ginkgo_parts() -> Array:
	if _ginkgo_parts != null:
		return _ginkgo_parts
	_ginkgo_parts = []
	var glb := ModelLoader.instance("GinkgoTree")
	if glb == null:
		return _ginkgo_parts
	for mi in glb.find_children("*", "MeshInstance3D", true, false):
		# 모델 루트 기준 변환 (트리에 넣지 않았으니 부모를 따라 곱한다)
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != glb and n is Node3D:
			xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var mesh: Mesh = _near_fade_mesh(mi.mesh)
		# 재질: 노드에 덮어쓴 것이 있으면 그것, 없으면 메시 표면 재질을 그대로 쓴다(표면이 여럿일 수 있음)
		var mat: Material = mi.material_override
		if mat is BaseMaterial3D:
			mat = _near_fade(mat)
		_ginkgo_parts.append({"mesh": mesh, "mat": mat, "xf": xf})
	glb.free()
	return _ginkgo_parts


## 카메라 바로 앞의 은행나무(잎 덩어리 높이 4~8m)가 기본 카메라(높이 5.2m)를 지나칠 때 화면을 가리지 않게
## 카메라에서 가까운 부분을 점무늬(디더)로 서서히 지운다. 반투명 정렬 문제가 없고 웹 렌더러에서도 된다.
## 그림자 그리기에는 영향이 없다(빛 기준 거리는 멀다).
const NEAR_FADE_FROM := 1.5  # 이보다 가까우면 안 보임
const NEAR_FADE_TO := 4.5    # 이보다 멀면 그대로


func _near_fade(m: BaseMaterial3D) -> BaseMaterial3D:
	var c := m.duplicate() as BaseMaterial3D
	c.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	c.distance_fade_min_distance = NEAR_FADE_FROM
	c.distance_fade_max_distance = NEAR_FADE_TO
	return c


func _near_fade_mesh(mesh: Mesh) -> Mesh:
	var copy := mesh.duplicate() as Mesh
	for i in copy.get_surface_count():
		var m := copy.surface_get_material(i)
		if m is BaseMaterial3D:
			copy.surface_set_material(i, _near_fade(m))
	return copy


func _color_mat(c: Color) -> Material:
	if not _mats.has(c):
		_mats[c] = M.mat(c)
	return _mats[c]


const BATCH_CELL := 80.0  # 묶음을 이 크기(m) 칸으로 나눠 화면 밖 칸은 통째로 안 그리게(컬링)


func _batch(part: String, mesh: Mesh, mat: Material, xf: Transform3D) -> void:
	var key := "%s_%d_%d" % [part, floori(xf.origin.x / BATCH_CELL), floori(xf.origin.z / BATCH_CELL)]
	if not _batches.has(key):
		_batches[key] = {"mesh": mesh, "mat": mat, "xforms": []}
	_batches[key].xforms.append(xf)


func _flush_batches() -> void:
	for key in _batches:
		var b: Dictionary = _batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = b.mesh
		mm.instance_count = b.xforms.size()
		for i in b.xforms.size():
			mm.set_instance_transform(i, b.xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Batch_" + key
		mmi.multimesh = mm
		mmi.material_override = b.mat
		add_child(mmi)
	_batches.clear()


func _placeholder_tree(tree: Node3D, rng: RandomNumberGenerator, yellows: Array) -> void:
	M.add(tree, M.cyl(0.11, 0.16, 2.2, 6), Vector3(0, 1.1, 0), Color(0.5, 0.38, 0.28))
	# 노란 은행잎 (low poly 덩어리 몇 개)
	for k in 4:
		var p := Vector3(rng.randf_range(-0.35, 0.35), 2.4 + k * 0.35, rng.randf_range(-0.35, 0.35))
		var leaf := M.add(tree, M.sphere(0.8 - k * 0.12, 6), p, yellows[k % yellows.size()])
		leaf.rotation.y = rng.randf() * TAU
