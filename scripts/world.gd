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
const COMPAT_AMBIENT_ENERGY := 0.8
const COMPAT_EXPOSURE := 0.9

const Course = preload("res://scripts/course.gd")
const Props = preload("res://scripts/props.gd")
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
	_plane(Vector2(2000, 2000), Vector3(0, -0.3, 0), _flat(Color(0.66, 0.66, 0.62)))
	var paving := _paving_material()
	paving.uv1_triplanar = true
	paving.uv1_world_triplanar = true
	paving.uv1_scale = Vector3(2, 2, 2)  # 타일 0.5m
	var asphalt := _asphalt_material()
	asphalt.uv1_triplanar = true
	asphalt.uv1_world_triplanar = true
	asphalt.uv1_scale = Vector3(0.25, 0.25, 0.25)
	# 학교 담장 위 철망: 반투명 (투명 재질은 그림자를 만들지 않음)
	var fence := StandardMaterial3D.new()
	fence.albedo_color = Color(0.2, 0.45, 0.3, 0.35)
	fence.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fence.cull_mode = BaseMaterial3D.CULL_DISABLED
	var override := {"Paving": paving, "Asphalt": asphalt, "Fence": fence}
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
	var props := Props.place(self, Props.load_props(), ["lamp", "tree", "sign", "gate", "clock", "goal"])
	print("MAP: chunks=%d props=%d" % [n, props.size()])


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

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.45, 0.68, 0.95)
	sky_mat.sky_horizon_color = Color(0.85, 0.92, 1.0)
	sky_mat.ground_horizon_color = Color(0.85, 0.92, 1.0)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.85, 0.92, 1.0)
	env.fog_density = 0.006
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.2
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


func _paving_material() -> StandardMaterial3D:
	# 보도블록: 64px 타일 하나 = 0.5m, 줄눈 + 약간의 색 변화
	var size := 64
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var base := Color(0.86, 0.74, 0.66)
	var alt := Color(0.8, 0.68, 0.6)
	var grout := Color(0.62, 0.56, 0.5)
	for y in size:
		for x in size:
			var c := base if (x < size / 2) == (y < size / 2) else alt
			if x % (size / 2) < 2 or y % (size / 2) < 2:
				c = grout
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _asphalt_material() -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.frequency = 0.08
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.22, 0.23, 0.25))
	ramp.set_color(1, Color(0.34, 0.35, 0.37))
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
