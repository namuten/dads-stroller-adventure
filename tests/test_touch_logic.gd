extends SceneTree
## Run: godot --headless --path . -s tests/test_touch_logic.gd

const TouchLogic = preload("res://scripts/touch_logic.gd")
const TouchControls = preload("res://scripts/touch_controls.gd")
const UI = preload("res://scripts/ui.gd")
const Minimap = preload("res://scripts/minimap.gd")
## Jua 글꼴에 없는 기호 — 화면 문구에 쓰면 안 됨
const NO_GLYPHS := ["←", "→", "↑", "↓", "▲", "▼", "⏸", "·"]

const MOVE := ["move_left", "move_right", "speed_up", "speed_down"]

var _failures := 0


func _initialize() -> void:
	test_layout_phone()
	test_layout_tablet()
	test_hit()
	test_press_release()
	test_two_fingers()
	test_slide_out_releases()
	test_slide_onto_other_button()
	test_release_all()
	test_same_action_two_fingers()
	test_js_bool()
	await test_node_fills_screen()
	var tc = TouchControls.new()
	root.add_child(tc)
	await process_frame  # 노드가 트리에 들어간 뒤 (_initialize 시점엔 아직 아님)
	tc.size = Vector2(1560, 720)
	tc.set_playing(true)
	test_node_press_sets_action(tc)
	test_release_on_focus_out(tc)
	test_no_events_when_idle(tc)
	test_hidden_buttons_ignore_touch(tc)
	tc.queue_free()
	await test_ui_touch_texts()
	await test_rotate_hint()
	test_minimap_text_scale()
	if _failures == 0:
		print("ALL PASS")
	quit(1 if _failures > 0 else 0)


func _check_layout(view: Vector2, expected_d: float, label: String) -> void:
	var r: Dictionary = TouchLogic.layout(view, 2.0 / 3.0)
	for a in TouchLogic.BUTTONS:
		_true(r.has(a), "%s: has %s" % [label, a])
	for a in MOVE:
		var rect: Rect2 = r[a]
		_true(rect.position.x >= 0.0 and rect.end.x <= view.x * 2.0 / 3.0 + 0.001, "%s: %s inside main area" % [label, a])
		_true(rect.position.y >= 0.0 and rect.end.y <= view.y + 0.001, "%s: %s inside view" % [label, a])
		_near(rect.size.x, expected_d, "%s: %s diameter" % [label, a])
	var names: Array = TouchLogic.BUTTONS
	for i in names.size():
		for j in range(i + 1, names.size()):
			_true(not (r[names[i]] as Rect2).intersects(r[names[j]]), "%s: %s/%s no overlap" % [label, names[i], names[j]])


func test_layout_phone() -> void:
	_check_layout(Vector2(1560, 720), 129.6, "phone")


func test_layout_tablet() -> void:
	_check_layout(Vector2(1280, 960), 160.0, "tablet")


func _rects() -> Dictionary:
	return TouchLogic.layout(Vector2(1560, 720), 2.0 / 3.0)


func _c(rects: Dictionary, a: String) -> Vector2:
	return (rects[a] as Rect2).get_center()


func test_hit() -> void:
	var r := _rects()
	_eq(TouchLogic.hit(r, _c(r, "move_left")), "move_left", "hit center")
	_eq(TouchLogic.hit(r, (r["move_left"] as Rect2).position + Vector2(1, 1)), "", "corner is outside circle")


func test_press_release() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	_eq(t.touch(0, _c(r, "speed_up"), true, r), [["speed_up", true]], "press")
	_eq(t.touch(0, _c(r, "speed_up"), false, r), [["speed_up", false]], "release")


func test_two_fingers() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	_eq(t.touch(0, _c(r, "speed_up"), true, r), [["speed_up", true]], "finger0")
	_eq(t.touch(1, _c(r, "move_left"), true, r), [["move_left", true]], "finger1")
	var h: Array = t.held()
	_true(h.has("speed_up") and h.has("move_left") and h.size() == 2, "held both: %s" % [h])


func test_slide_out_releases() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	t.touch(0, _c(r, "speed_down"), true, r)
	_eq(t.drag(0, Vector2(700, 300), r), [["speed_down", false]], "slide out")
	_eq(t.held(), [], "nothing held")


func test_slide_onto_other_button() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	t.touch(0, _c(r, "speed_up"), true, r)
	_eq(t.drag(0, _c(r, "speed_down"), r), [["speed_up", false]], "slide onto other")
	_eq(t.drag(0, _c(r, "speed_down") + Vector2(2, 0), r), [], "still no press")
	_eq(t.held(), [], "nothing held after slide")


func test_release_all() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	t.touch(0, _c(r, "speed_up"), true, r)
	t.touch(1, _c(r, "move_right"), true, r)
	var ev: Array = t.release_all()
	_true(ev.size() == 2 and ev.has(["speed_up", false]) and ev.has(["move_right", false]), "release_all: %s" % [ev])
	_eq(t.held(), [], "held empty")
	_eq(t.release_all(), [], "second release_all empty")


func test_same_action_two_fingers() -> void:
	var r := _rects()
	var t = TouchLogic.Tracker.new()
	_eq(t.touch(0, _c(r, "speed_up"), true, r), [["speed_up", true]], "first finger press")
	_eq(t.touch(1, _c(r, "speed_up"), true, r), [], "second finger no extra press")
	_eq(t.touch(0, _c(r, "speed_up"), false, r), [], "first finger lift: no release")
	_eq(t.touch(1, _c(r, "speed_up"), false, r), [["speed_up", false]], "last finger lift: release")


## JavaScriptBridge.eval은 JS true를 int 1로 돌려준다 (웹 실측 2026-12-14)
func test_js_bool() -> void:
	_eq(TouchLogic.js_bool(1), true, "js 1")
	_eq(TouchLogic.js_bool(true), true, "js true")
	_eq(TouchLogic.js_bool(0), false, "js 0")
	_eq(TouchLogic.js_bool(false), false, "js false")
	_eq(TouchLogic.js_bool(null), false, "js null")
	_eq(TouchLogic.js_bool("true"), false, "js string")


## main처럼 CanvasLayer 아래에 크기 지정 없이 붙이면 화면 전체를 덮어야 한다 (버튼 배치 기준)
func test_node_fills_screen() -> void:
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var tc = TouchControls.new()
	layer.add_child(tc)
	await process_frame
	_eq(tc.size, root.get_visible_rect().size, "node fills screen under CanvasLayer")
	_eq(tc._rects, TouchLogic.layout(root.get_visible_rect().size, tc.main_ratio), "layout uses screen size")
	layer.queue_free()


func _touch(tc, a: String, pressed: bool, index := 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = _c(_rects(), a)
	ev.pressed = pressed
	tc._input(ev)
	Input.flush_buffered_events()


func test_node_press_sets_action(tc) -> void:
	_touch(tc, "speed_up", true)
	_true(Input.is_action_pressed("speed_up"), "node: speed_up pressed")
	_touch(tc, "speed_up", false)
	_true(not Input.is_action_pressed("speed_up"), "node: speed_up released")


func test_release_on_focus_out(tc) -> void:
	_touch(tc, "speed_down", true)
	_true(Input.is_action_pressed("speed_down"), "node: speed_down pressed")
	tc.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	Input.flush_buffered_events()
	_true(not Input.is_action_pressed("speed_down"), "node: speed_down released on focus out")


## 이벤트가 _unhandled_input까지 내려오는지 보는 탐지 노드
## (Viewport.is_input_handled()는 push_input 뒤 항상 true라 쓸 수 없음)
class Probe:
	extends Node
	var seen := 0

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			seen += 1


func _push_touch(vp: Viewport, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	vp.push_input(ev)
	Input.flush_buffered_events()


func test_no_events_when_idle(tc) -> void:
	var vp: Viewport = tc.get_viewport()
	var probe := Probe.new()
	root.add_child(probe)
	_push_touch(vp, Vector2(700, 300), true)
	for a in TouchLogic.BUTTONS:
		_true(not Input.is_action_pressed(a), "idle: %s not pressed" % a)
	_eq(probe.seen, 1, "idle: touch outside buttons reaches _unhandled_input")
	_push_touch(vp, Vector2(700, 300), false)
	# 대조: 버튼 위 터치는 처리됨으로 표시돼 내려가지 않는다
	probe.seen = 0
	_push_touch(vp, _c(_rects(), "speed_up"), true)
	_eq(probe.seen, 0, "button touch is handled")
	_push_touch(vp, _c(_rects(), "speed_up"), false)
	probe.queue_free()


func test_hidden_buttons_ignore_touch(tc) -> void:
	tc.set_playing(false)
	_touch(tc, "move_left", true)
	_true(not Input.is_action_pressed("move_left"), "hidden: move_left ignored")
	_touch(tc, "move_left", false)
	tc.set_playing(true)


func _no_glyphs(text: String, label: String) -> void:
	for g in NO_GLYPHS:
		_true(not g in text, "%s: no '%s' in %s" % [label, g, text])


func test_ui_touch_texts() -> void:
	var ui = UI.new()
	root.add_child(ui)
	await process_frame
	ui.show_start()
	_true("A/D" in ui._body.text, "pc start text has keys")
	ui.set_touch_mode(true)
	_true(ui.visible, "panel still shown after touch mode")
	_true(not "A/D" in ui._body.text and not "ESC" in ui._body.text, "touch start text has no keys: %s" % ui._body.text)
	_true("버튼" in ui._body.text, "touch start text mentions buttons")
	_eq(ui._hint.text, "버튼을 눌러요", "touch start hint")
	_eq(ui._hint.get_theme_font_size("font_size"), 24, "touch hint size")
	_eq(ui._body.get_theme_font_size("font_size"), 26, "touch body size")
	_no_glyphs(ui._body.text + ui._hint.text, "start")
	ui.show_pause()
	_eq(ui._hint.text, "", "touch pause hint")
	ui.show_fail("x", 1)
	_eq(ui._hint.text, "", "touch fail hint")
	ui.show_success(1, 1, 3, 1.0)
	_eq(ui._hint.text, "", "touch success hint")
	ui.queue_free()


func test_rotate_hint() -> void:
	var ui = UI.new()
	root.add_child(ui)
	await process_frame
	ui.show_pause()
	ui.show_rotate_hint(true)
	var hint: Control = ui._rotate
	_true(hint.is_visible_in_tree(), "rotate hint shown")
	_eq(hint.get_node("Label").text, "휴대폰을 가로로 돌려 주세요", "rotate hint text")
	_eq(hint.get_node("Label").get_theme_font_size("font_size"), 40, "rotate hint size")
	_no_glyphs(hint.get_node("Label").text, "rotate")
	ui.hide_panel()
	_true(hint.is_visible_in_tree(), "rotate hint independent of panel")
	ui.show_rotate_hint(false)
	_true(not hint.visible, "rotate hint hidden")
	ui.queue_free()


func test_minimap_text_scale() -> void:
	var mm = Minimap.new()
	_near(mm.text_scale, 1.0, "minimap text_scale default")
	mm.free()


func _near(a: float, b: float, label: String) -> void:
	if absf(a - b) > 0.01:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, b, a])


func _eq(a, b, label: String) -> void:
	if a != b:
		_failures += 1
		printerr("FAIL: %s — expected %s, got %s" % [label, b, a])


func _true(c: bool, label: String) -> void:
	if not c:
		_failures += 1
		printerr("FAIL: " + label)
