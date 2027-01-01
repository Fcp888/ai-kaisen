extends Node3D
## 青竹林谷外圈风吹草叶装饰（基于单个 MultiMeshInstance3D 与纯程序化顶点风摆着色器）。
## 灵感源自 gdq3d:WindGrassDemo (MIT)；无头/移动端/低配模式下 0 创建、0 开销，退树即净。

const WIND_FOLIAGE_SHADER: Shader = preload("res://shaders/wind_foliage.gdshader")
const TUFT_COUNT: int = 88
const BLADES_PER_TUFT: int = 6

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
	name = "StageFoliageFx"
	set_process(false)
	if not can_spawn(low_perf):
		return false

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = WIND_FOLIAGE_SHADER
	_shader_mat.set_shader_parameter("u_base_color", Color(0.13, 0.34, 0.16, 1.0))
	_shader_mat.set_shader_parameter("u_tip_color", Color(0.54, 0.78, 0.31, 1.0))
	_shader_mat.set_shader_parameter("u_warm_tip", Color(0.86, 0.90, 0.44, 1.0))
	_shader_mat.set_shader_parameter("u_wind_dir", Vector2(0.86, 0.51))
	_shader_mat.set_shader_parameter("u_wind_speed", 1.65)
	_shader_mat.set_shader_parameter("u_wind_strength", 0.28)
	_shader_mat.set_shader_parameter("u_gust_scale", 0.19)
	_shader_mat.set_shader_parameter("u_dim", 1.0)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261231
	var tuft_mesh: ArrayMesh = _build_tuft_mesh(rng)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = tuft_mesh
	_multimesh.instance_count = TUFT_COUNT

	for i: int in range(TUFT_COUNT):
		var angle: float = TAU * float(i) / float(TUFT_COUNT) + rng.randf_range(-0.045, 0.045)
		var out_dir: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		var ring_offset: float = rng.randf_range(0.35, 3.15)
		var pos: Vector3 = out_dir * (radius + ring_offset)
		pos.y = -0.04
		var yaw: float = rng.randf_range(0.0, TAU)
		var scale_xz: float = rng.randf_range(0.75, 1.32)
		var scale_y: float = rng.randf_range(0.72, 1.38)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(scale_xz, scale_y, scale_xz))
		_multimesh.set_instance_transform(i, Transform3D(basis, pos))

		var phase: float = rng.randf_range(0.0, TAU)
		var sway_mul: float = rng.randf_range(0.75, 1.28)
		var tint_mix: float = rng.randf_range(0.0, 1.0)
		_multimesh.set_instance_custom_data(i, Color(phase, sway_mul, tint_mix, scale_y))

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "WindGrassRing"
	_mmi.multimesh = _multimesh
	_mmi.material_override = _shader_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 1.2
	add_child(_mmi)
	return true


func set_low_perf(enabled: bool) -> void:
	_low_perf_hidden = enabled or OS.has_feature("mobile")
	if _mmi != null and is_instance_valid(_mmi):
		_mmi.visible = not _low_perf_hidden


func set_domain_dim(blend: float) -> void:
	if _shader_mat != null:
		var dim_val: float = lerpf(1.0, 0.14, clampf(blend, 0.0, 1.0))
		_shader_mat.set_shader_parameter("u_dim", dim_val)


func _build_tuft_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(BLADES_PER_TUFT):
		var yaw: float = TAU * float(i) / float(BLADES_PER_TUFT) + rng.randf_range(-0.28, 0.28)
		var dir_x: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))
		var side_z: Vector3 = Vector3(-sin(yaw), 0.0, cos(yaw))
		var root_off: Vector3 = dir_x * rng.randf_range(0.04, 0.24)
		var height: float = rng.randf_range(0.46, 0.94)
		var lean: float = rng.randf_range(0.14, 0.36)
		var half_w: float = rng.randf_range(0.042, 0.068)

		var b_l: Vector3 = root_off - side_z * half_w
		var b_r: Vector3 = root_off + side_z * half_w
		var m_center: Vector3 = root_off + dir_x * (lean * 0.38) + Vector3.UP * (height * 0.52)
		var m_l: Vector3 = m_center - side_z * (half_w * 0.58)
		var m_r: Vector3 = m_center + side_z * (half_w * 0.58)
		var tip: Vector3 = root_off + dir_x * lean + Vector3.UP * height

		# 下段双三角（UV.y 从 1.0 过渡到 0.48）
		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(b_l)
		st.set_uv(Vector2(1.0, 1.0))
		st.add_vertex(b_r)
		st.set_uv(Vector2(1.0, 0.48))
		st.add_vertex(m_r)

		st.set_uv(Vector2(0.0, 1.0))
		st.add_vertex(b_l)
		st.set_uv(Vector2(1.0, 0.48))
		st.add_vertex(m_r)
		st.set_uv(Vector2(0.0, 0.48))
		st.add_vertex(m_l)

		# 上段叶尖三角（UV.y 收敛至 0.0）
		st.set_uv(Vector2(0.0, 0.48))
		st.add_vertex(m_l)
		st.set_uv(Vector2(1.0, 0.48))
		st.add_vertex(m_r)
		st.set_uv(Vector2(0.5, 0.0))
		st.add_vertex(tip)

	st.generate_normals()
	return st.commit()


func _exit_tree() -> void:
	set_process(false)
	_mmi = null
	_multimesh = null
	_shader_mat = null
