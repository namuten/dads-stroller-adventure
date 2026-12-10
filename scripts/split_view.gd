extends CanvasLayer
## 3분할 화면: 왼쪽(2/3) 메인 카메라 | 오른쪽 위 "앞에서" | 오른쪽 아래 지도(현재 위치).
## (예전 "차도에서" 카메라 자리를 지도로 바꿈 — 사용자 요청 2026-12-10)
## 세 SubViewport 모두 같은 3D 월드를 렌더링한다. HUD/UI(CanvasLayer 1)는 그 위에 그려진다.

const CameraFollow = preload("res://scripts/camera_follow.gd")
const Minimap = preload("res://scripts/minimap.gd")

const MAIN_RATIO := 2.0 / 3.0  # 메인 화면이 차지하는 가로 비율
const GAP := 4
## 앞에서: 플레이어 앞 4.5m, 약간 오른쪽 위에서 아빠·유모차를 바라봄
const FRONT_OFFSET := Vector3(1.0, 1.6, -4.5)

var front_cam: Camera3D
var road_cam: Camera3D  # 지도로 바꿔서 이제 null
var minimap: Control
var _target: Node3D


func setup(main_cam: Camera3D, target: Node3D, course = null, crosswalks: Array = []) -> void:
	layer = -1
	_target = target

	var bg := ColorRect.new()
	bg.color = Color(0.15, 0.12, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override("separation", GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)

	var main_vp := _viewport_box(row, MAIN_RATIO / (1.0 - MAIN_RATIO), "", true)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.0
	column.add_theme_constant_override("separation", GAP)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(column)
	var front_vp := _viewport_box(column, 1.0, "앞에서", false)
	var map_box := Control.new()
	map_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(map_box)
	minimap = Minimap.new()
	minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_box.add_child(minimap)
	minimap.setup(course if course != null else target.course, target, crosswalks)

	main_cam.reparent(main_vp)
	main_cam.current = true
	front_cam = _make_cam(front_vp, target, FRONT_OFFSET, false, 55.0)


func _process(_delta: float) -> void:
	if road_cam == null or _target == null:
		return
	road_cam.offset.x = road_side(_target.course.cross_at(_target.s))


## 차도 카메라의 옆 위치: 차도 중앙, 차도가 없으면 차도 쪽 레인 바깥
static func road_side(cross: Dictionary) -> float:
	var road = cross.get("road")
	if road != null:
		return (road[0] + road[1]) / 2.0
	var lanes: Array = cross.lanes
	return lanes[3] + (2.5 if lanes[3] >= lanes[0] else -2.5)


func _viewport_box(parent: Control, ratio: float, caption: String, listener: bool) -> SubViewport:
	var box := Control.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = ratio
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)

	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(container)

	var vp := SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_2X
	# 3D 소리는 메인 화면 카메라 기준으로만 듣는다
	vp.audio_listener_enable_3d = listener
	container.add_child(vp)

	if caption != "":
		var label := Label.new()
		label.text = caption
		label.position = Vector2(12, 8)
		label.add_theme_font_size_override("font_size", 18)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		label.add_theme_constant_override("outline_size", 5)
		box.add_child(label)
	return vp


func _make_cam(vp: SubViewport, target: Node3D, cam_offset: Vector3, fixed_x: bool, fov_deg: float) -> Camera3D:
	var cam := CameraFollow.new()
	cam.target_path = target.get_path()
	cam.offset = cam_offset
	cam.look_at_player = true
	cam.absolute_x = fixed_x
	cam.fov = fov_deg
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	vp.add_child(cam)
	cam.current = true
	return cam
