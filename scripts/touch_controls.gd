extends Control
## 화면 터치 버튼 (터치 모드에서만 보임). 판정·손가락 추적은 touch_logic.gd.
## 버튼은 기존 입력 동작(move_left 등)을 InputEventAction으로 넣기만 한다 — 디버그 --press-at과 같은 경로.

const TouchLogic = preload("res://scripts/touch_logic.gd")

const FILL := Color(1, 1, 1, 0.28)
const FILL_PRESSED := Color(1, 1, 1, 0.55)
const OUTLINE := Color(0, 0, 0, 0.35)
const ICON := Color(1, 1, 1, 0.95)

var main_ratio := 2.0 / 3.0
## true일 때만 이동·속도·시점·일시정지 버튼을 그리고 받는다 (패널이 떠 있을 땐 패널 버튼 탭을 가로채지 않게).
var playing := false

var _tracker = TouchLogic.Tracker.new()
var _rects := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_relayout)
	visibility_changed.connect(func(): if not is_visible_in_tree(): release_all())
	_relayout()


func set_playing(v: bool) -> void:
	if playing == v:
		return
	playing = v
	if not v:
		release_all()
	queue_redraw()


func release_all() -> void:
	_emit(_tracker.release_all())


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		release_all()


func _relayout() -> void:
	_rects = TouchLogic.layout(size, main_ratio)
	queue_redraw()


func _active_rects() -> Dictionary:
	return _rects if playing and is_visible_in_tree() else {}


func _input(event: InputEvent) -> void:
	var out: Array
	if event is InputEventScreenTouch:
		out = _tracker.touch(event.index, event.position, event.pressed, _active_rects())
	elif event is InputEventScreenDrag:
		out = _tracker.drag(event.index, event.position, _active_rects())
	else:
		return
	if not out.is_empty():
		get_viewport().set_input_as_handled()
		_emit(out)


func _emit(events: Array) -> void:
	for e in events:
		var ev := InputEventAction.new()
		ev.action = e[0]
		ev.pressed = e[1]
		Input.parse_input_event(ev)
	if not events.is_empty():
		queue_redraw()


func _draw() -> void:
	if not playing:
		return
	var held: Array = _tracker.held()
	for a in _rects:
		var r: Rect2 = _rects[a]
		var c := r.get_center()
		var rad := r.size.x * 0.5
		draw_circle(c, rad, FILL_PRESSED if a in held else FILL)
		draw_arc(c, rad, 0.0, TAU, 48, OUTLINE, maxf(2.0, rad * 0.05), true)
		_draw_icon(a, c, rad)


func _draw_icon(a: String, c: Vector2, rad: float) -> void:
	var k := rad * 0.42
	match a:
		"move_left":
			_tri(c, k, Vector2.LEFT)
		"move_right":
			_tri(c, k, Vector2.RIGHT)
		"speed_up":
			_tri(c, k, Vector2.UP)
		"speed_down":
			_tri(c, k, Vector2.DOWN)
		"pause":
			var bw := k * 0.38
			draw_rect(Rect2(c.x - k * 0.55, c.y - k * 0.8, bw, k * 1.6), ICON)
			draw_rect(Rect2(c.x + k * 0.55 - bw, c.y - k * 0.8, bw, k * 1.6), ICON)
		"camera_cycle":
			draw_rect(Rect2(c.x - k * 0.9, c.y - k * 0.55, k * 1.8, k * 1.2), ICON)
			draw_rect(Rect2(c.x - k * 0.35, c.y - k * 0.8, k * 0.7, k * 0.3), ICON)
			draw_circle(c + Vector2(0, k * 0.05), k * 0.38, Color(0.25, 0.25, 0.25, 0.9))


## dir 쪽을 가리키는 삼각형
func _tri(c: Vector2, k: float, dir: Vector2) -> void:
	var side := Vector2(-dir.y, dir.x)
	var tip := c + dir * k
	var back := c - dir * k * 0.7
	draw_colored_polygon(PackedVector2Array([tip, back + side * k, back - side * k]), ICON)
