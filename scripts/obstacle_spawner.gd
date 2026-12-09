extends Node3D
## obstacle_plan 계획대로 인도 장애물을 배치하고, 인도 양쪽에 은행나무를 심는다.

const Plan = preload("res://scripts/obstacle_plan.gd")
const LaneLogic = preload("res://scripts/lane_logic.gd")
const World = preload("res://scripts/world.gd")
const M = preload("res://scripts/mesh_util.gd")
const Obstacle = preload("res://scripts/obstacle.gd")
const FallingFruit = preload("res://scripts/falling_fruit.gd")
const ModelLoader = preload("res://scripts/model_loader.gd")

const TREE_SPACING := 15.0
const TREE_X_CURB := 1.2
const TREE_X_WALL := -4.0

@export var player_path: NodePath
@export var plan_seed := 20261209

var plan: Array = []


func _ready() -> void:
	var player: Node3D = get_node(player_path)
	plan = Plan.generate(plan_seed, World.COURSE_LENGTH)
	for row in plan:
		for it in row["items"]:
			var pos := Vector3(LaneLogic.lane_to_x(it["lane"]), World.SIDEWALK_Y, -row["distance"])
			if it["kind"] == "falling_fruit":
				var ff := FallingFruit.new()
				ff.setup(pos, player)
				add_child(ff)
			else:
				var ob := Obstacle.new()
				ob.setup(it["kind"], pos, row["distance"])
				add_child(ob)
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
		glb.scale = Vector3.ONE * rng.randf_range(0.85, 1.05)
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
