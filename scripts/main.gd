extends Node3D
## 게임 흐름: 시작 화면 → 진행 ⇄ 일시정지(ESC) → 실패(차도 진입·안전 점수 0) / 도착. 점수·HUD·사운드·효과.
##
## 디버그 인자 (godot ... -- <args>):
##   --autostart               시작 화면 없이 바로 시작 (자동 테스트용)
##   --auto-right-at=0.5,1.0   지정 시각(초)에 오른쪽 이동 입력
##   --auto-left-at=1.2        지정 시각(초)에 왼쪽 이동 입력
##   --quit-at=4               지정 시각(초)에 종료
##   --screenshot=/path.png --shot-at=2   지정 시각에 화면 저장 (창 모드에서만)
##   --speed=14                시작 속도 지정
##   --autopilot               장애물 계획을 보고 빈 레인으로 자동 조종 (회피 가능성 검증용)
##   --cam-offset=3,1.5,1      카메라 위치 오프셋 변경 (모델 확인용)
##   --press-at=1.0:ui_accept,2.0:pause   지정 시각에 실제 입력 이벤트(액션) 주입
## 디버그 타임라인/시계는 static이라 재시작(씬 다시 불러오기) 후에도 이어진다.

const World = preload("res://scripts/world.gd")
const Plan = preload("res://scripts/obstacle_plan.gd")
const Fx = preload("res://scripts/fx.gd")
const SplitView = preload("res://scripts/split_view.gd")

const POINTS_PER_METER := 10
const HIT_PENALTY := 200

enum State { READY, PLAYING, PAUSED, FAILED, FINISHED }

## 재시작(씬 다시 불러오기) 때 시작 화면을 건너뛰기 위한 플래그
static var _skip_start_screen := false

var state: State = State.READY
var hits := 0
var play_time := 0.0

static var _clock := 0.0
static var _debug_parsed := false
static var _auto_moves: Array = []  # [[time, dir], ...]
static var _presses: Array = []     # [[time, action, pressed], ...]
static var _quit_at := -1.0
static var _shot_path := ""
static var _shot_at := -1.0
static var _autopilot := false
static var _start_speed := -1.0
var _autopilot_last_move := -1.0

@onready var world: Node3D = $World
@onready var player: CharacterBody3D = $Player
@onready var camera: Camera3D = $Camera
@onready var spawner: Node3D = $Obstacles
@onready var cars: Node3D = $Cars
@onready var kindergarten: Node3D = $Kindergarten
@onready var audio: Node = $Audio
@onready var top_label: Label = $HUD/TopLabel
@onready var views: CanvasLayer = $Views

var _view_label: Label
@onready var ui: Control = $HUD/UI


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in [world, player, camera, spawner, cars, kindergarten]:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	player.course_length = World.COURSE_LENGTH
	world.player_entered_road.connect(_on_player_entered_road)
	player.reached_end.connect(_on_player_reached_end)
	player.hit.connect(_on_player_hit)
	ui.primary_pressed.connect(_on_ui_pressed)
	_setup_views()
	_parse_debug_args()

	player.active = false
	if _skip_start_screen or "--autostart" in OS.get_cmdline_user_args():
		_start_game()
	else:
		top_label.visible = false
		ui.show_start()
		_set_state(State.READY, "title")


func _process(delta: float) -> void:
	_clock += delta
	if state == State.PLAYING:
		play_time += delta
	_run_debug_timeline()
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_cycle") and state != State.PAUSED:
		_show_view_name(camera.cycle_preset())
	elif event.is_action_pressed("pause"):
		if state == State.PLAYING:
			_pause()
		elif state == State.PAUSED:
			_resume()
	elif event.is_action_pressed("restart") and state in [State.FAILED, State.FINISHED]:
		_restart()


func _on_ui_pressed(action: String) -> void:
	audio.play("click")
	match action:
		"start":
			_start_game()
		"resume":
			_resume()
		"restart":
			_restart()


## 3분할 화면 구성 + HUD를 메인 화면(왼쪽) 폭에 맞춤 + 시점 이름 표시용 라벨.
func _setup_views() -> void:
	views.setup(camera, player)
	top_label.anchor_right = SplitView.MAIN_RATIO
	_view_label = Label.new()
	_view_label.add_theme_font_size_override("font_size", 22)
	_view_label.add_theme_color_override("font_color", Color.WHITE)
	_view_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	_view_label.add_theme_constant_override("outline_size", 6)
	_view_label.anchor_top = 1.0
	_view_label.anchor_bottom = 1.0
	_view_label.offset_left = 20
	_view_label.offset_top = -50
	_view_label.modulate.a = 0.0
	top_label.get_parent().add_child(_view_label)


func _show_view_name(view_name: String) -> void:
	print("VIEW: %s t=%.2f" % [view_name, _clock])
	_view_label.text = "시점: %s   (C: 바꾸기)" % view_name
	_view_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(_view_label, "modulate:a", 0.0, 0.5)


func _start_game() -> void:
	ui.hide_panel()
	top_label.visible = true
	player.active = true
	audio.start_bgm()
	_set_state(State.PLAYING, "start")


func _pause() -> void:
	get_tree().paused = true
	ui.show_pause()
	_set_state(State.PAUSED, "esc")


func _resume() -> void:
	get_tree().paused = false
	ui.hide_panel()
	_set_state(State.PLAYING, "resume")


func _restart() -> void:
	_skip_start_screen = true
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_player_entered_road() -> void:
	if state != State.PLAYING:
		return
	player.stop()
	audio.play("horn")
	camera.shake(1.0)
	_fail("road", "차도에 들어갔어요!\n유모차는 인도로만 다녀야 해요")


func _on_player_hit(safety: int, kind: String) -> void:
	if state != State.PLAYING:
		return
	hits += 1
	print("HIT: kind=%s safety=%d t=%.2f x=%.2f dist=%.1f" % [kind, safety, _clock, player.position.x, player.distance_travelled()])
	audio.play("hit")
	camera.shake(0.6)
	var color := Color(0.95, 0.75, 0.2) if kind in ["falling_fruit", "fruit_pile"] else Color(0.9, 0.9, 0.9)
	Fx.burst(world, player.position + Vector3(0, 0.7, -1.0), color)
	if safety <= 0:
		player.stop()
		_fail("safety", "너무 많이 부딪혔어요!\n안전 점수가 0이 됐어요")


func _fail(reason: String, message: String) -> void:
	audio.stop_bgm()
	audio.play("fail")
	ui.show_fail(message, score())
	_set_state(State.FAILED, reason)


func score() -> int:
	return maxi(0, int(player.distance_travelled()) * POINTS_PER_METER - hits * HIT_PENALTY)


func _on_player_reached_end() -> void:
	if state != State.PLAYING:
		return
	audio.stop_bgm()
	audio.play("success")
	kindergarten.celebrate()
	ui.show_success(score(), player.safety, player.MAX_SAFETY, play_time)
	_set_state(State.FINISHED, "arrived")


func _set_state(s: State, reason: String) -> void:
	state = s
	print("STATE: %s reason=%s t=%.2f" % [State.keys()[s], reason, _clock])


func _update_hud() -> void:
	var remaining := maxf(0.0, World.COURSE_LENGTH - player.distance_travelled())
	top_label.text = "점수 %d    남은 거리 %dm    안전 %d/%d    속도 %.1fm/s" % [score(), int(ceil(remaining)), player.safety, player.MAX_SAFETY, player.speed]


# ---------- debug ----------

func _parse_debug_args() -> void:
	if _debug_parsed:
		if _start_speed > 0.0:
			player.speed = _start_speed
		return
	_debug_parsed = true
	for arg in OS.get_cmdline_user_args():
		var kv: PackedStringArray = arg.split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"--auto-right-at":
				for t in kv[1].split(","):
					_auto_moves.append([t.to_float(), 1])
			"--auto-left-at":
				for t in kv[1].split(","):
					_auto_moves.append([t.to_float(), -1])
			"--quit-at":
				_quit_at = kv[1].to_float()
			"--screenshot":
				_shot_path = kv[1]
			"--shot-at":
				_shot_at = kv[1].to_float()
			"--speed":
				_start_speed = kv[1].to_float()
				player.speed = _start_speed
			"--cam-offset":
				var c: PackedStringArray = kv[1].split(",")
				camera.offset = Vector3(c[0].to_float(), c[1].to_float(), c[2].to_float())
				camera.look_at_player = true
			"--press-at":
				for item in kv[1].split(","):
					var tp: PackedStringArray = item.split(":")
					_presses.append([tp[0].to_float(), tp[1], true])
					_presses.append([tp[0].to_float() + 0.05, tp[1], false])
	if "--autopilot" in OS.get_cmdline_user_args():
		_autopilot = true
	_auto_moves.sort_custom(func(a, b): return a[0] < b[0])
	_presses.sort_custom(func(a, b): return a[0] < b[0])


func _run_debug_timeline() -> void:
	if _autopilot:
		_run_autopilot()
	while not _presses.is_empty() and _clock >= _presses[0][0]:
		var pr: Array = _presses.pop_front()
		var ev := InputEventAction.new()
		ev.action = pr[1]
		ev.pressed = pr[2]
		if pr[2]:
			print("PRESS: %s at t=%.2f" % [pr[1], _clock])
		Input.parse_input_event(ev)
	while not _auto_moves.is_empty() and _clock >= _auto_moves[0][0]:
		var move: Array = _auto_moves.pop_front()
		print("AUTO: lane %+d at t=%.2f (lane before=%d)" % [move[1], _clock, player.lane])
		player.change_lane(move[1])
	if _shot_path != "" and _shot_at >= 0.0 and _clock >= _shot_at:
		_shot_at = -1.0
		_save_screenshot()
	if _quit_at >= 0.0 and _clock >= _quit_at:
		print("QUIT: t=%.2f state=%s x=%.2f dist=%.1f safety=%d score=%d" % [_clock, State.keys()[state], player.position.x, player.distance_travelled(), player.safety, score()])
		get_tree().quit()


## 아직 완전히 지나가지 않은 가장 가까운 줄의 빈 레인으로 한 칸씩 이동.
func _run_autopilot() -> void:
	if state != State.PLAYING or _clock - _autopilot_last_move < 0.12:
		return
	var d: float = player.distance_travelled()
	for row in spawner.plan:
		if row["distance"] + 1.5 < d:
			continue
		var free: Array = Plan.free_lanes(row)
		if player.lane in free:
			return
		var target: int = free[0]
		for lane in free:
			if absi(lane - player.lane) < absi(target - player.lane):
				target = lane
		player.change_lane(signi(target - player.lane))
		_autopilot_last_move = _clock
		return


func _save_screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		print("SCREENSHOT: unavailable (headless?)")
		return
	var err := img.save_png(_shot_path)
	print("SCREENSHOT: %s err=%d" % [_shot_path, err])
