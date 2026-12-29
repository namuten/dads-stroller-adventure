extends RefCounted
## 걷는 길(코스) 모델. data/course.json의 중심선·단면·구간을 읽어 s(출발점부터 거리)와
## offset(진행 방향 오른쪽 +)을 월드 좌표로 바꾼다. 데이터가 없으면 예전 직선 코스로 대체한다.
## 좌표: x = 동, z = −북, y = 위 (Godot).

const LaneLogic = preload("res://scripts/lane_logic.gd")
const Terrain = preload("res://scripts/terrain.gd")
const SIDEWALK_Y := 0.15
const APPROACH := 20.0  # 14m/s에서 6m/s²로 멈추는 거리 16.3m보다 길게

var length := 0.0
var is_map := false
var cross_paths: Array = []
var kindergarten: Dictionary = {}
## 미니맵용 주변 도로·랜드마크 {roads: [{pts, w}], landmarks: [{name, poly}]}
var map_context: Dictionary = {}
var source := ""

var _pts := PackedVector2Array()
var _cum := PackedFloat32Array()
var _tan := PackedVector2Array()   # 꼭짓점 접선 (앞뒤 변 방향 평균)
var _cross: Array = []
var _sections: Array = []


static func straight(p_length := 600.0):
	Terrain.enable(false)
	var c = new()
	c.length = p_length
	c._set_points([Vector2(0, 0), Vector2(0, -p_length)])
	c._cross = [{"from": 0.0, "to": p_length, "lanes": [-3.0, -1.5, 0.0, 3.2], "road": [2.0, 10.0],
		"sidewalk": [-5.0, 2.0], "car_lanes": [{"offset": 4.0, "dir": 1}, {"offset": 8.0, "dir": 1}]}]
	c._sections = [{"from": 0.0, "to": p_length, "type": "ginkgo", "signal": false, "inferred": false}]
	c.kindergarten = {"x": -1.5, "z": -p_length, "yaw": 0.0}
	return c


static func load_or_straight(path: String):
	if not FileAccess.file_exists(path):
		push_warning("course: %s 없음 → 직선 코스" % path)
		return straight()
	var json := JSON.new()
	var data = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if typeof(data) != TYPE_DICTIONARY or not data.has("points") or not data.has("cross") \
			or not data.has("sections") or data.points.size() < 2 or data.cross.is_empty():
		push_warning("course: %s 형식 오류 → 직선 코스" % path)
		return straight()
	var c = new()
	var pts := PackedVector2Array()
	for p in data.points:
		pts.append(Vector2(p[0], p[1]))
	c._set_points(pts)
	c.length = c._cum[c._cum.size() - 1]
	c._cross = data.cross
	c._sections = data.sections
	c.cross_paths = data.get("cross_paths", [])
	c.kindergarten = data.get("kindergarten", {})
	c.map_context = data.get("map", {})
	c.source = data.get("source", "")
	c.is_map = true
	Terrain.enable(path.begins_with("res://data/"))  # 시험용 코스(fixtures)는 평지
	return c


func _set_points(pts: PackedVector2Array) -> void:
	_pts = pts
	_cum.resize(pts.size())
	_cum[0] = 0.0
	for i in range(1, pts.size()):
		_cum[i] = _cum[i - 1] + pts[i].distance_to(pts[i - 1])
	_tan.resize(pts.size())
	for i in pts.size():
		var a := pts[maxi(i - 1, 0)]
		var b := pts[mini(i + 1, pts.size() - 1)]
		var d_in := (pts[i] - a).normalized() if i > 0 else Vector2.ZERO
		var d_out := (b - pts[i]).normalized() if i < pts.size() - 1 else Vector2.ZERO
		_tan[i] = (d_in + d_out).normalized()


## s가 속한 변 인덱스 i (pts[i]..pts[i+1])와 변 안 비율 t
func _locate(s: float) -> Vector2:
	s = clampf(s, 0.0, length if length > 0.0 else _cum[_cum.size() - 1])
	var lo := 0
	var hi := _cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	var seg := _cum[hi] - _cum[lo]
	return Vector2(lo, (s - _cum[lo]) / seg if seg > 0.0 else 0.0)


func _fwd2(s: float) -> Vector2:
	var l := _locate(s)
	var i := int(l.x)
	return _tan[i].lerp(_tan[i + 1], l.y).normalized()


func position_at(s: float, offset := 0.0) -> Vector3:
	var l := _locate(s)
	var i := int(l.x)
	var p := _pts[i].lerp(_pts[i + 1], l.y)
	var f := _fwd2(s)
	var r := Vector2(-f.y, f.x)
	p += r * offset
	return Vector3(p.x, Terrain.height(p.x, p.y), p.y)


## 월드 좌표 p에서 가장 가까운 길 위의 점 → Vector2(s, 오른쪽으로 벗어난 거리). 자유 이동용.
## near_s를 주면 그 앞뒤 window(m)만 찾는다(매 프레임용).
func project(p: Vector3, near_s := -1.0, window := 40.0) -> Vector2:
	var q := Vector2(p.x, p.z)
	var from := 0
	var to := _pts.size() - 1
	if near_s >= 0.0:
		from = int(_locate(near_s - window).x)
		to = int(_locate(near_s + window).x) + 1
	var best := INF
	var best_s := 0.0
	for i in range(from, to):
		var ab := _pts[i + 1] - _pts[i]
		var l2 := ab.length_squared()
		var t := clampf((q - _pts[i]).dot(ab) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
		var d := q.distance_squared_to(_pts[i] + ab * t)
		if d < best:
			best = d
			best_s = lerpf(_cum[i], _cum[i + 1], t)
	return Vector2(best_s, (p - position_at(best_s)).dot(right_at(best_s)))


func forward_at(s: float) -> Vector3:
	var f := _fwd2(s)
	return Vector3(f.x, 0.0, f.y)


func right_at(s: float) -> Vector3:
	var f := _fwd2(s)
	return Vector3(-f.y, 0.0, f.x)


func basis_at(s: float) -> Basis:
	var f := forward_at(s)
	return Basis(right_at(s), Vector3.UP, -f)


func cross_at(s: float) -> Dictionary:
	for e in _cross:
		if s >= e.from and s <= e.to:
			return e
	return _cross[0] if s < 0.0 else _cross[_cross.size() - 1]


func lane_offset_at(s: float, lane: int) -> float:
	return LaneLogic.lane_offset(cross_at(s), lane, s)


func section_at(s: float) -> Dictionary:
	for e in _sections:
		if s >= e.from and s <= e.to:
			return e
	return _sections[_sections.size() - 1]


func sections() -> Array:
	return _sections


func sections_of(type: String) -> Array:
	return _sections.filter(func(e): return e.type == type)


## 횡단보도 섹션 앞 APPROACH m ~ 섹션 끝이면 그 섹션 인덱스, 아니면 -1
func in_crosswalk_approach(s: float) -> int:
	for i in _sections.size():
		var e: Dictionary = _sections[i]
		if e.type == "crosswalk" and s >= e.from - APPROACH and s <= e.to:
			return i
	return -1


## 땅(position_at의 y) 위로 인도 턱이 올라온 높이
func ground_y(s: float, offset: float) -> float:
	var e := cross_at(s)
	var w = e.get("sidewalk")
	if w != null and offset >= w[0] and offset <= w[1]:
		return SIDEWALK_Y
	return 0.0
