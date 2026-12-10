extends RefCounted
## 기본 도형 임시 모델용 헬퍼 (Stage 2 이후 장애물/자동차/나무 공용).


static func mat(color: Color, roughness := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m


static func add(parent: Node3D, mesh: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat(color)
	mi.position = pos
	parent.add_child(mi)
	return mi


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func sphere(radius: float, segments := 8) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segments
	s.rings = max(3, segments / 2)
	return s


static func cyl(top: float, bottom: float, height: float, segments := 8) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = height
	c.radial_segments = segments
	return c


static func capsule(radius: float, height: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = radius
	c.height = height
	c.radial_segments = 8
	c.rings = 3
	return c


## parent 아래 단색 재질 MeshInstance3D(M.add로 만든 도형, 단색 GLB 부품)를 정점 색 메시로 합친다.
## 부품마다 생기던 draw call을 거칠기(roughness)별 하나로 줄인다(웹 성능). 모양·색은 그대로.
## 텍스처·투명·발광 재질, 표면이 여럿인 메시, Label3D 등은 건드리지 않는다.
static func merge(parent: Node3D) -> void:
	var groups := {}  # roughness -> {verts, norms, cols, idx}
	var merged: Array = []
	for mi in parent.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or mi.mesh.get_surface_count() != 1:
			continue
		var m := mi.get_active_material(0) as StandardMaterial3D
		if m == null or m.albedo_texture != null or m.vertex_color_use_as_albedo or m.metallic > 0.0 \
				or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or m.emission_enabled \
				or m.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL:
			continue
		var arr: Array = mi.mesh.surface_get_arrays(0)
		if arr[Mesh.ARRAY_INDEX] == null or arr[Mesh.ARRAY_NORMAL] == null:
			continue
		# parent 기준 변환
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != parent:
			xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var nb := xf.basis.inverse().transposed()
		var key := snappedf(m.roughness, 0.01)
		if not groups.has(key):
			groups[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array()}
		var g: Dictionary = groups[key]
		var base: int = g.v.size()
		for v in arr[Mesh.ARRAY_VERTEX]:
			g.v.append(xf * v)
			g.c.append(m.albedo_color)
		for nv in arr[Mesh.ARRAY_NORMAL]:
			g.n.append((nb * nv).normalized())
		for i in arr[Mesh.ARRAY_INDEX]:
			g.i.append(base + i)
		merged.append(mi)
	if merged.size() < 2:
		return
	for key in groups:
		var g: Dictionary = groups[key]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = g.v
		arrays[Mesh.ARRAY_NORMAL] = g.n
		arrays[Mesh.ARRAY_COLOR] = g.c
		arrays[Mesh.ARRAY_INDEX] = g.i
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = key
		var out := MeshInstance3D.new()
		out.name = "Merged"
		out.mesh = mesh
		out.material_override = mat
		parent.add_child(out)
	for mi in merged:
		mi.get_parent().remove_child(mi)
		mi.queue_free()
