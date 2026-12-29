extends Control
## 미니맵: 북쪽이 위. 주변 도로·학교·등원길(지나온 부분은 진하게)·횡단보도 신호·도착지와 현재 위치를 그린다.

const FONT := preload("res://assets/fonts/Jua-Regular.ttf")
const UI := preload("res://scripts/ui.gd")
const MARGIN := 14.0
const BG := Color(0.95, 0.94, 0.9)
const ROAD := Color(1, 1, 1)
const ROAD_EDGE := Color(0.8, 0.79, 0.75)
const ROUTE := Color(0.3, 0.55, 0.95, 0.45)
const WALKED := Color(0.2, 0.45, 0.95)
const GINKGO := Color(1.0, 0.78, 0.15)
const SCHOOL := Color(0.86, 0.8, 0.68)
const PLAYER := Color(0.95, 0.25, 0.25)

var course
var player: Node3D
var crosswalks: Array = []
var _route := PackedVector2Array()
var _extra_credit := UI.extra_credit()
## 출처·북쪽 글자 배율 (터치 모드에서 main이 키움)
var text_scale := 1.0:
	set(v):
		text_scale = v
		queue_redraw()
var _min := Vector2.ZERO
var _max := Vector2.ONE


## 영역(min~max, x = 동, y = z)을 size 안에 여백 margin으로 비율 유지·가운데 정렬
static func fit(p_min: Vector2, p_max: Vector2, size: Vector2, margin: float) -> Transform2D:
	var span := (p_max - p_min).max(Vector2(1, 1))
	var avail := size - Vector2(margin, margin) * 2.0
	var sc := minf(avail.x / span.x, avail.y / span.y)
	var origin := Vector2(margin, margin) + (avail - span * sc) / 2.0 - p_min * sc
	return Transform2D(Vector2(sc, 0), Vector2(0, sc), origin)


func setup(p_course, p_player: Node3D, p_crosswalks: Array) -> void:
	course = p_course
	player = p_player
	crosswalks = p_crosswalks
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := 0.0
	while s <= course.length:
		var p: Vector3 = course.position_at(s)
		_route.append(Vector2(p.x, p.z))
		s += 2.0
	var e: Vector3 = course.position_at(course.length)
	_route.append(Vector2(e.x, e.z))
	_min = _route[0]
	_max = _route[0]
	for q in _route:
		_min = _min.min(q)
		_max = _max.max(q)
	var pad := Vector2(60, 60) if player and player.get("roam") else Vector2(25, 25)
	_min -= pad
	_max += pad


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if course == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	var t := fit(_min, _max, size, MARGIN)
	var sc := t.x.x
	var ctx: Dictionary = course.map_context
	for m in ctx.get("landmarks", []):
		var poly := PackedVector2Array()
		for q in m.poly:
			poly.append(t * Vector2(q[0], q[1]))
		if poly.size() >= 3:
			draw_colored_polygon(poly, SCHOOL)
			var c := Vector2.ZERO
			for q in poly:
				c += q
			_label(c / poly.size(), m.name, 13, Color(0.45, 0.38, 0.28))
	for r in ctx.get("roads", []):
		var line := PackedVector2Array()
		for q in r.pts:
			line.append(t * Vector2(q[0], q[1]))
		draw_polyline(line, ROAD_EDGE, maxf(2.0, r.w * sc + 2.0))
	for r in ctx.get("roads", []):
		var line2 := PackedVector2Array()
		for q in r.pts:
			line2.append(t * Vector2(q[0], q[1]))
		draw_polyline(line2, ROAD, maxf(1.5, r.w * sc))
	# 등원길: 은행나무 구간은 노랗게, 지나온 길은 진하게
	var pts := PackedVector2Array()
	for q in _route:
		pts.append(t * q)
	draw_polyline(pts, ROUTE, 4.0, true)
	for sec in course.sections_of("ginkgo"):
		draw_polyline(_part(t, sec.from, sec.to), GINKGO, 4.0, true)
	var ps: float = player.s if player else 0.0
	var walked: float = player.best_s if player and player.get("roam") else ps
	if walked > 0.5:
		draw_polyline(_part(t, 0.0, walked), WALKED, 4.0, true)
	for cw in crosswalks:
		var p: Vector3 = course.position_at((cw.section.from + cw.section.to) / 2.0)
		var col := Color(0.5, 0.5, 0.5)
		if cw.light == cw.Light.RED:
			col = Color(0.95, 0.2, 0.15)
		elif cw.light == cw.Light.GREEN:
			col = Color(0.2, 0.85, 0.35)
		draw_circle(t * Vector2(p.x, p.z), 5.0, col)
	var start: Vector3 = course.position_at(0.0)
	var goal: Vector3 = course.position_at(course.length)
	draw_circle(t * Vector2(start.x, start.z), 5.0, Color(0.35, 0.35, 0.35))
	draw_circle(t * Vector2(goal.x, goal.z), 7.0, Color(1.0, 0.5, 0.2))
	_label(t * Vector2(goal.x, goal.z) + Vector2(0, -12), "다솔어린이집", 14, Color(0.85, 0.35, 0.1))
	# 현재 위치: 진행 방향 화살표
	if player:
		var pp: Vector3 = player.global_position
		var f: Vector3 = -player.global_transform.basis.z
		var c := (t * Vector2(pp.x, pp.z)).clamp(Vector2(10, 10), size - Vector2(10, 10))
		var d := Vector2(f.x, f.z).normalized()
		var n := Vector2(-d.y, d.x)
		draw_circle(c, 9.0, Color(1, 1, 1))
		draw_colored_polygon(PackedVector2Array([c + d * 9.0, c - d * 6.0 + n * 6.0, c - d * 3.0, c - d * 6.0 - n * 6.0]), PLAYER)
	# 북쪽 표시: 웹 글꼴에 화살표 글자(↑)가 없어 □로 보이므로 화살표는 직접 그린다
	var grey := Color(0.4, 0.4, 0.4)
	var k := text_scale
	var fs := int(round(11 * k))
	var base := Vector2(8, size.y - 6)
	draw_string(FONT, base, "N", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, grey)
	var ax := base.x + FONT.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 6.0 * k
	draw_line(Vector2(ax, base.y), Vector2(ax, base.y - 8.0 * k), grey, 1.5 * k)
	draw_colored_polygon(PackedVector2Array([Vector2(ax, base.y - 10.0 * k), Vector2(ax - 3.5 * k, base.y - 5.5 * k), Vector2(ax + 3.5 * k, base.y - 5.5 * k)]), grey)
	if course.is_map:
		# ©도 웹 글꼴에 없어서 직접 그린다
		UI.draw_copyright(self, Vector2(ax + 16.0 * k, base.y - 4.0 * k), 5.0 * k, grey)
		draw_string(FONT, Vector2(ax + 25.0 * k, base.y), "OpenStreetMap contributors", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, grey)
		if _extra_credit != "":
			draw_string(FONT, Vector2(base.x, base.y - 14.0 * k), _extra_credit, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, grey)


func _part(t: Transform2D, a: float, b: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var s := a
	while s < b:
		var p: Vector3 = course.position_at(s)
		out.append(t * Vector2(p.x, p.z))
		s += 2.0
	var e: Vector3 = course.position_at(b)
	out.append(t * Vector2(e.x, e.z))
	return out


func _label(pos: Vector2, text: String, fs: int, col: Color) -> void:
	var w := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string_outline(FONT, pos - Vector2(w / 2.0, -fs / 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(1, 1, 1, 0.9))
	draw_string(FONT, pos - Vector2(w / 2.0, -fs / 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
