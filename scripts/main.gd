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
##   --no-map                  실제 지도 대신 예전 직선 코스로
##   --start-s=210             길 위 이 거리(m)에서 출발 (지도 구간 확인용)
##   --fps-log                 1초마다 FPS 출력 (웹 성능 확인용)
##   --hold=speed_down:18.4-23.4,speed_up:23.5-25   지정 구간 동안 액션을 누르고 있기
##   --rail                    예전 방식(길을 따라 자동 전진·레인 이동). --autopilot·--auto-*-at이면 자동으로 켜짐
##   --touch-ui                터치 모드로 시작 (화면 버튼·늘이기·터치 문구, 스크린샷·확인용)
## 디버그 타임라인/시계는 static이라 재시작(씬 다시 불러오기) 후에도 이어진다.

const World = preload("res://scripts/world.gd")
const Plan = preload("res://scripts/obstacle_plan.gd")
const Fx = preload("res://scripts/fx.gd")
const Warmup = preload("res://scripts/warmup.gd")
const SplitView = preload("res://scripts/split_view.gd")
const Course = preload("res://scripts/course.gd")
const Crosswalk = preload("res://scripts/crosswalk.gd")
const Props = preload("res://scripts/props.gd")
const TouchControls = preload("res://scripts/touch_controls.gd")
const TouchLogic = preload("res://scripts/touch_logic.gd")
const COURSE_PATH := "res://data/course.json"

const POINTS_PER_METER := 10
const HIT_PENALTY := 200

enum State { READY, PLAYING, PAUSED, FAILED, FINISHED }

## 재시작(씬 다시 불러오기) 때 시작 화면을 건너뛰기 위한 플래그
static var _skip_start_screen := false
## 터치 모드(휴대폰·태블릿 또는 터치가 한 번이라도 들어옴). 재시작 후에도 유지.
static var touch_mode := false

var state: State = State.READY
var course
var crosswalks: Array = []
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
var _cw_label: Label
var _in_ginkgo := false
var _fps_log := false
var touch: Control
var _touch_applied := false
@onready var ui: Control = $HUD/UI


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for n in [world, player, camera, spawner, cars, kindergarten]:
		n.process_mode = Node.PROCESS_MODE_PAUSABLE
	course = Course.straight() if "--no-map" in OS.get_cmdline_user_args() else Course.load_or_straight(COURSE_PATH)
	player.roam = not _wants_rail()
	if not player.roam:
		player.speed = player.LaneLogic.BASE_SPEED  # 자유 이동 기준으로 0이 된 속도를 되돌린다
	print("COURSE: map=%s length=%.1f" % [course.is_map, course.length])
	for n in [world, player, camera, spawner, cars, kindergarten]:
		if "course" in n:
			n.course = course
	_setup_crosswalks()
	ui.map_credit = course.is_map
	_fps_log = "--fps-log" in OS.get_cmdline_user_args() or (OS.has_feature("web") and _fps_log_web())
	player.place()
	camera.snap()
	# 차도에 들어가는 것은 허용 (차와 부딪히면 실패 — car_hit)
	player.reached_end.connect(_on_player_reached_end)
	player.car_hit.connect(_on_player_car_hit)
	cars.honk.connect(_on_car_honk)
	player.hit.connect(_on_player_hit)
	ui.primary_pressed.connect(_on_ui_pressed)
	_setup_views()
	_setup_touch()
	_parse_debug_args()
	player.place()
	for cam in [camera, views.front_cam, views.road_cam]:
		if cam:
			cam.snap()

	# 지도·나무·장애물은 각자 call_deferred로 만들어지므로 그 뒤에 셰이더 워밍업
	_warmup.call_deferred()

	player.active = false
	if _skip_start_screen or "--autostart" in OS.get_cmdline_user_args():
		_start_game()
	else:
		top_label.visible = false
		ui.show_start()
		_set_state(State.READY, "title")


## 웹(Compatibility) 렌더러는 물체·재질을 처음 그릴 때 한순간 멈춘다(셰이더 컴파일, 정점·인스턴스 버퍼 준비).
## 시작할 때 코스 전체를 숨은 화면에서 한 번 훑고, 나중에 처음 나오는 재질(신호 켜짐·파편 등)도 미리 그린다.
func _warmup() -> void:
	await get_tree().process_frame  # 지연 생성(지도 청크·나무 묶음)이 모두 붙은 뒤
	Warmup.sweep(self, course, camera.get_world_3d())
	for cam in [camera, views.front_cam, views.road_cam]:
		if cam:
			Warmup.run(self, cam)


## 자동 테스트용 옛 이동 방식을 쓸지
func _wants_rail() -> bool:
	for a in OS.get_cmdline_user_args():
		if a in ["--rail", "--autopilot"] or a.begins_with("--auto-right-at") or a.begins_with("--auto-left-at"):
			return true
	return false


func _process(delta: float) -> void:
	if _fps_log and int(_clock + delta) > int(_clock):
		print("FPS: %d t=%.0f" % [Engine.get_frames_per_second(), _clock + delta])
	_clock += delta
	if state == State.PLAYING:
		play_time += delta
	_run_debug_timeline()
	_update_hud()


## 첫 터치가 들어오면 터치 모드로 (터치 노트북 등). 이 터치는 버튼으로 처리되지 않는다.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not _touch_applied:
		_enter_touch_mode()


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
	views.setup(camera, player, course, crosswalks)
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


## 터치 버튼 노드(처음엔 숨김). 이미 터치 모드이거나(재시작) 손가락이 주 입력인 브라우저거나 --touch-ui면 바로 터치 모드.
func _setup_touch() -> void:
	touch = TouchControls.new()
	touch.name = "TouchControls"
	touch.main_ratio = SplitView.MAIN_RATIO
	touch.visible = false
	top_label.get_parent().add_child(touch)
	if touch_mode or "--touch-ui" in OS.get_cmdline_user_args() or _detect_coarse_pointer():
		_enter_touch_mode()


## 웹에서 브라우저의 주 입력이 손가락인지 (휴대폰·태블릿). 데스크톱 실행은 false.
func _detect_coarse_pointer() -> bool:
	if not OS.has_feature("web"):
		return false
	return TouchLogic.js_bool(JavaScriptBridge.eval("window.matchMedia('(pointer: coarse)').matches", true))


## 터치 모드 진입 (씬마다 한 번): 화면 늘이기, 버튼 보이기, 라벨 이동, 터치 문구·큰 글자.
## PC(터치 모드 아님)에서는 절대 부르지 않는다 — PC 화면은 그대로.
func _enter_touch_mode() -> void:
	if _touch_applied:
		return
	_touch_applied = true
	touch_mode = true
	var win := get_tree().root
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_size = Vector2i(1280, 720)
	touch.visible = true
	touch.set_playing(state == State.PLAYING)
	ui.set_touch_mode(true)
	views.minimap.text_scale = 1.6
	_layout_touch_labels()
	get_viewport().size_changed.connect(_on_touch_resized)
	print("TOUCH: on")
	_check_portrait()


func _on_touch_resized() -> void:
	_layout_touch_labels()
	_check_portrait()


## 세로로 들면 안내를 띄우고 진행 중이면 일시정지. 가로로 돌아오면 안내만 숨김(일시정지 패널은 남겨 "계속하기"로).
func _check_portrait() -> void:
	var win_size := get_tree().root.size
	var portrait := win_size.y > win_size.x
	ui.show_rotate_hint(portrait)
	if portrait and state == State.PLAYING:
		_pause("portrait")


## 터치 모드에서 라벨을 버튼과 안 겹치게: 시점 이름은 메인 화면 위쪽 가운데,
## 신호 안내는 일시정지·시점 버튼 아래, 점수는 그 버튼들 오른쪽부터.
func _layout_touch_labels() -> void:
	var view := get_viewport().get_visible_rect().size
	var rects := TouchLogic.layout(view, SplitView.MAIN_RATIO)
	var pause_r: Rect2 = rects["pause"]
	var cam_r: Rect2 = rects["camera_cycle"]
	_view_label.anchor_left = 0.0
	_view_label.anchor_right = SplitView.MAIN_RATIO
	_view_label.anchor_top = 0.0
	_view_label.anchor_bottom = 0.0
	_view_label.offset_left = 0
	_view_label.offset_right = 0
	_view_label.offset_top = 60
	_view_label.offset_bottom = 96
	_view_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cw_label.position = Vector2(pause_r.position.x, pause_r.end.y + 12)
	top_label.offset_left = cam_r.end.x + 12


func _setup_crosswalks() -> void:
	var props := Props.load_props()
	for i in course.sections().size():
		var sec: Dictionary = course.sections()[i]
		if sec.type != "crosswalk":
			continue
		var cw := Crosswalk.new()
		cw.name = "Crosswalk%d" % i
		add_child(cw)
		cw.setup(i, sec, course, player, props.filter(func(p): return p.kind == "signal" and int(p.get("crosswalk", -1)) == i))
		crosswalks.append(cw)
	cars.crosswalks = crosswalks
	_cw_label = Label.new()
	_cw_label.add_theme_font_size_override("font_size", 26)
	_cw_label.add_theme_color_override("font_color", Color.WHITE)
	_cw_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_cw_label.add_theme_constant_override("outline_size", 7)
	_cw_label.position = Vector2(20, 56)
	_cw_label.visible = false
	top_label.get_parent().add_child(_cw_label)


func _crosswalk_hint() -> String:
	if player.roam and not player.on_route():
		return ""
	var i: int = course.in_crosswalk_approach(player.s)
	if i < 0:
		return ""
	for cw in crosswalks:
		if cw.index == i:
			match cw.light:
				Crosswalk.Light.RED:
					return "빨간불! 멈춰서 기다려요" if player.roam else "빨간불! S로 멈추기"
				Crosswalk.Light.GREEN:
					return "초록불! 건너요"
	return "차가 오는지 보고 건너요"


func _show_view_name(view_name: String) -> void:
	print("VIEW: %s t=%.2f" % [view_name, _clock])
	_view_label.text = ("시점: %s" if touch_mode else "시점: %s   (C: 바꾸기)") % view_name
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
	if _touch_applied:
		_check_portrait()


func _pause(reason := "esc") -> void:
	get_tree().paused = true
	ui.show_pause()
	_set_state(State.PAUSED, reason)


func _resume() -> void:
	get_tree().paused = false
	ui.hide_panel()
	_set_state(State.PLAYING, "resume")
	if _touch_applied:
		_check_portrait()


func _restart() -> void:
	_skip_start_screen = true
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_car_honk() -> void:
	if state == State.PLAYING:
		audio.play("horn", audio.HORN_VOLUME_DB)


func _on_player_car_hit() -> void:
	if state != State.PLAYING:
		return
	print("CAR HIT: t=%.2f s=%.1f lateral=%.2f lane=%d" % [_clock, player.s, player.lateral, player.lane])
	player.stop()
	audio.play("horn", audio.HORN_VOLUME_DB)
	camera.shake(1.0)
	_fail("car", "차와 부딪혔어요!\n차가 오는지 잘 보고 다녀요")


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
	return maxi(0, int(player.best_s if player.roam else player.distance_travelled()) * POINTS_PER_METER - hits * HIT_PENALTY)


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
	if touch:
		touch.set_playing(s == State.PLAYING)
	print("STATE: %s reason=%s t=%.2f" % [State.keys()[s], reason, _clock])


func _check_ginkgo_entry() -> void:
	var inside: bool = state == State.PLAYING and course.section_at(player.s).type == "ginkgo" and player.on_route()
	# 횡단보도로 끊긴 조각마다가 아니라 처음 한 번만
	if inside and not _in_ginkgo:
		_flash_label("은행나무 길! 열매 조심", 1.5)
		_in_ginkgo = true


func _flash_label(text: String, hold: float) -> void:
	print("BANNER: %s t=%.2f" % [text, _clock])
	_view_label.text = text
	_view_label.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(hold)
	tw.tween_property(_view_label, "modulate:a", 0.0, 0.5)


func _update_hud() -> void:
	_check_ginkgo_entry()
	var remaining := maxf(0.0, course.length - player.distance_travelled())
	if _cw_label:
		var hint := _crosswalk_hint() if state == State.PLAYING else ""
		_cw_label.visible = hint != ""
		_cw_label.text = hint
	top_label.text = "점수 %d    남은 거리 %dm    안전 %d/%d    속도 %.1fm/s" % [score(), int(ceil(remaining)), player.safety, player.MAX_SAFETY, absf(player.speed)]


## 웹에선 명령줄 인자가 없으니 주소에 ?fps 를 붙이면 FPS를 콘솔에 찍는다
func _fps_log_web() -> bool:
	var q = JavaScriptBridge.eval("window.location.search", true)
	return typeof(q) == TYPE_STRING and "fps" in q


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
			"--start-s":
				player.s = clampf(kv[1].to_float(), 0.0, course.length - 1.0)
			"--hold":
				for item in kv[1].split(","):
					var ar: PackedStringArray = item.split(":")
					var tt: PackedStringArray = ar[1].split("-")
					_presses.append([tt[0].to_float(), ar[0], true])
					_presses.append([tt[1].to_float(), ar[0], false])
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


## 자동 조종: 횡단보도 빨간불이면 멈추고 초록불에 출발, 장애물은 가장 가까운 줄의 빈 레인으로 한 칸씩.
func _run_autopilot() -> void:
	if state != State.PLAYING:
		player.extra_accel = 0.0
		return
	player.extra_accel = _autopilot_accel()
	if _clock - _autopilot_last_move < 0.12:
		return
	var d: float = player.distance_travelled()
	# 차도 쪽 레인(3)에 있으면 인도로 돌아온다
	if player.lane > 2:
		player.change_lane_index(-1)
		_autopilot_last_move = _clock
		return
	for row in spawner.plan:
		if row["distance"] + 1.5 < d:
			continue
		if row["distance"] - d > 25.0:
			return
		var free: Array = Plan.free_lanes(row)
		if player.lane in free:
			return
		var target: int = free[0]
		for lane in free:
			if absi(lane - player.lane) < absi(target - player.lane):
				target = lane
		player.change_lane_index(signi(target - player.lane))
		_autopilot_last_move = _clock
		return


func _autopilot_accel() -> float:
	var i: int = course.in_crosswalk_approach(player.s)
	if i < 0:
		return 0.0
	for cw in crosswalks:
		if cw.index == i and cw.light == Crosswalk.Light.RED and player.s < cw.section.from:
			return -player.ACCELERATION * 2.0
	return player.ACCELERATION if player.speed < 8.0 else 0.0


func _save_screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		print("SCREENSHOT: unavailable (headless?)")
		return
	var err := img.save_png(_shot_path)
	print("SCREENSHOT: %s err=%d" % [_shot_path, err])
