extends RefCounted
## 지도 밖 원경: 사방을 둘러싸는 고리 모양 지형, 북쪽 먼 언덕, 북동쪽 고층 아파트 실루엣,
## 나머지 방향의 저층 주택 띠.
##
## source: "game" — 실제 건물·지형 데이터가 아니다. 모양·높이·색은 게임에서 정한 Low Poly 모형이며
## 위치만 동네 방향(북쪽 나무 언덕, 북동쪽 고층 단지, 나머지 저층 주택가)을 따른다. 표기는 docs/map-license.md.
##
## - 결정적: 같은 입력이면 항상 같은 모양(시드 고정, 호출마다 새 RandomNumberGenerator).
## - 한 개의 메시(표면 하나, 재질 하나)로 합쳐 드로우콜 1개. 그림자·충돌체·매 프레임 갱신 없음.
## - 360도 고리. 바깥 가장자리는 아래로 떨어뜨린 치마(skirt)로 막아 어느 방향에서도 빈틈이 없다.
##   면은 양면 렌더링(CULL_DISABLED)이고 법선은 직접 맞춘다.
## - 지도 범위 밖에만 놓는다. 호출하는 쪽이 넘기는 map_rect는 코스 범위를 150m 넓힌 사각형이어야 한다
##   (코스 선에서 150m 이상 떨어짐을 보장). 실제 지도 건물·도로와 겹치지 않는다.
##
## 사용법(world.gd): const Backdrop = preload("res://scripts/backdrop.gd") …
##   add_child(Backdrop.create(Rect2(-150.0, -349.0, 763.0, 532.0)))
##   map_rect: Rect2(x 최소, z 최소, 너비, 깊이). x=동, z=−북 이므로 z 최소가 북쪽 끝이다.

const Terrain = preload("res://scripts/terrain.gd")
const SEED := 20261229
const RING_N := 72            # 고리 방향 분할(5도 간격)
const RING_M := 10            # 고리 바깥 방향 분할
const RING_DEPTH := 200.0     # 고리 두께(지도 범위 바깥쪽으로, m)
const RING_SKIRT_Y := -30.0   # 바깥 가장자리를 땅 아래로 내리는 높이
const RING_STEP_N := 0.45     # 이 값보다 북쪽 방향(0~1)이 높은 언덕 섹터
const RING_MAX := 130.0       # 주택 띠 최대 폭(m, 지도 범위 바깥쪽)
const HOUSE_CELL := 22.0      # 주택 격자 간격(m)
const APT_COUNT := 9          # 고층 아파트 동 수

const WALL_COLORS := [
	Color(0.93, 0.88, 0.75), Color(0.86, 0.78, 0.62), Color(0.80, 0.80, 0.78),
	Color(0.74, 0.78, 0.70), Color(0.72, 0.48, 0.36), Color(0.90, 0.90, 0.88),
]
const ROOF_COLORS := [Color(0.36, 0.24, 0.18), Color(0.42, 0.43, 0.46), Color(0.55, 0.26, 0.18)]
const APT_COLORS := [Color(0.86, 0.84, 0.80), Color(0.78, 0.76, 0.72), Color(0.88, 0.86, 0.78)]
# 지형 색(가을): 낮은 곳 노랑 흙빛 → 주황 → 짙은 초록(높은 능선)
const HILL_LOW := Color(0.80, 0.64, 0.30)
const HILL_MID := Color(0.72, 0.40, 0.18)
const HILL_TOP := Color(0.36, 0.46, 0.26)


## 실제 땅 높이(terrain.gd)만큼 통째로 들어 올린다
static func _on_terrain(mesh: ArrayMesh) -> ArrayMesh:
	if not Terrain.active:
		return mesh
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i] = Terrain.on_ground(v[i])
	arr[Mesh.ARRAY_VERTEX] = v
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


static func create(map_rect: Rect2) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := map_rect.get_center()
	var apt_zone := _apartment_zone(map_rect)
	_add_ring(st, map_rect, center, rng)
	for p in _pick_apartment_spots(apt_zone, rng):
		_add_tower(st, p, rng)
	_add_houses(st, map_rect, apt_zone, center, rng)

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "BackdropMesh"
	mi.mesh = _on_terrain(st.commit())
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED

	var root := Node3D.new()
	root.name = "Backdrop"
	root.add_child(mi)
	return root


# 북쪽 방향 정도(0 = 북쪽과 직각 이상 벗어남, 1 = 정북). d는 (x, z) 단위 방향.
static func _north_factor(d: Vector2) -> float:
	return maxf(0.0, -d.y)


# 북동쪽 아파트 구역: 지도 동쪽 끝 바깥, 북쪽 끝에 걸친 띠.
static func _apartment_zone(r: Rect2) -> Rect2:
	return Rect2(r.end.x + 25.0, r.position.y - 170.0, 190.0, 170.0)


static func _pick_apartment_spots(zone: Rect2, rng: RandomNumberGenerator) -> Array:
	var spots: Array = []
	var tries := 0
	while spots.size() < APT_COUNT and tries < 400:
		tries += 1
		var p := Vector2(
			rng.randf_range(zone.position.x, zone.end.x),
			rng.randf_range(zone.position.y, zone.end.y))
		var ok := true
		for q in spots:
			if p.distance_to(q) < 34.0:
				ok = false
				break
		if ok:
			spots.append(p)
	return spots


static func _add_tower(st: SurfaceTool, p: Vector2, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(16.0, 22.0)
	var d := rng.randf_range(12.0, 14.0)
	var h := rng.randf_range(36.0, 60.0)
	var col: Color = APT_COLORS[rng.randi() % APT_COLORS.size()]
	var base := Vector3(p.x, 0.0, p.y)
	_box(st, base, w, h, d, col, col.darkened(0.05))
	if rng.randf() < 0.4:
		_box(st, base + Vector3(0.0, h, 0.0), w * 0.45, rng.randf_range(6.0, 10.0), d * 0.6,
			col.lightened(0.03), col)


# 360도 고리 지형. 각 방향마다 지도 범위 가장자리에서 바깥으로 RING_DEPTH만큼 이어진다.
static func _add_ring(st: SurfaceTool, r: Rect2, c: Vector2, rng: RandomNumberGenerator) -> void:
	var hw := r.size.x * 0.5
	var hh := r.size.y * 0.5
	var inside := Vector3(c.x, -40.0, c.y)
	var cols := RING_N + 1
	var rows := RING_M + 1
	var pts: Array = []
	for i in range(cols):
		var th := TAU * float(i) / float(RING_N)
		var d := Vector2(cos(th), sin(th))
		# 사각형 가장자리까지 거리
		var tx := INF
		var tz := INF
		if absf(d.x) > 1e-6:
			tx = hw / absf(d.x)
		if absf(d.y) > 1e-6:
			tz = hh / absf(d.y)
		var r0 := minf(tx, tz)
		var nf := _north_factor(d)
		# 높이: 북쪽 60도 안은 언덕, 나머지는 거의 평지
		var amp := 1.0 + 30.0 * pow(maxf(0.0, nf - RING_STEP_N) / (1.0 - RING_STEP_N), 1.5)
		var noise := rng.randf_range(0.75, 1.25)
		var ridge := 0.7 + 0.3 * sin(th * 6.0 + 0.8)
		var col_pts: Array = []
		for j in range(rows):
			var t := float(j) / float(RING_M)
			var rr := r0 + RING_DEPTH * t
			var p2 := c + d * rr
			var y: float
			if j == 0:
				y = -0.6
			elif j == RING_M + 0:
				y = RING_SKIRT_Y
			else:
				y = amp * noise * ridge * smoothstep(0.0, 0.35, t) * (0.6 + 0.4 * t)
			if j == RING_M:
				y = minf(y, RING_SKIRT_Y)
			col_pts.append(Vector3(p2.x, y, p2.y))
		pts.append(col_pts)
	for i in range(RING_N):
		for j in range(RING_M):
			var a: Vector3 = pts[i][j]
			var b: Vector3 = pts[i + 1][j]
			var cc: Vector3 = pts[i + 1][j + 1]
			var dd: Vector3 = pts[i][j + 1]
			var is_skirt := j == RING_M - 1
			if is_skirt:
				var ca := _ring_color(a.y)
				_quad(st, a, b, cc, dd, ca, inside)
			else:
				_tri(st, a, b, cc, _ring_color((a.y + b.y + cc.y) / 3.0), inside)
				_tri(st, a, cc, dd, _ring_color((a.y + cc.y + dd.y) / 3.0), inside)


static func _ring_color(h: float) -> Color:
	var k := clampf(h / 60.0, 0.0, 1.0)
	if k < 0.5:
		return HILL_LOW.lerp(HILL_MID, k * 2.0)
	return HILL_MID.lerp(HILL_TOP, (k - 0.5) * 2.0)


static func _add_houses(st: SurfaceTool, r: Rect2, apt_zone: Rect2, c: Vector2,
		rng: RandomNumberGenerator) -> void:
	var outer := r.grow(RING_MAX)
	var gx := outer.position.x
	while gx < outer.end.x:
		var gz := outer.position.y
		while gz < outer.end.y:
			var cell := Vector2(gx + HOUSE_CELL * 0.5 + rng.randf_range(-4.0, 4.0),
				gz + HOUSE_CELL * 0.5 + rng.randf_range(-4.0, 4.0))
			gz += HOUSE_CELL
			if r.has_point(cell):
				continue
			if apt_zone.has_point(cell):
				continue
			var dir := (cell - c).normalized()
			if _north_factor(dir) > RING_STEP_N:
				continue
			if rng.randf() < 0.3:
				continue
			_add_house(st, cell, rng)
		gx += HOUSE_CELL


static func _add_house(st: SurfaceTool, p: Vector2, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(7.0, 11.0)
	var d := rng.randf_range(7.0, 10.0)
	var h := rng.randf_range(4.5, 7.0)
	var rh := rng.randf_range(2.5, 4.0)
	var wall: Color = WALL_COLORS[rng.randi() % WALL_COLORS.size()]
	var roof: Color = ROOF_COLORS[rng.randi() % ROOF_COLORS.size()]
	var base := Vector3(p.x, 0.0, p.y)
	_box(st, base, w, h, d, wall, wall)
	_gable(st, base, w, h, d, rh, wall, roof)


# 지붕 (용마루는 z 방향): 경사 두 면과 양쪽 박공
static func _gable(st: SurfaceTool, base: Vector3, w: float, h: float, d: float, rh: float,
		wall: Color, roof: Color) -> void:
	var hw := w * 0.5 + 0.4
	var hd := d * 0.5 + 0.4
	var yt := base.y + h
	var yr := yt + rh
	var ctr := base + Vector3(0.0, h + rh * 0.3, 0.0)
	var o := Vector3(base.x, 0.0, base.z)
	var e0 := Vector3(-hw, yt, -hd) + o
	var e1 := Vector3(-hw, yt, hd) + o
	var e2 := Vector3(hw, yt, hd) + o
	var e3 := Vector3(hw, yt, -hd) + o
	var ra := Vector3(0.0, yr, -hd) + o
	var rb := Vector3(0.0, yr, hd) + o
	_quad(st, e0, ra, rb, e1, roof, ctr)
	_quad(st, e3, e2, rb, ra, roof, ctr)
	_tri(st, e0, e3, ra, wall, ctr)
	_tri(st, e1, rb, e2, wall, ctr)


static func _box(st: SurfaceTool, base: Vector3, w: float, h: float, d: float,
		side: Color, top: Color) -> void:
	var x0 := base.x - w * 0.5
	var x1 := base.x + w * 0.5
	var z0 := base.z - d * 0.5
	var z1 := base.z + d * 0.5
	var y0 := base.y
	var y1 := base.y + h
	var ctr := Vector3(base.x, y0 + h * 0.5, base.z)
	_quad(st, Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x1, y0, z1), side, ctr)
	_quad(st, Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x0, y1, z0), Vector3(x0, y0, z0), side, ctr)
	_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x0, y1, z1), side, ctr)
	_quad(st, Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x1, y1, z0), side, ctr)
	_quad(st, Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), top, ctr)


static func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		col: Color, inside: Vector3) -> void:
	_tri(st, p0, p1, p2, col, inside)
	_tri(st, p0, p2, p3, col, inside)


# 면 하나. 법선은 면 가운데가 'inside'(물체 중심) 반대쪽을 향하게 맞춘다.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, inside: Vector3) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	var mid := (a + b + c) / 3.0
	if n.dot(mid - inside) < 0.0:
		n = -n
	for v in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)
