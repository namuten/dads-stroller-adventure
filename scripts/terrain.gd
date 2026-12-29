extends RefCounted
## 땅 높이(m, 출발점 = 0). data/terrain.json의 10m 격자를 칸마다 대각선(x+z = 일정)으로 나눈 삼각형 평면으로 읽는다.
## 지도 메시(build_map.py)와 같은 식이라 높이가 정확히 맞는다. 직선 코스(--no-map)에서는 꺼져서 늘 0.

const PATH := "res://data/terrain.json"

static var active := false
static var _loaded := false
static var _h := PackedFloat32Array()
static var _x0 := 0.0
static var _z0 := 0.0
static var _cell := 10.0
static var _nx := 0
static var _nz := 0


static func enable(on: bool) -> void:
	if on and not _loaded:
		_loaded = true
		var d = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
		if typeof(d) == TYPE_DICTIONARY and d.has("h"):
			_h = PackedFloat32Array(d.h)
			_x0 = d.x0
			_z0 = d.z0
			_cell = d.cell
			_nx = int(d.nx)
			_nz = int(d.nz)
		else:
			push_warning("terrain: %s 없음 → 평지" % PATH)
	active = on and not _h.is_empty()


static func height(x: float, z: float) -> float:
	if not active:
		return 0.0
	var u := clampf((x - _x0) / _cell, 0.0, _nx - 1.001)
	var v := clampf((z - _z0) / _cell, 0.0, _nz - 1.001)
	var i := int(u)
	var j := int(v)
	var fx := u - i
	var fz := v - j
	var k := j * _nx + i
	var b := _h[k + 1]
	var c := _h[k + _nx]
	if fx + fz <= 1.0:
		var a := _h[k]
		return a + fx * (b - a) + fz * (c - a)
	var d := _h[k + _nx + 1]
	return d + (1.0 - fx) * (c - d) + (1.0 - fz) * (b - d)


static func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, p.y + height(p.x, p.z), p.z)


## 앞(-Z)뒤로 reach만큼 떨어진 두 점의 높이 차로 구한 앞뒤 기울기(rad, 오르막이 +)
static func pitch(b: Basis, p: Vector3, reach := 1.0) -> float:
	if not active:
		return 0.0
	var f := -b.z * reach
	return atan2(height(p.x + f.x, p.z + f.z) - height(p.x - f.x, p.z - f.z), 2.0 * reach)


## 땅 기울기에 맞춰 눕힌 방향 (차·노면 표시)
static func align(b: Basis, p: Vector3, reach := 1.0) -> Basis:
	if not active:
		return b
	var r := b.x * reach
	var roll := atan2(height(p.x + r.x, p.z + r.z) - height(p.x - r.x, p.z - r.z), 2.0 * reach)
	return b * Basis(Vector3.RIGHT, pitch(b, p, reach)) * Basis(Vector3.BACK, roll)


## 지도 밖까지 덮는 땅 메시 (격자 삼각형 그대로, drop만큼 아래)
static func ground_mesh(drop: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in _nz:
		for i in _nx:
			v.append(Vector3(_x0 + i * _cell, _h[j * _nx + i] - drop, _z0 + j * _cell))
	for j in _nz - 1:
		for i in _nx - 1:
			var k := j * _nx + i
			idx.append_array([k, k + 1, k + _nx, k + 1, k + _nx + 1, k + _nx])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in v:
		st.add_vertex(p)
	for q in idx:
		st.add_index(q)
	st.generate_normals()
	return st.commit()
