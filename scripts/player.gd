extends CharacterBody3D
## 아빠 + 유모차. 인도 3레인 이동(+ 차도 쪽 이탈, B안), 전진, 속도 조절.

signal reached_end
## 장애물과 부딪힘. safety = 남은 안전 점수
signal hit(safety: int, kind: String)

const LaneLogic = preload("res://scripts/lane_logic.gd")

const LANE_SWITCH_RATE := 10.0  # 목표 x로 다가가는 속도 계수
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

var _invulnerable_t := 0.0
var _shake_t := 0.0

@onready var model: Node3D = $Model


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	position.x = LaneLogic.lane_to_x(lane)


func change_lane(dir: int) -> void:
	if not active:
		return
	lane = LaneLogic.next_lane(lane, dir)


func stop() -> void:
	active = false
	velocity = Vector3.ZERO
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
	return maxf(0.0, -position.z)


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
	speed = LaneLogic.clamp_speed(speed + accel * delta)

	velocity.x = (LaneLogic.lane_to_x(lane) - position.x) * LANE_SWITCH_RATE
	velocity.y = 0.0
	velocity.z = -speed
	move_and_slide()

	# 좌우 이동 방향으로 살짝 기울이고, 걸음에 맞춰 통통 튀는 연출
	var target_roll := clampf(-velocity.x * 0.03, -MAX_ROLL, MAX_ROLL)
	model.rotation.z = lerpf(model.rotation.z, target_roll, 10.0 * delta)
	model.position.y = absf(sin(distance_travelled() * 2.2)) * 0.04
	_update_hit_effect(delta)
	model.set_move_speed(speed)

	if distance_travelled() >= course_length:
		stop()
		reached_end.emit()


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
