extends Camera3D
## 플레이어 추적 카메라. 메인 화면은 C 키로 시점 프리셋을 바꾼다(부드럽게 전환).
## 분할 화면의 보조 카메라(앞에서 / 차도에서)도 같은 스크립트를 쓴다.

## 메인 화면 시점 프리셋
const PRESETS := [
	{"name": "기본", "offset": Vector3(0.0, 5.2, 5.8), "look_ahead": 4.0, "look_at_player": false, "absolute_x": false},
	{"name": "탑뷰", "offset": Vector3(0.0, 12.0, 2.5), "look_ahead": 5.0, "look_at_player": false, "absolute_x": false},
	{"name": "근접", "offset": Vector3(0.0, 2.3, 3.0), "look_ahead": 8.0, "look_at_player": false, "absolute_x": false},
	{"name": "측면", "offset": Vector3(-4.2, 2.6, 2.5), "look_ahead": 0.0, "look_at_player": true, "absolute_x": true},
]

@export var target_path: NodePath
## 플레이어 기준 위치 (absolute_x면 x는 월드 좌표)
@export var offset := Vector3(0.0, 5.2, 5.8)
@export var look_ahead := 4.0
@export var side_smoothing := 5.0
## true: 플레이어를 바라봄 / false: 플레이어 앞쪽 길을 바라봄
@export var look_at_player := false
## true: x를 월드 좌표로 고정 (차도 카메라처럼 레인 이동을 따라가지 않음)
@export var absolute_x := false
@export var transition_speed := 4.0

var preset_index := 0

var _target: Node3D
var _cur_offset := Vector3.ZERO
var _look_rel := Vector3.ZERO  # 플레이어 기준 바라보는 점
var _shake := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_target = get_node(target_path)
	_cur_offset = offset
	global_position = Vector3(_desired_x(), _target.global_position.y + offset.y, _target.global_position.z + offset.z)
	_look_rel = _desired_look_rel()
	look_at(_target.global_position + _look_rel, Vector3.UP)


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
	var s := clampf(side_smoothing * delta, 0.0, 1.0)
	_cur_offset = _cur_offset.lerp(offset, t)
	var tp := _target.global_position
	var p := global_position
	p.x = lerpf(p.x, _desired_x(), s)
	p.y = lerpf(p.y, tp.y + _cur_offset.y, s)
	p.z = tp.z + _cur_offset.z  # 전진 방향은 바로 따라가야 흔들리지 않음
	global_position = p
	_look_rel = _look_rel.lerp(_desired_look_rel(), clampf(8.0 * delta, 0.0, 1.0))
	look_at(tp + _look_rel, Vector3.UP)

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


func _desired_x() -> float:
	return _cur_offset.x if absolute_x else _target.global_position.x + _cur_offset.x


func _desired_look_rel() -> Vector3:
	if look_at_player:
		return Vector3(0.0, 0.9, -0.3)
	return Vector3(global_position.x - _target.global_position.x, 1.0, -look_ahead)
