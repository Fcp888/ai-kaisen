extends Node3D
## 寒冰要塞外圈程序化发光冰晶簇装饰（灵感源自 gdq3d:CrystalsDemo, MIT）。
## 单次 MultiMeshInstance3D 批量绘制，零外部贴图，无头/低配/移动端自动跳过。

const CRYSTAL_SHADER: Shader = preload("res://shaders/crystal_gem.gdshader")
const CLUSTER_COUNT: int = 28
const HEX_SIDES: int = 6

var _mmi: MultiMeshInstance3D = null
var _multimesh: MultiMesh = null
var _shader_mat: ShaderMaterial = null
var _low_perf_hidden: bool = false


static func can_spawn(low_perf: bool = false) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if low_perf or OS.has_feature("mobile"):
		return false
	return true


func setup(radius: float, low_perf: bool = false) -> bool:
	name = "CrystalClusterFx"
	if not can_spawn(low_perf):
		return false

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = CRYSTAL_SHADER
	_shader_mat.set_shader_parameter("u_deep_color", Color(0.10, 0.34, 0.56, 1.0))
	_shader_mat.set_shader_parameter("u_bright_color", Color(0.54, 0.92, 1.0, 1.0))
	_shader_mat.set_shader_parameter("u_fresnel_color", Color(0.78, 0.98, 1.0, 1.0))
	_shader_mat.set_shader_parameter("u_core_emission", Color(0.18, 0.80, 1.0, 1.0))
	_shader_mat.set_shader_parameter("u_fresnel_power", 3.1)
	_shader_mat.set_shader_parameter("u_emission_energy", 1.12)
	_shader_mat.set_shader_parameter("u_pulse_speed", 1.05)
	_shader_mat.set_shader_parameter("u_sparkle_strength", 0.72)
	_shader_mat.set_shader_parameter("u_dim", 1.0)

	var cluster_mesh: ArrayMesh = _build_cluster_mesh()
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = cluster_mesh
	_multimesh.instance_count = CLUSTER_COUNT

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20270102
	for i: int in range(CLUSTER_COUNT):
		var angle: float = TAU * float(i) / float(CLUSTER_COUNT) + rng.randf_range(-0.08, 0.08)
		var ring_r: float = radius + rng.randf_range(0.65, 3.10)
		var pos: Vector3 = Vector3(cos(angle) * ring_r, -0.16, sin(angle) * ring_r)
		var s_xz: float = rng.randf_range(0.78, 1.32)
		var s_y: float = rng.randf_range(0.80, 1.48)
		var yaw: float = rng.randf_range(0.0, TAU)
		var tilt_x: float = rng.randf_range(-0.10, 0.10)
		var tilt_z: float = rng.randf_range(-0.10, 0.10)
		var basis: Basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, tilt_x) * Basis(Vector3.FORWARD, tilt_z)
		basis = basis.scaled(Vector3(s_xz, s_y, s_xz))
		_multimesh.set_instance_transform(i, Transform3D(basis, pos))
		var phase: float = rng.randf_range(0.0, TAU)
		var tint_mix: float = rng.randf_range(0.0, 1.0)
		_multimesh.set_instance_custom_data(i, Color(phase, tint_mix, 0.0, 1.0))

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "IceCrystalClusters"
	_mmi.multimesh = _multimesh
	_mmi.material_override = _shader_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 1.8
	add_child(_mmi)
	return true


func set_low_perf(enabled: bool) -> void:
	_low_perf_hidden = enabled or OS.has_feature("mobile")
	if _mmi != null and is_instance_valid(_mmi):
		_mmi.visible = not _low_perf_hidden


func set_domain_dim(blend: float) -> void:
	if _shader_mat != null:
		var dim: float = lerpf(1.0, 0.12, clampf(blend, 0.0, 1.0))
		_shader_mat.set_shader_parameter("u_dim", dim)


func _build_cluster_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	# 主晶柱 + 两侧斜生副晶柱，形成棱角分明的天然晶簇轮廓
	_add_spire(st, Vector3.ZERO, Basis.IDENTITY, 0.28, 0.21, 1.55, 0.42)
	_add_spire(
		st,
		Vector3(0.24, -0.02, 0.12),
		Basis(Vector3.UP, 0.45) * Basis(Vector3.FORWARD, -0.34),
		0.19,
		0.14,
		1.02,
		0.30
	)
	_add_spire(
		st,
		Vector3(-0.22, -0.04, -0.16),
		Basis(Vector3.UP, 2.55) * Basis(Vector3.FORWARD, -0.40),
		0.17,
		0.12,
		0.86,
		0.26
	)
	st.generate_normals()
	return st.commit()


func _add_spire(
	st: SurfaceTool,
	offset: Vector3,
	orient: Basis,
	base_r: float,
	shoulder_r: float,
	shaft_h: float,
	tip_h: float
) -> void:
	var total_h: float = shaft_h + tip_h
	var shoulder_uv: float = shaft_h / maxf(total_h, 0.01)
	var tip_pt: Vector3 = offset + orient * Vector3(0.0, total_h, 0.0)
	for i: int in range(HEX_SIDES):
		var a0: float = TAU * float(i) / float(HEX_SIDES)
		var a1: float = TAU * float((i + 1) % HEX_SIDES) / float(HEX_SIDES)
		var u0: float = float(i) / float(HEX_SIDES)
		var u1: float = float(i + 1) / float(HEX_SIDES)

		var b0: Vector3 = offset + orient * Vector3(cos(a0) * base_r, 0.0, sin(a0) * base_r)
		var b1: Vector3 = offset + orient * Vector3(cos(a1) * base_r, 0.0, sin(a1) * base_r)
		var s0: Vector3 = offset + orient * Vector3(cos(a0) * shoulder_r, shaft_h, sin(a0) * shoulder_r)
		var s1: Vector3 = offset + orient * Vector3(cos(a1) * shoulder_r, shaft_h, sin(a1) * shoulder_r)

		# 柱身切面（Godot 顺时针正面绕序：b0 -> b1 -> s0, s0 -> b1 -> s1）
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(b0)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(b1)
		st.set_uv(Vector2(u0, shoulder_uv))
		st.add_vertex(s0)

		st.set_uv(Vector2(u0, shoulder_uv))
		st.add_vertex(s0)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(b1)
		st.set_uv(Vector2(u1, shoulder_uv))
		st.add_vertex(s1)

		# 锥尖切面（顺时针：s0 -> s1 -> tip_pt）
		st.set_uv(Vector2(u0, shoulder_uv))
		st.add_vertex(s0)
		st.set_uv(Vector2(u1, shoulder_uv))
		st.add_vertex(s1)
		st.set_uv(Vector2((u0 + u1) * 0.5, 1.0))
		st.add_vertex(tip_pt)


func _exit_tree() -> void:
	_mmi = null
	_multimesh = null
	_shader_mat = null
