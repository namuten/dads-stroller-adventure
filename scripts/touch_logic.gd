extends RefCounted
## 터치 버튼 배치·판정·손가락 추적 (순수 로직, 노드 의존 없음).
## 화면 노드는 touch_controls.gd.

const BUTTONS := ["move_left", "move_right", "speed_up", "speed_down", "pause", "camera_cycle"]


## 동작 이름 → 버튼 원의 외접 정사각형. 크기는 화면 짧은 변 기준(손가락 크기).
static func layout(view: Vector2, main_ratio: float) -> Dictionary:
	var short_side := minf(view.x, view.y)
	var d := clampf(short_side * 0.18, 96.0, 160.0)
	var m := short_side * 0.04
	var w := view.x * main_ratio
	var small := d * 0.6
	return {
		"move_left": Rect2(m, view.y - m - d, d, d),
		"move_right": Rect2(m * 1.5 + d, view.y - m - d, d, d),
		"speed_down": Rect2(w - m - d, view.y - m - d, d, d),
		"speed_up": Rect2(w - m - d, view.y - m * 1.5 - 2.0 * d, d, d),
		"pause": Rect2(m, m, small, small),
		"camera_cycle": Rect2(m * 1.5 + small, m, small, small),
	}


## 원 안(중심 거리 ≤ 반지름)이면 동작 이름, 아니면 "".
static func hit(rects: Dictionary, pos: Vector2) -> String:
	for a in rects:
		var r: Rect2 = rects[a]
		if pos.distance_to(r.get_center()) <= r.size.x * 0.5:
			return a
	return ""


## JavaScriptBridge.eval 결과를 bool로. 웹에서 JS true는 int 1로 온다(1 == true는 false라 직접 비교하면 안 됨).
static func js_bool(v) -> bool:
	return (typeof(v) == TYPE_BOOL or typeof(v) == TYPE_INT) and bool(v)


## 손가락(index)별 소유 버튼 추적. 손가락 하나는 처음 누른 버튼만 소유하고,
## 버튼 밖으로 나가면 그 버튼을 뗀 뒤 다른 버튼을 누르지 않는다.
## 반환값은 내보낼 이벤트 [[action, pressed], ...].
class Tracker:
	extends RefCounted

	const Logic = preload("res://scripts/touch_logic.gd")

	var _owner := {}  # index → action
	var _count := {}  # action → 누르고 있는 손가락 수

	func touch(index: int, pos: Vector2, pressed: bool, rects: Dictionary) -> Array:
		var out := _drop(index)
		if pressed:
			var a: String = Logic.hit(rects, pos)
			if a != "":
				_owner[index] = a
				_count[a] = int(_count.get(a, 0)) + 1
				if _count[a] == 1:
					out.append([a, true])
		return out

	func drag(index: int, pos: Vector2, rects: Dictionary) -> Array:
		if not _owner.has(index):
			return []
		if Logic.hit(rects, pos) == _owner[index]:
			return []
		return _drop(index)

	func release_all() -> Array:
		var out := []
		for a in _count:
			if _count[a] > 0:
				out.append([a, false])
		_owner.clear()
		_count.clear()
		return out

	func held() -> Array:
		var out := []
		for a in _count:
			if _count[a] > 0:
				out.append(a)
		return out

	func _drop(index: int) -> Array:
		if not _owner.has(index):
			return []
		var a: String = _owner[index]
		_owner.erase(index)
		_count[a] = int(_count.get(a, 0)) - 1
		if _count[a] <= 0:
			_count.erase(a)
			return [[a, false]]
		return []
