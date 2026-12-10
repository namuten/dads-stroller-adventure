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

const TREE_SPACING := 15.0
const TREE_X_CURB := 1.2
const TREE_X_WALL := -4.0
const MIN_SECTION := 40.0   # 이보다 짧은 은행나무 구간엔 장애물 없음 (횡단보도 사이 짧은 조각)
const MAP_TREE_SCALE := 1.8  # 실제 가로수 크기(약 8m)에 맞춤
const MAP_TREE_Y := 0.12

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
				_ginkgo_tree(Vector3(p.x, MAP_TREE_Y, p.z), absf(p.x * 7.0 + p.z))
	else:
		_plant_trees()


func _plant_trees() -> void:
	var d := 8.0
	var i := 0
	while d < World.COURSE_LENGTH - 4.0:  # 어린이집 앞까지만
		var x := TREE_X_CURB if i % 2 == 0 else TREE_X_WALL
		_ginkgo_tree(Vector3(x, World.SIDEWALK_Y, -d), d)
		d += TREE_SPACING / 2.0
		i += 1


func _ginkgo_tree(pos: Vector3, seed_value: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed_value * 13.0)
	var tree := Node3D.new()
	tree.position = pos
	add_child(tree)
	# 나무 구덩이 + 줄기
	M.add(tree, M.box(Vector3(0.9, 0.02, 0.9)), Vector3(0, 0.01, 0), Color(0.45, 0.35, 0.25))
	var yellows := [Color(1.0, 0.82, 0.2), Color(0.98, 0.75, 0.15), Color(1.0, 0.88, 0.35)]
	var glb := ModelLoader.instance("GinkgoTree")
	if glb:
		glb.rotation.y = rng.randf() * TAU
		glb.scale = Vector3.ONE * rng.randf_range(0.85, 1.05) * _tree_scale
		tree.add_child(glb)
	else:
		_placeholder_tree(tree, rng, yellows)
	# 나무 밑에 떨어진 잎
	for k in 5:
		var lp := Vector3(rng.randf_range(-0.8, 0.8), 0.02, rng.randf_range(-0.8, 0.8))
		M.add(tree, M.box(Vector3(0.12, 0.01, 0.1)), lp, yellows[k % yellows.size()])


func _placeholder_tree(tree: Node3D, rng: RandomNumberGenerator, yellows: Array) -> void:
	M.add(tree, M.cyl(0.11, 0.16, 2.2, 6), Vector3(0, 1.1, 0), Color(0.5, 0.38, 0.28))
	# 노란 은행잎 (low poly 덩어리 몇 개)
	for k in 4:
		var p := Vector3(rng.randf_range(-0.35, 0.35), 2.4 + k * 0.35, rng.randf_range(-0.35, 0.35))
		var leaf := M.add(tree, M.sphere(0.8 - k * 0.12, 6), p, yellows[k % yellows.size()])
		leaf.rotation.y = rng.randf() * TAU
