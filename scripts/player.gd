extends CharacterBody3D
## 아빠 + 유모차. 기본은 자유 이동(roam): W/S 앞뒤, A/D 방향 돌리기, 키를 놓으면 멈춘다. 벽(layer 3)은 못 지나간다.
## s·lateral은 가장 가까운 길 위치로 계속 계산해 차·신호·미니맵·점수가 그대로 쓴다.
## roam = false(--rail·--autopilot)면 예전처럼 길을 따라 자동 전진하고 레인을 옮긴다 (자동 테스트용).

signal reached_end
## 차와 부딪힘 (무적과 상관없이 즉시 실패)
signal car_hit
## 장애물과 부딪힘. safety = 남은 안전 점수
signal hit(safety: int, kind: String)

const LaneLogic = preload("res://scripts/lane_logic.gd")
const Course = preload("res://scripts/course.gd")
const Terrain = preload("res://scripts/terrain.gd")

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
## 자유 이동
var roam := true
var heading := 0.0  # 바라보는 방향(Y 회전)
var best_s := 0.0   # 등원길에서 가장 멀리 간 거리 (점수용)
const WALK_SPEED := 8.0
const BACK_SPEED := 3.0
const WALK_ACCEL := 14.0
const TURN_RATE := 2.3         # rad/s
const ROAM_LIMIT := 85.0       # 길에서 이만큼까지만 (지도 데이터가 길 주변 100m)
const ARRIVE_DIST := 4.5       # 어린이집 문 앞 이 거리 안이면 도착
const ON_ROUTE := 12.0         # 등원길 위(인도·차도)로 보는 옆 거리
const LAYER_GROUND := 32       # 바닥 높이 재기용 (world.gd _add_colliders)
const LAYER_POLE := 64         # 나무·가로등 (props.gd add_pole)
var _turn := 0.0
var _full_search := 0
var _lateral_v := 0.0
var _ground := 0.0
var _car_hit := false
## 횡단보도(건너편 인도로 옮겨 가는 곳)를 건너는 중이면 그 구간 {from, to, start, target}
var _crossing: Dictionary = {}
var _yaw := 0.0
const CROSS_MAX_SPEED := 6.0  # 횡단보도는 이 속도 이하로 걸어서 건넌다

var _invulnerable_t := 0.0
var _shake_t := 0.0

@onready var model: Node3D = $Model


func _ready() -> void:
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_mask |= LAYER_POLE
	place()


## 현재 s·레인 위치로 바로 옮긴다 (course를 바꾼 뒤 호출)
func place() -> void:
	course_length = course.length
	lateral = course.lane_offset_at(s, lane)
	_ground = course.ground_y(s, lateral)
	_apply_transform()
	heading = global_rotation.y
	_ground = global_position.y if roam else _ground  # 자유 이동은 절대 높이, 레인 방식은 땅 위 높이
	best_s = s
	if roam:
		speed = 0.0


## 등원길 근처에 있는가 (자유 이동으로 다른 골목에 있으면 false → 신호 안내·경적을 끈다)
func on_route() -> bool:
	return absf(lateral) <= ON_ROUTE


## dir: +1 = 화면 오른쪽, -1 = 왼쪽
func change_lane(dir: int) -> void:
	if not active or not _crossing.is_empty():
		return
	lane = LaneLogic.next_lane(lane, LaneLogic.index_dir(course.cross_at(s), dir))


## 레인 인덱스 방향으로 한 칸 (자동 조종용)
func change_lane_index(dir: int) -> void:
	if not active or not _crossing.is_empty():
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
	if roam:
		_free_move(delta)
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
	# S로 어디서든 멈출 수 있다 (사용자 요청). allow_stop은 횡단보도 접근 구간 표시용
	allow_stop = course.in_crosswalk_approach(s) >= 0
	speed = LaneLogic.next_speed(speed, accel, delta, true)

	if _crossing.is_empty():
		var next_s := minf(s + speed * delta, course.length)
		var sec := _switch_crossing_between(s, next_s)
		if not sec.is_empty():
			# 횡단보도 앞에 닿으면 몸을 돌려 길을 가로질러 걷기 시작
			s = sec.from
			_crossing = {"from": sec.from, "to": sec.to, "start": lateral,
				"target": LaneLogic.lane_offset(course.cross_at(sec.to + 0.01), lane)}
		else:
			s = next_s
	if not _crossing.is_empty():
		var c := _crossing
		var r := LaneLogic.crossing_step(lateral, c.start, c.target, c.from, c.to, minf(speed, CROSS_MAX_SPEED) * delta)
		var d_lat := r.y - lateral
		var d_s := r.x - s
		if absf(d_lat) + absf(d_s) > 1e-5:
			_yaw = lerpf(_yaw, LaneLogic.crossing_yaw(d_lat, d_s), minf(1.0, 12.0 * delta))
		_lateral_v = d_lat / delta if delta > 0.0 else 0.0
		s = r.x
		lateral = r.y
		if is_equal_approx(lateral, c.target):
			_crossing = {}
			s = c.to + 0.01
	else:
		_yaw = lerpf(_yaw, 0.0, minf(1.0, 8.0 * delta))
		var target: float = course.lane_offset_at(s, lane)
		_lateral_v = (target - lateral) * LANE_SWITCH_RATE
		lateral += _lateral_v * minf(delta, 1.0 / LANE_SWITCH_RATE)
	_ground = lerpf(_ground, course.ground_y(s, lateral), minf(1.0, 12.0 * delta))
	_apply_transform()

	_tilt(delta)
	# 좌우 이동 방향으로 살짝 기울이고, 걸음에 맞춰 통통 튀는 연출
	var target_roll := 0.0 if not _crossing.is_empty() else clampf(-_lateral_v * 0.03, -MAX_ROLL, MAX_ROLL)
	model.rotation.z = lerpf(model.rotation.z, target_roll, 10.0 * delta)
	model.position.y = absf(sin(distance_travelled() * 2.2)) * 0.04
	_update_hit_effect(delta)
	model.set_move_speed(speed)

	if distance_travelled() >= course_length:
		stop()
		reached_end.emit()


func _free_move(delta: float) -> void:
	var turn := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
	_turn = lerpf(_turn, turn, minf(1.0, 12.0 * delta))
	heading = wrapf(heading + _turn * TURN_RATE * delta, -PI, PI)
	var target := 0.0
	if Input.is_action_pressed("speed_up"):
		target += WALK_SPEED
	if Input.is_action_pressed("speed_down"):
		target -= BACK_SPEED
	speed = move_toward(speed, target, WALK_ACCEL * delta)

	var b := Basis(Vector3.UP, heading)
	var from := global_position
	global_transform = Transform3D(b, from)
	velocity = -b.z * speed
	move_and_slide()
	# 벽에 막히면 걷는 속도도 줄인다 (제자리 달리기 방지)
	if get_slide_collision_count() > 0:
		speed = clampf(get_real_velocity().dot(-b.z), -BACK_SPEED, WALK_SPEED)
	var p := global_position

	# 길 위 위치: 평소엔 주변만, 0.5초마다 전체에서 다시 찾는다
	_full_search -= 1
	var r: Vector2 = course.project(p) if _full_search <= 0 else course.project(p, s)
	if _full_search <= 0:
		_full_search = 30
	var center: Vector3 = course.position_at(r.x)
	var dist := Vector2(p.x - center.x, p.z - center.z).length()
	if dist > ROAM_LIMIT:
		# 지도 끝: 더 멀어지는 쪽으로는 못 간다
		var pull := center + (p - center) * (ROAM_LIMIT / dist)
		p = Vector3(pull.x, p.y, pull.z)
	s = r.x
	lateral = r.y
	best_s = maxf(best_s, s)
	_ground = lerpf(_ground, _ground_height(p), minf(1.0, 20.0 * delta))
	_tilt(delta)
	global_position = Vector3(p.x, _ground, p.z)

	model.rotation.z = lerpf(model.rotation.z, _turn * clampf(speed / WALK_SPEED, 0.0, 1.0) * 0.12, minf(1.0, 10.0 * delta))
	model.position.y = absf(sin(Time.get_ticks_msec() * 0.001 * 9.0)) * 0.04 * clampf(absf(speed) / WALK_SPEED, 0.0, 1.0)
	_update_hit_effect(delta)
	model.set_move_speed(absf(speed))

	var goal: Vector3 = course.position_at(course.length)
	if Vector2(p.x - goal.x, p.z - goal.z).length() <= ARRIVE_DIST:
		s = course.length
		best_s = s
		stop()
		reached_end.emit()


## 발밑 바닥 높이 (인도·잔디·차도). 바닥 충돌체가 없으면 길 단면 값
func _ground_height(p: Vector3) -> float:
	var h := Terrain.height(p.x, p.z)
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, h + 1.0, p.z), Vector3(p.x, h - 1.0, p.z), LAYER_GROUND)
	var hit_info := get_world_3d().direct_space_state.intersect_ray(q)
	return hit_info.position.y if not hit_info.is_empty() else h + (0.0 if Terrain.active else course.ground_y(s, lateral))


## 오르막·내리막에 맞춰 유모차와 아빠를 앞뒤로 기울인다
func _tilt(delta: float) -> void:
	model.rotation.x = lerpf(model.rotation.x, Terrain.pitch(global_transform.basis, global_position), minf(1.0, 8.0 * delta))


func _apply_transform() -> void:
	var b: Basis = course.basis_at(s).rotated(Vector3.UP, _yaw)
	global_transform = Transform3D(b, course.position_at(s, lateral) + Vector3(0, _ground, 0))


## (a, b] 사이에 시작점이 있는, 건너편으로 옮겨 가는 횡단보도 구간 (없으면 {})
func _switch_crossing_between(a: float, b: float) -> Dictionary:
	for sec in course.sections():
		if sec.type == "crosswalk" and sec.get("switch", false) and sec.from > a and sec.from <= b:
			return sec
	return {}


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
