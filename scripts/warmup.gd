extends RefCounted
## 셰이더 워밍업: 웹(Compatibility) 렌더러는 재질을 처음 그릴 때 셰이더를 컴파일해서, 새 물체가
## 처음 화면에 들어올 때(차·떨어지는 열매·신호등 켜짐·충돌 파편 등) 한순간 멈춘다.
## 시작할 때 장면의 모든 재질을 카메라 바로 앞 아주 작은 판에 1~2프레임 그려 미리 컴파일해 둔다.

const Fx = preload("res://scripts/fx.gd")
const FRAMES := 2


static func run(root: Node, camera: Camera3D) -> void:
	if camera == null or not camera.is_inside_tree():
		return
	# (재질, 정점 형식, MultiMesh 여부)마다 실제 메시 하나. 웹 렌더러는 정점 형식(정점 색 등)도 셰이더 변형을 가른다
	var items := {}
	for gi in root.find_children("*", "GeometryInstance3D", true, false):
		var mm := gi is MultiMeshInstance3D
		var mesh: Mesh = null
		if gi is MeshInstance3D:
			mesh = gi.mesh
		elif mm and gi.multimesh:
			mesh = gi.multimesh.mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var m: Material = gi.material_override
			if m == null and gi is MeshInstance3D:
				m = gi.get_surface_override_material(i)
			if m == null:
				m = mesh.surface_get_material(i)
			var fmt: int = (mesh as ArrayMesh).surface_get_format(i) if mesh is ArrayMesh else -1  # 기본 도형은 모두 같은 형식
			var key := [m, fmt, mm]
			if not items.has(key):
				items[key] = {"mesh": mesh, "mat": m, "mm": mm}
	var extra: Array = []
	for n in root.find_children("*", "", true, false):
		if n.has_method("warm_materials"):
			extra.append_array(n.warm_materials())

	var holder := Node3D.new()
	holder.name = "ShaderWarmup"
	camera.add_child(holder)
	holder.position = Vector3(0, 0, -1.0)  # near(0.2)보다 안쪽, 화면 한가운데
	holder.scale = Vector3.ONE * 0.0001    # 화면에선 안 보이는 크기
	for it in items.values():
		if it.mm:
			var mmesh := MultiMesh.new()
			mmesh.transform_format = MultiMesh.TRANSFORM_3D
			mmesh.mesh = it.mesh
			mmesh.instance_count = 1
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mmesh
			mmi.material_override = it.mat
			holder.add_child(mmi)
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = it.mesh
			mi.material_override = it.mat
			holder.add_child(mi)
	var quad := QuadMesh.new()
	for m in extra:
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		mi.material_override = m
		holder.add_child(mi)
	# 간판·표지 글자(Label3D): 한글 글꼴은 글자를 처음 그릴 때 글리프를 만들어서 간판이 처음 보일 때 멈춘다.
	# 같은 글자·크기로 한 번 그려 글리프를 미리 만들어 둔다
	for lbl in root.find_children("*", "Label3D", true, false):
		var c := lbl.duplicate(0) as Label3D
		c.transform = Transform3D.IDENTITY
		c.visible = true
		c.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		holder.add_child(c)
	# 충돌 파편·도착 색종이(실행 중에 처음 만들어지는 파티클)
	Fx.burst(holder, Vector3.ZERO, Color.WHITE, 1)
	Fx.confetti(holder, Vector3.ZERO, 0.1)
	print("WARMUP: items=%d extra=%d" % [items.size(), extra.size()])
	for i in FRAMES:
		await RenderingServer.frame_post_draw
	if is_instance_valid(holder):
		holder.queue_free()


## 코스 전체 훑기: 웹 렌더러는 물체를 처음 그릴 때(정점 배열·인스턴스 버퍼 준비 등) 한 번 크게 멈춘다.
## 숨은 작은 화면에서 코스 위 높은 곳에서 내려다보며 몇 프레임 동안 코스를 따라 옮겨, 모든 물체를 미리 한 번 그린다.
static func sweep(parent: Node, course, world_3d: World3D) -> void:
	if course == null or course.length <= 0.0:
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(256, 256)
	vp.world_3d = world_3d
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 260.0
	cam.near = 1.0
	cam.far = 400.0
	vp.add_child(cam)
	parent.add_child(vp)
	var step := 120.0
	var s := 0.0
	while true:
		var p: Vector3 = course.position_at(minf(s, course.length))
		cam.global_transform = Transform3D(Basis.from_euler(Vector3(-PI / 2.0, 0, 0)), p + Vector3(0, 150, 0))
		await RenderingServer.frame_post_draw
		if s >= course.length:
			break
		s += step
	vp.queue_free()
