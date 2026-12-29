extends Control
## 시작 / 일시정지 / 성공 / 실패 패널. 버튼(또는 Enter·Space) → primary_pressed(action).

signal primary_pressed(action: String)

const BG := Color(1.0, 0.97, 0.88)
const ACCENT := Color(1.0, 0.62, 0.2)
const TEXT := Color(0.3, 0.22, 0.15)

var action := ""

var _dim: ColorRect
var _panel: PanelContainer
var _title: Label
var _body: Label
var _credit: Control
var _credit_extra: Label
## 실제 지도 코스면 시작·도착 패널에 OSM 출처를 표시 (main이 설정)
var map_credit := false
## 출처 문구 "Map data © OpenStreetMap contributors". 웹 글꼴(Jua)에 © 글자가 없어 □로 보이므로 ©는 직접 그린다
const CREDIT_PRE := "Map data"
const CREDIT_POST := "OpenStreetMap contributors"
## OSM 외 추가 출처(국토부 건물 등) — mesh_input.py가 쓰는 data/map_credit.json {"extra": "..."}
const CREDIT_EXTRA_PATH := "res://data/map_credit.json"
const FONT := preload("res://assets/fonts/Jua-Regular.ttf")
var _button: Button
var _hint: Label
## 터치 모드(휴대폰·태블릿): 키 설명 대신 버튼 설명, 작은 글자를 키움 (main이 설정)
var touch_mode := false
var _last_show := Callable()
## 세로 화면 안내 막 — 패널과 별개 (패널을 숨겨도 남도록 자체 CanvasLayer 위)
var _rotate: ColorRect


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_dim = ColorRect.new()
	_dim.color = Color(0.1, 0.08, 0.05, 0.35)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = BG
	sb.set_corner_radius_all(24)
	sb.set_content_margin_all(36)
	sb.border_color = ACCENT
	sb.set_border_width_all(4)
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 12
	_panel.add_theme_stylebox_override("panel", sb)
	_panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	_panel.add_child(box)

	_title = _label(46, ACCENT.darkened(0.2))
	box.add_child(_title)
	_body = _label(22, TEXT)
	box.add_child(_body)

	_button = Button.new()
	_button.custom_minimum_size = Vector2(240, 60)
	_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button.add_theme_font_size_override("font_size", 26)
	_button.add_theme_color_override("font_color", Color.WHITE)
	_button.add_theme_color_override("font_hover_color", Color.WHITE)
	_button.add_theme_color_override("font_focus_color", Color.WHITE)
	_button.add_theme_color_override("font_pressed_color", Color.WHITE)
	for state in ["normal", "hover", "pressed", "focus"]:
		var b := StyleBoxFlat.new()
		b.bg_color = ACCENT if state == "normal" or state == "focus" else (ACCENT.lightened(0.15) if state == "hover" else ACCENT.darkened(0.15))
		b.set_corner_radius_all(30)
		b.set_content_margin_all(12)
		_button.add_theme_stylebox_override(state, b)
	_button.pressed.connect(func() -> void: primary_pressed.emit(action))
	box.add_child(_button)

	_hint = _label(16, TEXT.lightened(0.35))
	box.add_child(_hint)
	_credit = _credit_row(13, TEXT.lightened(0.45))
	box.add_child(_credit)
	_credit_extra = _label(13, TEXT.lightened(0.45))
	_credit_extra.text = extra_credit()
	box.add_child(_credit_extra)
	_build_rotate_hint()
	hide_panel()


func _build_rotate_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_rotate = ColorRect.new()
	_rotate.color = Color(0.1, 0.08, 0.05, 0.85)
	_rotate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate.mouse_filter = Control.MOUSE_FILTER_STOP
	_rotate.visible = false
	layer.add_child(_rotate)
	var label := _label(40, BG)
	label.name = "Label"
	label.text = "휴대폰을 가로로 돌려 주세요"
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rotate.add_child(label)


## 세로로 들었을 때 전체 화면 안내 (터치 모드에서 main이 부름)
func show_rotate_hint(v: bool) -> void:
	_rotate.visible = v


func show_start() -> void:
	_last_show = show_start
	var controls := "왼쪽 버튼 방향 돌리기 / 오른쪽 버튼 앞뒤로 걷기\n버튼을 놓으면 멈춰요" if touch_mode \
		else "W/S 앞뒤로 걷기 / A/D 방향 돌리기\nC 시점 바꾸기 / ESC 일시정지"
	_show("start", "아빠의 등원 작전",
		"딸을 유모차에 태우고 다솔어린이집까지!\n동네를 자유롭게 돌아다녀도 돼요\n\n은행 열매와 장애물은 피하고\n차와 부딪히면 안 돼요\n횡단보도는 초록불에 건너요\n\n" + controls,
		"시작하기", "버튼을 눌러요" if touch_mode else "Enter / Space")


func show_pause() -> void:
	_last_show = show_pause
	_show("resume", "일시정지", "잠깐 쉬어 갈까요?", "계속하기", "" if touch_mode else "ESC")


func show_success(score: int, safety: int, max_safety: int, seconds: float) -> void:
	_last_show = show_success.bind(score, safety, max_safety, seconds)
	_show("restart", "다솔어린이집 도착!",
		"딸이 무사히 등원했어요\n\n점수 %d\n남은 안전 %d/%d\n걸린 시간 %.1f초" % [score, safety, max_safety, seconds],
		"다시 하기", "" if touch_mode else "Enter / R")


func show_fail(reason: String, score: int) -> void:
	_last_show = show_fail.bind(reason, score)
	_show("restart", "앗, 실패!", "%s\n\n점수 %d" % [reason, score], "다시 도전하기", "" if touch_mode else "Enter / R")


## 터치 모드: 문구를 터치용으로, 작은 글자를 휴대폰에서 읽히게 키운다(힌트 16→24, 출처 13→20, 본문 22→26).
## 떠 있는 패널도 바로 갱신한다.
func set_touch_mode(v: bool) -> void:
	if touch_mode == v:
		return
	touch_mode = v
	var credit_size := 20 if v else 13
	_hint.add_theme_font_size_override("font_size", 24 if v else 16)
	_body.add_theme_font_size_override("font_size", 26 if v else 22)
	_credit_extra.add_theme_font_size_override("font_size", credit_size)
	var idx := _credit.get_index()
	var box := _credit.get_parent()
	_credit.queue_free()
	box.remove_child(_credit)
	_credit = _credit_row(credit_size, TEXT.lightened(0.45))
	box.add_child(_credit)
	box.move_child(_credit, idx)
	_credit.visible = map_credit and action in ["start", "restart"]
	if visible and _last_show.is_valid():
		_last_show.call()


func hide_panel() -> void:
	visible = false
	action = ""
	_last_show = Callable()


func _show(p_action: String, title: String, body: String, button: String, hint: String) -> void:
	action = p_action
	_title.text = title
	_body.text = body
	_button.text = button
	_hint.text = hint
	_credit.visible = map_credit and p_action in ["start", "restart"]
	_credit_extra.visible = _credit.visible and _credit_extra.text != ""
	visible = true
	_button.grab_focus()
	# 살짝 튀어나오는 등장 연출
	_panel.pivot_offset = _panel.size / 2.0
	_panel.scale = Vector2(0.85, 0.85)
	create_tween().tween_property(_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _credit_row(size: int, color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	var pre := _label(size, color)
	pre.text = CREDIT_PRE
	row.add_child(pre)
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(size, size)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.draw.connect(func() -> void: draw_copyright(mark, mark.size / 2.0, size * 0.48, color))
	row.add_child(mark)
	var post := _label(size, color)
	post.text = CREDIT_POST
	row.add_child(post)
	return row


## 추가 출처 문구 (파일 없으면 "")
static func extra_credit() -> String:
	if not FileAccess.file_exists(CREDIT_EXTRA_PATH):
		return ""
	var d = JSON.parse_string(FileAccess.get_file_as_string(CREDIT_EXTRA_PATH))
	return str(d.get("extra", "")) if d is Dictionary else ""


## © 기호: 원 + 가운데 c (글꼴에 © 글자가 없어서). 미니맵에서도 쓴다
static func draw_copyright(ci: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	ci.draw_arc(center, r, 0.0, TAU, 32, color, maxf(1.0, r * 0.16), true)
	var fs := int(round(r * 1.5))
	var w := FONT.get_string_size("c", HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	ci.draw_string(FONT, center + Vector2(-w.x / 2.0, FONT.get_ascent(fs) * 0.42 + 0.5), "c", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
