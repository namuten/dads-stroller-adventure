extends RefCounted
## data/props.json의 소품을 GLB 인스턴스로 배치한다 (kind → 모델 이름).
## 좌표 x, z는 Godot 월드, yaw는 +Z(앞)이 바라보는 Y 회전.

const ModelLoader = preload("res://scripts/model_loader.gd")
const MODEL := {"lamp": "StreetLamp", "tree": "StreetTree", "signal": "TrafficLight", "ginkgo": "GinkgoTree"}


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
		var node := ModelLoader.instance(MODEL.get(p.kind, ""))
		if node == null:
			continue
		node.position = Vector3(p.x, 0.0, p.z)
		node.rotation.y = p.yaw
		parent.add_child(node)
		placed.append(node)
	return placed
