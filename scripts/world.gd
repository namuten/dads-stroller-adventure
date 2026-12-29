extends Node3D
## 고정 코스 생성: 건물벽 | 인도(보도블록) | 연석 | 차도(아스팔트, 차선) | 건너편 인도/건물
## 차도는 Area3D(road_zone)로 플레이어 레이어만 감지 → player_entered_road (직선 대체에서만).
## course.is_map이면 위 대신 실제 지도 청크(assets/models/map/*.glb)와 소품을 불러온다.

signal player_entered_road

const COURSE_LENGTH := 600.0
const MARGIN := 40.0  # 시작 뒤/도착 앞 여유

# 단면 x 좌표 (진행 방향 -Z 기준 오른쪽이 차도)
const WALL_X := -4.5
const SIDEWALK_MIN_X := -4.5
const SIDEWALK_MAX_X := 1.6
const CURB_MIN_X := 1.6
const CURB_MAX_X := 2.0
const ROAD_MIN_X := 2.0
const ROAD_MAX_X := 10.0
const SIDEWALK_Y := 0.15
## 건물 쪽 건물을 비워 둘 z 구간 (어린이집 자리): (시작 z, 끝 z)
const KINDERGARTEN_ZONE := Vector2(-COURSE_LENGTH + 2.0, -COURSE_LENGTH - 16.0)

const LAYER_ROAD_ZONE := 2  # bit value of layer 2
const LAYER_WALL := 4       # bit value of layer 3
const LAYER_PLAYER := 1

## 웹(Compatibility 렌더러)용 조명 보정값
const COMPAT_SUN_ENERGY := 0.15
const COMPAT_AMBIENT_ENERGY := 0.4
const COMPAT_EXPOSURE := 0.85
## 조명 (Forward+). 사용자 거리뷰 사진 비교로 맞춤
const SUN_ENERGY := 0.9
const AMBIENT_COLOR := Color(0.78, 0.77, 0.74)
const AMBIENT_ENERGY := 0.6
const FOG_DENSITY := 0.0025
const SATURATION := 1.2
const CONTRAST := 1.05

const Course = preload("res://scripts/course.gd")
const Props = preload("res://scripts/props.gd")
const Terrain = preload("res://scripts/terrain.gd")
const Backdrop = preload("res://scripts/backdrop.gd")  # 지도 밖 원경 (source: "game")
const MAP_DIR := "res://assets/models/map/"
const MAP_VISIBILITY := 200.0

## main이 주입 (없으면 직선)
var course = null

var _rng := RandomNumberGenerator.new()
var _total_len := COURSE_LENGTH + MARGIN * 2.0
var _center_z := -COURSE_LENGTH / 2.0


func _ready() -> void:
	_rng.seed = 20261209
	_build_environment()
	# main이 course를 넣은 뒤(같은 프레임, _ready 이후)에 길을 만든다
	_build_course_world.call_deferred()


func _build_course_world() -> void:
	if course != null and course.is_map:
		_build_map()
		return
	_build_straight()


func _build_map() -> void:
	# 지도 밖 먼 바닥 (안개 속으로 사라짐)
	var far_mat := _flat(Color(0.46, 0.46, 0.40))
	if Terrain.active:
		var ground := MeshInstance3D.new()
		ground.mesh = Terrain.ground_mesh(0.3)
		ground.material_override = far_mat
		ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ground)
	else:
		_plane(Vector2(2000, 2000), Vector3(0, -0.3, 0), far_mat)
	var paving := _paving_material()
	paving.uv1_triplanar = true
	paving.uv1_world_triplanar = true
	paving.uv1_scale = Vector3(2, 2, 2)  # 타일 0.5m
	var asphalt := _asphalt_material()
	asphalt.uv1_triplanar = true
	asphalt.uv1_world_triplanar = true
	asphalt.uv1_scale = Vector3(0.25, 0.25, 0.25)
	# 학교 담장 위 철망: 마름모 격자를 잘라내 그린다(반투명 정렬 문제 없음, 양면)
	var fence := _fence_material()
	# 어린이보호구역 빨간 포장(아스팔트와 같은 잡음 무늬) + 노란 횡단보도 줄 — 사용자 거리뷰 사진
	var asphalt_red := _asphalt_material(Color(0.46, 0.19, 0.17), Color(0.58, 0.27, 0.24))
	asphalt_red.uv1_triplanar = true
	asphalt_red.uv1_world_triplanar = true
	asphalt_red.uv1_scale = Vector3(0.25, 0.25, 0.25)
	var stripe_yellow := _flat(Color(0.95, 0.75, 0.1))
	# 빈터(Ground)·흙(Dirt)은 GLB 기본색이 밝아(0.74~0.76) 맑은 낮 빛에 눈밭처럼 날아간다 → 흙·풀 톤으로
	var override := {"Paving": paving, "Asphalt": asphalt, "Fence": fence, "AsphaltRed": asphalt_red,
		"StripeYellow": stripe_yellow, "Ground": _flat(Color(0.47, 0.5, 0.34)), "Dirt": _flat(Color(0.45, 0.38, 0.28)),
		"Grass": _flat(Color(0.36, 0.48, 0.25))}
	var n := 0
	for f in _map_files():
		var scene := load(MAP_DIR + f) as PackedScene
		if scene == null:
			continue
		var chunk := scene.instantiate() as Node3D
		add_child(chunk)
		n += 1
		for mi in chunk.find_children("*", "MeshInstance3D", true, false):
			mi.visibility_range_end = MAP_VISIBILITY
			var mesh: Mesh = mi.mesh
			for i in mesh.get_surface_count():
				var m := mesh.surface_get_material(i)
				if m and override.has(m.resource_name):
					mi.set_surface_override_material(i, override[m.resource_name])
				elif m and m.resource_name.begins_with("Wall_"):
					mi.set_surface_override_material(i, _wall_material(m.resource_name))
				elif m and (m.resource_name == "Shop_glass" or m.resource_name == "Pilotis_dark"):
					mi.set_surface_override_material(i, _ground_material(m.resource_name))
			_split_flat_surfaces(mi)  # 재질 교체 뒤에 (교체된 재질을 그대로 옮김)
			_add_colliders(mi, true)  # 자유 이동용 (바닥 분리 뒤에)
	var props := Props.place(self, Props.load_props(), ["lamp", "tree", "sign", "gate", "clock", "goal", "label", "road_mark", "street_sign"])
	print("MAP: chunks=%d props=%d" % [n, props.size()])
	# 지도 밖 원경: 지도 범위(코스 0~463, z -199~33)를 150m 넓힌 사각형 바깥에 놓는다
	add_child(Backdrop.create(Rect2(-150.0, -349.0, 763.0, 532.0)))


## 바닥 판(도로·인도·잔디 등) 재질 이름. 이 표면들은 그림자를 드리우지 않게 따로 뗀다.
const FLAT_MATS := ["Ground", "Dirt", "Asphalt", "Marking", "Stripe", "Paving", "Curb", "Grass", "AsphaltRed", "StripeYellow"]


## 지도 청크는 모든 층이 한 메시라, 웹(Compatibility) 렌더러에서 바닥 판이 스스로에게 그림자를 드리워
## 인도·도로 전체에 물결무늬가 프레임마다 깜빡인다(bias로는 안 잡힘). 바닥 판 표면만 그림자를
## 드리우지 않는 별도 MeshInstance로 옮긴다. 그림자 받기는 그대로(나무·사람·건물 그림자는 보임).
func _split_flat_surfaces(mi: MeshInstance3D) -> void:
	var src: Mesh = mi.mesh
	var flat := ArrayMesh.new()
	var rest := ArrayMesh.new()
	for i in src.get_surface_count():
		var base := src.surface_get_material(i)
		var dst := flat if base and base.resource_name in FLAT_MATS else rest
		dst.add_surface_from_arrays(src.surface_get_primitive_type(i), src.surface_get_arrays(i))
		dst.surface_set_material(dst.get_surface_count() - 1, mi.get_active_material(i))
	if flat.get_surface_count() == 0:
		return
	mi.mesh = rest
	for i in rest.get_surface_count():  # 재질은 새 메시에 넣었으니 옛 표면 번호의 교체 재질은 지운다
		mi.set_surface_override_material(i, null)
	var fmi := MeshInstance3D.new()
	fmi.name = "Flat"
	fmi.mesh = flat
	fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fmi.visibility_range_end = mi.visibility_range_end
	mi.add_child(fmi)


const LAYER_GROUND := 32     # bit value of layer 6: 바닥 높이 재기용
const COLLIDE_BELOW := 4.0  # 아래 끝이 이 높이보다 낮은 세로 면만 벽으로 (옥상 물건은 빼고)


## 자유 이동용 충돌: 건물·담장의 세로 면은 벽(layer 3), "Flat" 바닥 판은 높이 재기용(layer 6)
static func _add_colliders(mi: MeshInstance3D, on_terrain := false) -> void:
	var faces := mi.mesh.get_faces()
	var walls := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		var base := Terrain.height(a.x, a.z) if on_terrain else 0.0
		if minf(a.y, minf(b.y, c.y)) - base >= COLLIDE_BELOW:
			continue
		var n := (b - a).cross(c - a)
		if absf(n.y) < 0.3 * n.length():
			walls.append_array([a, b, c])
	_static_faces(mi, walls, LAYER_WALL)
	var flat := mi.get_node_or_null("Flat") as MeshInstance3D
	if flat:
		_static_faces(flat, flat.mesh.get_faces(), LAYER_GROUND)


static func _static_faces(parent: Node3D, faces: PackedVector3Array, layer: int) -> void:
	if faces.is_empty():
		return
	var concave := ConcavePolygonShape3D.new()
	concave.backface_collision = true
	concave.set_faces(faces)
	var shape := CollisionShape3D.new()
	shape.shape = concave
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.add_child(shape)
	parent.add_child(body)


func _map_files() -> Array:
	var out: Array = []
	# 내보낸 게임에선 .glb 대신 .import/.remap만 남으므로 ResourceLoader 목록을 쓴다
	for f in ResourceLoader.list_directory(MAP_DIR):
		var name: String = f.trim_suffix(".import").trim_suffix(".remap")
		if name.ends_with(".glb") and not name in out:
			out.append(name)
	out.sort()
	return out


func _build_straight() -> void:
	_build_ground()
	_build_sidewalks()
	_build_curb()
	_build_road()
	_build_buildings()
	_build_wall_collision()
	_build_road_zone()


# ---------- 환경 ----------

## 하늘: 색 그라데이션 + 구름(잡음 텍스처를 하늘 높이의 평면에 비춘 것). TIME을 쓰지 않아 매 프레임 다시 그리는 비용이 없다.
const SKY_SHADER := """
shader_type sky;
uniform vec3 top_color : source_color = vec3(0.36, 0.58, 0.88);
uniform vec3 horizon_color : source_color = vec3(0.78, 0.86, 0.94);
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
void sky() {
	float h = max(EYEDIR.y, 0.0);
	vec3 col = mix(horizon_color, top_color, pow(smoothstep(0.0, 0.55, h), 0.7));
	vec2 uv = EYEDIR.xz / (h + 0.18) * 0.16;
	float n = textureLod(clouds, uv, 0.0).r * 0.7 + textureLod(clouds, uv * 2.7 + vec2(0.3, 0.1), 0.0).r * 0.3;
	float c = smoothstep(0.5, 0.72, n) * smoothstep(0.03, 0.22, h);  // 지평선 가까이는 안개 색으로
	vec3 cloud = mix(vec3(0.86, 0.9, 0.95), vec3(1.0, 0.99, 0.97), smoothstep(0.55, 0.8, n));
	COLOR = mix(col, cloud, c * 0.85);
}
"""


func _build_environment() -> void:
	# 맑은 가을 아침: 위는 진한 하늘색, 지평선은 안개·원경과 같은 옅은 색 + 움직이지 않는 구름
	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	var cloud_noise := FastNoiseLite.new()
	cloud_noise.seed = 20261229
	cloud_noise.frequency = 0.012
	cloud_noise.fractal_octaves = 5
	var cloud_tex := NoiseTexture2D.new()
	cloud_tex.noise = cloud_noise
	cloud_tex.seamless = true
	cloud_tex.width = 512
	cloud_tex.height = 512
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = sky_shader
	sky_mat.set_shader_parameter("clouds", cloud_tex)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# 하늘 주변광은 하늘색이라 인도·땅이 푸르스름하게 바래 보임 → 중립 색 주변광
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.86, 0.94)
	# 사진처럼 맑은 낮, 색이 또렷하게: 안개 옅게, 하늘 주변광 낮추고 채도·대비 조금 올림
	env.fog_density = FOG_DENSITY
	env.fog_sky_affect = 0.0  # 안개가 하늘 전체를 덮으면 구름이 안 보인다. 지평선은 셰이더에서 안개 색으로 맞춤
	env.ambient_light_energy = AMBIENT_ENERGY
	env.adjustment_enabled = true
	env.adjustment_saturation = SATURATION
	env.adjustment_contrast = CONTRAST
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = SUN_ENERGY
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	# 얇은 벽(담장 등)에 생기는 그림자 줄무늬 깜빡임 줄이기
	sun.shadow_bias = 0.08
	sun.shadow_normal_bias = 1.5
	add_child(sun)

	# 웹(Compatibility 렌더러)은 같은 값에서 햇빛 받는 면이 하얗게 날아가므로 밝기를 낮춘다
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		sun.light_energy = COMPAT_SUN_ENERGY
		env.ambient_light_energy = COMPAT_AMBIENT_ENERGY
		env.tonemap_exposure = COMPAT_EXPOSURE


# ---------- 바닥/인도/연석/차도 ----------

func _build_ground() -> void:
	_plane(Vector2(200, _total_len), Vector3(0, -0.02, _center_z), _flat(Color(0.55, 0.72, 0.45)))


func _build_sidewalks() -> void:
	var paving := _paving_material()
	var w := SIDEWALK_MAX_X - SIDEWALK_MIN_X
	var mat := paving.duplicate() as StandardMaterial3D
	mat.uv1_scale = Vector3(w / 0.5, _total_len / 0.5, 1)
	_plane(Vector2(w, _total_len), Vector3((SIDEWALK_MIN_X + SIDEWALK_MAX_X) / 2.0, SIDEWALK_Y, _center_z), mat)
	# 인도 단면(옆면)
	_box(Vector3(w, SIDEWALK_Y, _total_len), Vector3((SIDEWALK_MIN_X + SIDEWALK_MAX_X) / 2.0, SIDEWALK_Y / 2.0, _center_z), _flat(Color(0.7, 0.66, 0.6)))

	# 건너편 인도
	var far_w := 4.0
	var far_mat := paving.duplicate() as StandardMaterial3D
	far_mat.uv1_scale = Vector3(far_w / 0.5, _total_len / 0.5, 1)
	var far_x := ROAD_MAX_X + 0.4 + far_w / 2.0
	_plane(Vector2(far_w, _total_len), Vector3(far_x, SIDEWALK_Y, _center_z), far_mat)
	_box(Vector3(far_w, SIDEWALK_Y, _total_len), Vector3(far_x, SIDEWALK_Y / 2.0, _center_z), _flat(Color(0.7, 0.66, 0.6)))


func _build_curb() -> void:
	var curb_mat := _flat(Color(0.82, 0.82, 0.8))
	var h := 0.22
	_box(Vector3(CURB_MAX_X - CURB_MIN_X, h, _total_len), Vector3((CURB_MIN_X + CURB_MAX_X) / 2.0, h / 2.0, _center_z), curb_mat)
	_box(Vector3(0.4, h, _total_len), Vector3(ROAD_MAX_X + 0.2, h / 2.0, _center_z), curb_mat)


func _build_road() -> void:
	var w := ROAD_MAX_X - ROAD_MIN_X
	var mat := _asphalt_material()
	mat.uv1_scale = Vector3(w / 4.0, _total_len / 4.0, 1)
	_plane(Vector2(w, _total_len), Vector3((ROAD_MIN_X + ROAD_MAX_X) / 2.0, 0.0, _center_z), mat)

	var white := _flat(Color(0.95, 0.95, 0.92))
	# 가장자리 실선
	_box(Vector3(0.15, 0.02, _total_len), Vector3(ROAD_MIN_X + 0.35, 0.01, _center_z), white)
	_box(Vector3(0.15, 0.02, _total_len), Vector3(ROAD_MAX_X - 0.35, 0.01, _center_z), white)
	# 가운데 점선 (MultiMesh)
	var dash := BoxMesh.new()
	dash.size = Vector3(0.15, 0.02, 3.0)
	dash.material = white
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = dash
	var spacing := 8.0
	var count := int(_total_len / spacing)
	mm.instance_count = count
	var start_z := MARGIN
	for i in count:
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3((ROAD_MIN_X + ROAD_MAX_X) / 2.0, 0.01, start_z - i * spacing)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _build_buildings() -> void:
	var palette := [
		Color(0.98, 0.85, 0.75), Color(0.85, 0.92, 0.98), Color(0.98, 0.95, 0.78),
		Color(0.88, 0.98, 0.86), Color(0.96, 0.82, 0.88), Color(0.9, 0.86, 0.98),
	]
	for side in [-1, 1]:
		var z := MARGIN
		while z > -COURSE_LENGTH - MARGIN:
			var length := _rng.randf_range(6.0, 14.0)
			var height := _rng.randf_range(4.0, 12.0)
			var depth := _rng.randf_range(6.0, 10.0)
			var x: float
			if side < 0:
				x = WALL_X - 0.5 - depth / 2.0
			else:
				x = ROAD_MAX_X + 4.4 + 0.5 + depth / 2.0
			var col: Color = palette[_rng.randi() % palette.size()]
			# 코스 끝 어린이집 자리(건물 쪽)는 비워 둔다
			if side < 0 and z - length < KINDERGARTEN_ZONE.x and z > KINDERGARTEN_ZONE.y:
				z -= length
				continue
			_box(Vector3(depth, height, length - 0.6), Vector3(x, height / 2.0, z - length / 2.0), _flat(col))
			# 지붕 띠
			_box(Vector3(depth + 0.2, 0.3, length - 0.4), Vector3(x, height + 0.15, z - length / 2.0), _flat(col.darkened(0.25)))
			z -= length


func _build_wall_collision() -> void:
	# 건물 쪽 경계: 플레이어가 인도 왼쪽 밖으로 못 나가게 막는 벽
	var body := StaticBody3D.new()
	body.collision_layer = LAYER_WALL
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 4.0, _total_len)
	shape.shape = box
	body.position = Vector3(WALL_X - 0.5, 2.0, _center_z)
	body.add_child(shape)
	add_child(body)


func _build_road_zone() -> void:
	# 차도 영역 충돌 판정: 플레이어 몸체가 닿으면 즉시 실패
	var area := Area3D.new()
	area.name = "RoadZone"
	area.collision_layer = LAYER_ROAD_ZONE
	area.collision_mask = LAYER_PLAYER
	area.monitorable = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(ROAD_MAX_X - ROAD_MIN_X, 3.0, _total_len)
	shape.shape = box
	area.position = Vector3((ROAD_MIN_X + ROAD_MAX_X) / 2.0, 1.5, _center_z)
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(func(_body: Node3D) -> void: player_entered_road.emit())


# ---------- helpers ----------

func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.9
	return m


func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	return mi


func _plane(size: Vector2, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = size
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos + Vector3(0, 0.001, 0)
	add_child(mi)
	return mi


## 철망: 지도 메시에 UV가 없어서 판의 월드 좌표(판을 따라 u, 높이 v)로 마름모 격자·위 가로대·기둥을 그린다.
## 선 가장자리는 fwidth로 부드럽게(픽셀 단위로 켜졌다 꺼지는 계단 깜빡임 방지), 멀어서 칸이 몇 픽셀 안 되면
## 선 대신 평균 덮임 정도의 옅은 막으로 바뀐다(모아레 방지). 판 한 장이라 반투명 정렬 문제는 없다.
const FENCE_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
uniform vec3 color : source_color = vec3(0.2, 0.45, 0.3);
uniform float cell = 0.3;       // 마름모 한 칸(m)
uniform float wire = 0.03;      // 철사 굵기(m)
uniform float wire_alpha = 0.3;  // 철사 진하기. 칸 사이 막과 차이가 크면 빨리 지나갈 때 격자가 튀어 깜빡인다
uniform float fill_alpha = 0.18; // 칸 사이 옅은 막
uniform float top = 1.8;        // 철망 윗면 높이(m)
uniform float post_gap = 2.5;   // 기둥 간격(m)
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos.y -= UV.x;  // 건물·담장이 딛고 선 땅 높이부터 잰다(build_map.py "Base" UV)
	wnrm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
// x: 칸 단위 좌표, hw: 선 반폭(칸 단위). 반환: 이 픽셀이 선에 덮인 정도 0~1
float line_cov(float x, float hw) {
	float d = abs(fract(x + 0.5) - 0.5);
	float fw = max(fwidth(x), 1e-4);
	float c = 1.0 - smoothstep(hw - fw, hw + fw, d);
	float avg = min(1.0, 2.0 * hw);
	return mix(c, avg, smoothstep(0.06, 0.25, fw));  // 칸이 약 16px보다 작아지면 서서히 평균 막으로
}
void fragment() {
	vec2 t = normalize(vec2(-wnrm.z, wnrm.x) + vec2(1e-5));
	float u = dot(wpos.xz, t);
	float v = wpos.y;
	float hw = 0.5 * wire / cell;
	float a = max(line_cov((u + v) / cell, hw), line_cov((u - v) / cell, hw));
	float fv = max(fwidth(v), 1e-4);
	a = max(a, smoothstep(top - 0.05 - fv, top - 0.05 + fv, v));    // 위 가로대
	a = max(a, line_cov(u / post_gap, 0.025 / post_gap));          // 기둥
	ALBEDO = color;
	ROUGHNESS = 0.7;
	METALLIC = 0.3;
	ALPHA = mix(fill_alpha, wire_alpha, a);
}
"""


## 건물 외벽: 재질 이름 Wall_<wall>__<window> (build_map.py). 벽 색·벽돌 줄눈은 wall, 창 모양은 window.
## 색은 사용자 거리뷰 사진 평균색을 Low Poly 톤으로 맞춘 값.
const WALL_LOOKS := {
	"brick_red": [Color(0.55, 0.24, 0.17), true], "brick_brown": [Color(0.45, 0.3, 0.22), true],
	"tile_white": [Color(0.9, 0.89, 0.85), false], "tile_sky": [Color(0.72, 0.84, 0.9), false],
	"stone_beige": [Color(0.82, 0.75, 0.62), false], "stone_pink": [Color(0.82, 0.62, 0.55), true],
	"paint_blue": [Color(0.45, 0.55, 0.85), false], "panel_terracotta": [Color(0.62, 0.27, 0.18), false],
	"concrete_grey": [Color(0.66, 0.68, 0.69), false], "apt_white": [Color(0.93, 0.93, 0.91), false],
	"paint_yellow": [Color(0.9, 0.76, 0.4), false],
}
## window → [모드, 창 폭, 창 높이, 가로 간격, 창 아래 높이]
const WINDOW_LOOKS := {
	"punched": [0, 1.2, 1.3, 2.8, 0.9], "band": [1, 1.0, 1.2, 1.6, 0.9],
	"curtain": [2, 1.5, 2.6, 1.5, 0.2], "apt_grid": [3, 1.7, 1.5, 2.4, 0.8],
}
var _wall_cache := {}
var _wall_shader: Shader


func _wall_material(mat_name: String) -> ShaderMaterial:
	if _wall_cache.has(mat_name):
		return _wall_cache[mat_name]
	if _wall_shader == null:
		_wall_shader = Shader.new()
		_wall_shader.code = WALL_SHADER
	var parts := mat_name.substr(5).split("__")
	var wall: Array = WALL_LOOKS.get(parts[0], WALL_LOOKS.concrete_grey)
	var win: Array = WINDOW_LOOKS.get(parts[1] if parts.size() > 1 else "punched", WINDOW_LOOKS.punched)
	var m := ShaderMaterial.new()
	m.shader = _wall_shader
	m.set_shader_parameter("wall_color", wall[0])
	m.set_shader_parameter("brick", 1.0 if wall[1] else 0.0)
	m.set_shader_parameter("mode", win[0])
	m.set_shader_parameter("win_w", win[1])
	m.set_shader_parameter("win_h", win[2])
	m.set_shader_parameter("win_gap", win[3])
	m.set_shader_parameter("sill", win[4])
	_wall_cache[mat_name] = m
	return m


## 창문·벽돌을 벽의 월드 좌표(벽을 따라 u, 높이 v)로 그린다(담장 셰이더와 같은 방식, UV 없음).
## 멀어서 무늬가 몇 픽셀 안 되면 평균색으로 서서히 바뀐다(모아레·깜빡임 방지).
const WALL_SHADER := """
shader_type spatial;
uniform vec3 wall_color : source_color = vec3(0.7);
uniform vec3 trim_color : source_color = vec3(0.95, 0.95, 0.93);
uniform vec3 glass_color : source_color = vec3(0.22, 0.32, 0.38);
uniform vec3 joint_color : source_color = vec3(0.82, 0.8, 0.76);
uniform float brick = 0.0;
uniform int mode = 0;          // 0 punched, 1 band, 2 curtain, 3 apt_grid
uniform float win_w = 1.2;
uniform float win_h = 1.3;
uniform float win_gap = 2.8;
uniform float sill = 0.9;
uniform float floor_h = 3.0;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos.y -= UV.x;  // 건물·담장이 딛고 선 땅 높이부터 잰다(build_map.py "Base" UV)
	wnrm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
// 0~1 칸 좌표 x에서 가운데 폭 w(칸 비율)인 상자 안이면 1 (가장자리는 fwidth로 부드럽게)
float box1(float x, float w) {
	float d = abs(fract(x) - 0.5) - 0.5 * w;
	float fw = max(fwidth(x), 1e-4);
	return 1.0 - smoothstep(-fw, fw, d);
}
void fragment() {
	vec2 t = normalize(vec2(-wnrm.z, wnrm.x) + vec2(1e-5));
	float u = dot(wpos.xz, t);
	float v = wpos.y;
	vec3 col = wall_color * COLOR.rgb;  // COLOR: 건물별 색 곱(build_map.py 정점 색)
	// 벽돌 줄눈 (0.25m 줄, 0.5m 벽돌, 줄마다 반 칸 어긋남)
	if (brick > 0.5) {
		float row = v / 0.25;
		float off = mod(floor(row), 2.0) * 0.5;
		float j = max(1.0 - box1(row, 0.88), 1.0 - box1(u / 0.5 + off, 0.94));
		float far_b = smoothstep(0.15, 0.4, max(fwidth(row), fwidth(u / 0.5)));
		col = mix(col, mix(col, joint_color, 0.35), j * (1.0 - far_b));
	}
	// 창: 층(floor_h)마다 한 줄, 가로 win_gap마다 하나
	float fu = u / win_gap;
	float fv = v / floor_h;
	float wy_center = sill + 0.5 * win_h;
	// 연속 값(층마다 끊기지 않게): fract가 층 주기를 처리. 끊기면 층 경계에서 fwidth가 튀어 가는 줄이 생김
	float yv = fv - wy_center / floor_h + 0.5;   // 창 높이 가운데 = 0.5
	float win = 0.0;
	float trim = 0.0;
	if (mode == 0 || mode == 3) {
		win = box1(fu, win_w / win_gap) * box1(yv, win_h / floor_h);
		trim = box1(fu, (win_w + 0.24) / win_gap) * box1(yv, (win_h + 0.24) / floor_h) * (1.0 - win);
		if (mode == 3) {  // 아파트: 창 아래 난간 띠
			trim = max(trim, box1(yv + 0.5 * (win_h + 0.3) / floor_h, 0.08) * (1.0 - win));
		}
	} else if (mode == 1) {
		win = box1(yv, win_h / floor_h) * (1.0 - box1(fu + 0.5, 0.08 / win_gap));
		trim = box1(yv, (win_h + 0.2) / floor_h) * (1.0 - win);
	} else {
		float slab = box1(fv + 0.5, 0.35 / floor_h);
		float mull = box1(fu + 0.5, 0.08 / win_gap);
		win = (1.0 - slab) * (1.0 - mull);
		trim = slab * 0.4;
	}
	// 멀면 무늬 대신 평균색
	float far_w = smoothstep(0.08, 0.3, max(fwidth(fu), fwidth(fv)));
	float area = (mode == 2) ? 0.8 : (mode == 1 ? win_h / floor_h : (win_w * win_h) / (win_gap * floor_h));
	win = mix(win, area, far_w);
	trim = mix(trim, 0.1, far_w);
	col = mix(col, trim_color, trim * (mode == 2 ? 0.3 : 0.8));
	col = mix(col, glass_color, win);
	// 층 구분선: 층 경계마다 얇은 띠(멀면 생략)
	float fyl = v / floor_h;
	float dl = abs(fract(fyl + 0.5) - 0.5);
	float fwl = max(fwidth(fyl), 1e-4);
	float ledge = (1.0 - smoothstep(0.02 - fwl, 0.02 + fwl, dl)) * (1.0 - far_w);
	col = mix(col, trim_color * 0.85, ledge * 0.6);
	ALBEDO = col;
	ROUGHNESS = mix(0.85, 0.25, win);
	METALLIC = mix(0.0, 0.3, win);
}
"""


## 상가 1층(Shop_glass)·필로티·현관(Pilotis_dark) 셰이더. 1층 높이 0~3m, 폭 방향 u는 벽을 따라 잰 거리.
## 상가: 진열창 칸(1.6m, 기둥) + 석재 턱 + 위 간판 띠, COLOR.r < 0.5면 셔터(가로 살).
## 필로티: 어두운 주차 입구 + 6m마다 현관문 한 짝. 멀면 평균색.
const GROUND_SHADER := """
shader_type spatial;
uniform int kind = 0;   // 0 상가, 1 필로티
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wpos.y -= UV.x;  // 건물·담장이 딛고 선 땅 높이부터 잰다(build_map.py "Base" UV)
	wnrm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}
void fragment() {
	vec2 t = normalize(vec2(-wnrm.z, wnrm.x) + vec2(1e-5));
	float u = dot(wpos.xz, t);
	float v = wpos.y;
	float ev = fwidth(v) + 1e-4;
	float eu = fwidth(u) + 1e-4;
	vec3 col;
	float far = smoothstep(0.1, 0.35, max(eu, ev));
	if (kind == 0) {
		float pu = u / 1.6;
		float dm = abs(fract(pu + 0.5) - 0.5);          // 0 = 기둥 자리
		float fwm = max(fwidth(pu), 1e-4);
		float mull = 1.0 - smoothstep(0.05 - fwm, 0.05 + fwm, dm);
		float gv = smoothstep(0.6 - ev, 0.6 + ev, v) * (1.0 - smoothstep(2.2 - ev, 2.2 + ev, v));
		float outer = smoothstep(0.5 - ev, 0.5 + ev, v) * (1.0 - smoothstep(2.35 - ev, 2.35 + ev, v));
		float glass = gv * (1.0 - mull);
		col = vec3(0.5, 0.48, 0.45);                     // 벽·기둥 석재
		col = mix(col, vec3(0.3, 0.3, 0.32), 1.0 - smoothstep(0.5 - ev, 0.5 + ev, v));  // 턱
		col = mix(col, vec3(0.9, 0.87, 0.82), outer * (1.0 - glass) * (1.0 - far));   // 프레임·간판 띠
		if (COLOR.r < 0.5) {  // 셔터: 가로 살
			float rib = step(0.5, fract(v / 0.1));
			vec3 sh = mix(vec3(0.48, 0.5, 0.52), vec3(0.62, 0.64, 0.66), rib);
			col = mix(col, sh, gv * (1.0 - far));
		} else {
			col = mix(col, vec3(0.2, 0.28, 0.32), glass * (1.0 - far));
		}
		col = mix(col, vec3(0.4, 0.4, 0.4), far * 0.6);
		ALBEDO = col;
		ROUGHNESS = mix(0.9, 0.3, glass * (1.0 - float(COLOR.r < 0.5)));
		METALLIC = 0.0;
	} else {
		float du = abs(mod(u, 6.0) - 2.65);
		float fwd = max(eu, 1e-4);
		float door = (1.0 - smoothstep(0.45 - fwd, 0.45 + fwd, du)) * (1.0 - smoothstep(2.2 - ev, 2.2 + ev, v));
		col = vec3(0.16, 0.16, 0.17);                    // 주차 입구 (어두움)
		col = mix(col, vec3(0.42, 0.34, 0.27), door * (1.0 - far));  // 현관문
		col = mix(col, vec3(0.35, 0.35, 0.36), far * 0.5);
		ALBEDO = col;
		ROUGHNESS = 0.9;
		METALLIC = 0.0;
	}
}
"""
var _ground_cache := {}
var _ground_shader: Shader


func _ground_material(mat_name: String) -> ShaderMaterial:
	if _ground_cache.has(mat_name):
		return _ground_cache[mat_name]
	if _ground_shader == null:
		_ground_shader = Shader.new()
		_ground_shader.code = GROUND_SHADER
	var m := ShaderMaterial.new()
	m.shader = _ground_shader
	m.set_shader_parameter("kind", 0 if mat_name == "Shop_glass" else 1)
	_ground_cache[mat_name] = m
	return m


func _fence_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = FENCE_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	return m


func _paving_material() -> StandardMaterial3D:
	# 보도블록: 64px 타일 하나 = 0.5m, 옅은 줄눈만
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	# 회색 보도블록 (사용자 거리뷰 사진)
	var base := Color(0.64, 0.64, 0.62)  # 너무 하얗지 않게(맑은 낮 빛에서 날아가지 않도록)
	# 0.5m 반복 무늬는 빨리 걸으면(웹 30fps·8m/s면 한 프레임에 0.27m) 무늬가 튀어 보도가 깜빡인다(시간 앨리어싱).
	# 바둑판 색 차이를 없애고 줄눈 대비도 낮춘다 (docs/superpowers/specs/2026-12-14-school-front-flicker-design.md)
	var grout := Color(0.6, 0.6, 0.58)
	for y in size:
		for x in size:
			var c := base
			if x % (size / 2) < 2 or y % (size / 2) < 2:
				c = grout
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _asphalt_material(dark := Color(0.22, 0.23, 0.25), light := Color(0.34, 0.35, 0.37)) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	var ramp := Gradient.new()
	ramp.set_color(0, dark)
	ramp.set_color(1, light)
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.color_ramp = ramp
	tex.width = 256
	tex.height = 256
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.95
	return m
