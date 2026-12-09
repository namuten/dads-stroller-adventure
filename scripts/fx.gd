extends RefCounted
## 파티클 헬퍼: 충돌 파편, 도착 색종이.

const CONFETTI_COLORS := [
	Color(1.0, 0.4, 0.5), Color(1.0, 0.8, 0.2), Color(0.4, 0.75, 1.0),
	Color(0.5, 0.9, 0.5), Color(0.8, 0.55, 1.0),
]


## 한 번 터지고 사라지는 파편.
static func burst(parent: Node3D, pos: Vector3, color: Color, amount := 18) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.7
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.08, 0.08, 0.08)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material = mat
	p.mesh = mesh
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


## 일정 시간 동안 내리는 색종이.
static func confetti(parent: Node3D, pos: Vector3, width := 8.0) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 160
	p.lifetime = 3.0
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.12, 0.08)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	p.mesh = mesh
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(width / 2.0, 0.2, 1.5)
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 5.0
	p.gravity = Vector3(0, -2.5, 0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.particle_flag_rotate_y = true
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	ramp.colors = PackedColorArray(CONFETTI_COLORS)
	p.color_initial_ramp = ramp
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	return p
