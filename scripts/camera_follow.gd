extends Camera3D
## 플레이어 추적 카메라. 메인 화면은 C 키로 시점 프리셋을 바꾼다(부드럽게 전환).
## 분할 화면의 보조 카메라(앞에서 / 차도에서)도 같은 스크립트를 쓴다.
## 대상이 course를 가진 플레이어면 길을 따라간다: offset.z = 길 위 뒤쪽 거리, offset.x = 진행 방향 오른쪽.

## 메인 화면 시점 프리셋
const PRESETS := [
	{"name": "기본", "offset": Vector3(0.0, 5.2, 5.8), "look_ahead": 4.0, "look_at_player": false, "absolute_x": false},
	{"name": "탑뷰", "offset": Vector3(0.0, 12.0, 2.5), "look_ahead": 5.0, "look_at_player": false, "absolute_x": false},
	{"name": "근접", "offset": Vector3(0.0, 2.3, 3.0), "look_ahead": 8.0, "look_at_player": false, "absolute_x": false},
	{"name": "측면", "offset": Vector3(-4.2, 2.6, 2.5), "look_ahead": 0.0, "look_at_player": true, "absolute_x": true},
]

@export var target_path: NodePath
## 플레이어 기준 위치 (absolute_x면 x는 길 중심선 기준 오프셋)
@export var offset := Vector3(0.0, 5.2, 5.8)
@export var look_ahead := 4.0
@export var side_smoothing := 5.0
## true: 플레이어를 바라봄 / false: 플레이어 앞쪽 길을 바라봄
@export var look_at_player := false
## true: 옆 위치를 고정 (차도 카메라처럼 레인 이동을 따라가지 않음)
@export var absolute_x := false
@export var transition_speed := 4.0

var preset_index := 0

var _target: Node3D
var _cur_offset := Vector3.ZERO
var _shake := 0.0
var _rng := RandomNumberGenerator.new()
var _side := 0.0
var _height := 0.0
var _look_point := Vector3.ZERO
var _yaw := 0.0
const LAYER_WALL := 4
const FRONT_TURNS := [0.0, 0.7, -0.7, 1.4, -1.4, 2.2, -2.2]


func _ready() -> void:
	_target = get_node(target_path)
	# 깊이 정밀도: 가까운 면을 너무 가깝게 두면 먼 바닥 면들이 깜빡인다(z-fighting)
	near = 0.2
	far = 600.0
	snap()


## 보간 없이 지금 있어야 할 자리로 (코스를 바꾼 직후 등)
func snap() -> void:
	_cur_offset = offset
	if _is_free():
		_yaw = _target.heading
		global_position = _free_cam_pos()
		_look_point = _free_look_point()
		look_at(_look_point, Vector3.UP)
		return
	_side = _desired_side()
	_height = _target.global_position.y + offset.y
	global_position = _cam_pos()
	_look_point = _desired_look_point()
	look_at(_look_point, Vector3.UP)


## 다음 프리셋으로 전환하고 이름을 돌려준다.
func cycle_preset() -> String:
	return apply_preset(preset_index + 1)


func apply_preset(index: int) -> String:
	preset_index = index % PRESETS.size()
	var p: Dictionary = PRESETS[preset_index]
	offset = p["offset"]
	look_ahead = p["look_ahead"]
	look_at_player = p["look_at_player"]
	absolute_x = p["absolute_x"]
	return p["name"]


func _physics_process(delta: float) -> void:
	var t := clampf(transition_speed * delta, 0.0, 1.0)
	var k := clampf(side_smoothing * delta, 0.0, 1.0)
	_cur_offset = _cur_offset.lerp(offset, t)
	if _is_free():
		_yaw = lerp_angle(_yaw, _target.heading, k)
		var to := _free_cam_pos()
		# 벽에 걸려 당겨질 때는 바로, 풀릴 때는 천천히
		var near_wall := to.distance_squared_to(_target.global_position) < global_position.distance_squared_to(_target.global_position)
		global_position = to if near_wall else global_position.lerp(to, clampf(14.0 * delta, 0.0, 1.0))
		_look_point = _look_point.lerp(_free_look_point(), clampf(14.0 * delta, 0.0, 1.0))
		look_at(_look_point, Vector3.UP)
		_apply_shake(delta)
		return
	_side = lerpf(_side, _desired_side(), k)
	_height = lerpf(_height, _target.global_position.y + _cur_offset.y, k)
	global_position = _cam_pos()  # 길 방향으로는 바로 따라가야 흔들리지 않음
	_look_point = _look_point.lerp(_desired_look_point(), clampf(8.0 * delta, 0.0, 1.0))
	look_at(_look_point, Vector3.UP)
	_apply_shake(delta)


func _apply_shake(delta: float) -> void:
	if _shake > 0.0:
		_shake = maxf(0.0, _shake - delta * 2.5)
		h_offset = _rng.randf_range(-1.0, 1.0) * _shake * 0.3
		v_offset = _rng.randf_range(-1.0, 1.0) * _shake * 0.3
	else:
		h_offset = 0.0
		v_offset = 0.0


## 화면 흔들림 (0~1)
func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func _is_free() -> bool:
	return _target.get("roam") == true


## 자유 이동: 바라보는 방향 뒤쪽. 건물에 가리면 플레이어 쪽으로 당긴다
func _free_cam_pos() -> Vector3:
	var tp := _target.global_position
	var head := tp + Vector3(0, 1.5, 0)
	if not is_inside_tree():
		return tp + Basis(Vector3.UP, _yaw) * _cur_offset
	# 플레이어를 바라보는 "앞에서" 화면은 벽에 막히면 옆으로 돌아가 트인 쪽에서 본다
	var turns := FRONT_TURNS if look_at_player else [0.0]
	var best := tp
	var best_room := -1.0
	for a in turns:
		var want := tp + Basis(Vector3.UP, _yaw + a) * _cur_offset
		var full := head.distance_to(want)
		var q := PhysicsRayQueryParameters3D.create(head, want, LAYER_WALL)
		var hit := _target.get_world_3d().direct_space_state.intersect_ray(q)
		var room := full if hit.is_empty() else maxf(0.8, head.distance_to(hit.position) - 0.4)
		if room > best_room + 0.3:
			best_room = room
			best = head + (want - head).normalized() * room
		if hit.is_empty():
			break
	return best


func _free_look_point() -> Vector3:
	var tp := _target.global_position
	if look_at_player:
		return tp + Vector3(0, 0.9, 0)
	return tp + Basis(Vector3.UP, _yaw) * Vector3(0, 1.0, -look_ahead)


func _course():
	return _target.get("course")


## 길 밖(출발 전·도착 후)은 끝 방향으로 곧게 늘려 잡는다
func _path_pos(s: float, off: float) -> Vector3:
	var c = _course()
	if s < 0.0:
		return c.position_at(0.0, off) + c.forward_at(0.0) * s
	if s > c.length:
		return c.position_at(c.length, off) + c.forward_at(c.length) * (s - c.length)
	return c.position_at(s, off)


func _desired_side() -> float:
	if _course() == null:
		return _cur_offset.x if absolute_x else _target.global_position.x + _cur_offset.x
	return _cur_offset.x if absolute_x else _target.lateral + _cur_offset.x


func _cam_pos() -> Vector3:
	if _course() == null:
		return Vector3(_side, _height, _target.global_position.z + _cur_offset.z)
	var p := _path_pos(_target.s - _cur_offset.z, _side)
	return Vector3(p.x, _height, p.z)


func _desired_look_point() -> Vector3:
	var tp := _target.global_position
	if look_at_player:
		return tp + _target.global_transform.basis * Vector3(0.0, 0.9, -0.3)
	if _course() == null:
		return Vector3(global_position.x, tp.y + 1.0, tp.z - look_ahead)
	var p := _path_pos(_target.s + look_ahead, _side)
	return Vector3(p.x, tp.y + 1.0, p.z)
