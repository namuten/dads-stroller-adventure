extends CharacterBody3D
## 아빠 + 유모차. 길(course)을 따라 s만큼 전진하고, 단면의 레인(0~2 인도, 3 차도 쪽) 사이를 옮겨 다닌다.
## 횡단보도 앞(course.in_crosswalk_approach)에서는 멈출 수 있다.

signal reached_end
## 차와 부딪힘 (무적과 상관없이 즉시 실패)
signal car_hit
## 장애물과 부딪힘. safety = 남은 안전 점수
signal hit(safety: int, kind: String)

const LaneLogic = preload("res://scripts/lane_logic.gd")
const Course = preload("res://scripts/course.gd")

const LANE_SWITCH_RATE := 10.0  # 목표 레인 오프셋으로 다가가는 속도 계수
const ACCELERATION := 6.0       # W/S 누르고 있을 때 m/s²
const MAX_ROLL := 0.25          # 레인 이동 시 기울기(rad)
const MAX_SAFETY := 3
const INVULNERABLE_TIME := 1.0  # 부딪힌 뒤 무적 시간(초)
const SHAKE_TIME := 0.5

@export var course_length := 600.0

var lane := 1
var speed := LaneLogic.BASE_SPEED
var active := true
var safety := MAX_SAFETY
## 걷는 길. main이 주입한다 (없으면 예전 직선 코스)
var course = Course.straight()
## 출발점부터 길을 따라 간 거리 / 진행 방향 오른쪽으로 벗어난 거리
var s := 0.0
var lateral := 0.0
var allow_stop := false
## 자동 조종이 더하는 가속 (m/s²)
var extra_accel := 0.0
var _lateral_v := 0.0
var _ground := 0.0
var _car_hit := false

var _invulnerable_t := 0.0
var _shake_t := 0.0

@onready var model: Node3D = $Model


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	place()


## 현재 s·레인 위치로 바로 옮긴다 (course를 바꾼 뒤 호출)
func place() -> void:
	course_length = course.length
	lateral = course.lane_offset_at(s, lane)
	_ground = course.ground_y(s, lateral)
	_apply_transform()


## dir: +1 = 화면 오른쪽, -1 = 왼쪽
func change_lane(dir: int) -> void:
	if not active:
		return
	lane = LaneLogic.next_lane(lane, LaneLogic.index_dir(course.cross_at(s), dir))


## 레인 인덱스 방향으로 한 칸 (자동 조종용)
func change_lane_index(dir: int) -> void:
	if not active:
		return
	lane = LaneLogic.next_lane(lane, dir)


## 차가 호출. 진행 중이면 한 번만 car_hit (무적 무시)
func hit_by_car() -> void:
	if not active or _car_hit:
		return
	_car_hit = true
	car_hit.emit()


func stop() -> void:
	active = false
	model.set_move_speed(0.0)


## 장애물이 호출. 실제로 피해를 입었으면 true (무적/정지 중이면 false).
func take_hit(kind: String) -> bool:
	if not active or _invulnerable_t > 0.0:
		return false
	safety = maxi(0, safety - 1)
	_invulnerable_t = INVULNERABLE_TIME
	_shake_t = SHAKE_TIME
	hit.emit(safety, kind)
	return true


func distance_travelled() -> float:
	return s


func _physics_process(delta: float) -> void:
	if not active:
		return

	if Input.is_action_just_pressed("move_left"):
		change_lane(-1)
	if Input.is_action_just_pressed("move_right"):
		change_lane(1)

	var accel := 0.0
	if Input.is_action_pressed("speed_up"):
		accel += ACCELERATION
	if Input.is_action_pressed("speed_down"):
		accel -= ACCELERATION
	accel += extra_accel
	allow_stop = course.in_crosswalk_approach(s) >= 0
	speed = LaneLogic.next_speed(speed, accel, delta, allow_stop)

	s = minf(s + speed * delta, course.length)
	var target: float = course.lane_offset_at(s, lane)
	_lateral_v = (target - lateral) * LANE_SWITCH_RATE
	lateral += _lateral_v * minf(delta, 1.0 / LANE_SWITCH_RATE)
	_ground = lerpf(_ground, course.ground_y(s, lateral), minf(1.0, 12.0 * delta))
	_apply_transform()

	# 좌우 이동 방향으로 살짝 기울이고, 걸음에 맞춰 통통 튀는 연출
	var target_roll := clampf(-_lateral_v * 0.03, -MAX_ROLL, MAX_ROLL)
	model.rotation.z = lerpf(model.rotation.z, target_roll, 10.0 * delta)
	model.position.y = absf(sin(distance_travelled() * 2.2)) * 0.04
	_update_hit_effect(delta)
	model.set_move_speed(speed)

	if distance_travelled() >= course_length:
		stop()
		reached_end.emit()


func _apply_transform() -> void:
	global_transform = Transform3D(course.basis_at(s), course.position_at(s, lateral) + Vector3(0, _ground, 0))


func _update_hit_effect(delta: float) -> void:
	# 부딪히면 유모차가 좌우로 흔들리고, 무적 시간 동안 깜빡인다
	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		model.rotation.y = sin(_shake_t * 45.0) * 0.2 * (_shake_t / SHAKE_TIME)
	else:
		model.rotation.y = 0.0
	if _invulnerable_t > 0.0:
		_invulnerable_t = maxf(0.0, _invulnerable_t - delta)
		model.visible = _invulnerable_t <= 0.0 or int(_invulnerable_t * 12.0) % 2 == 0
	else:
		model.visible = true
