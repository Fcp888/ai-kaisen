extends RefCounted
## 远景山脊外圈风摆松林/林冠挂件（单个 MultiMeshInstance3D，零外部贴图纯程序化）。
## 参考 gdq3d:WindTreesDemo (MIT)；配色随舞台自适应，不阻挡场内视线与跑酷动线。
## 无头/低配/移动端自动跳过，零 Timer/Tween，随父节点退树自动释放。

const TREE_SHADER: Shader = preload("res://shaders/wind_tree_canopy.gdshader")
const StageThemes: GDScript = preload("res://scripts/arena/builder/StageThemes.gd")
const NODE_NAME: String = "DistantWindTrees"

var _mmi: MultiMeshInstance3D = null
var _multimesh: MultiMesh = null
var _shader_mat: ShaderMaterial = null


static func can_spawn(low_perf: bool = false) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if low_perf or OS.has_feature("mobile"):
		return false
	return true


func attach(parent: Node3D, radius: float, frozen: bool, stage_mode: int = -1, low_perf: bool = false) -> bool:
	if parent == null or not is_instance_valid(parent):
		return false
	if not can_spawn(low_perf) or parent.get_node_or_null(NODE_NAME) != null:
		return false

	var resolved_mode: int = stage_mode if stage_mode >= 0 else (
		StageThemes.FROST_CITADEL if frozen else StageThemes.BAMBOO_VALLEY
	)
	var palette: Dictionary = _resolve_palette(resolved_mode)

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = TREE_SHADER
	_shader_mat.set_shader_parameter("base_color", palette["base"] as Color)
	_shader_mat.set_shader_parameter("top_color", palette["top"] as Color)
	_shader_mat.set_shader_parameter("haze_color", palette["haze"] as Color)
	_shader_mat.set_shader_parameter("sway_strength", float(palette["sway"]))
	_shader_mat.set_shader_parameter("u_dim", 1.0)

	var tree_count: int = 40 if frozen else 56
	var extra: float = maxf(0.0, radius - 40.0) * 1.4
	var scale_y_factor: float = 1.0 + extra * 0.012
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20270103 if frozen else 20270101

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = _build_pine_mesh()
	_multimesh.instance_count = tree_count

	for i: int in range(tree_count):
		var far_band: bool = (i % 3 == 2)
		var angle: float = TAU * float(i) / float(tree_count) + rng.randf_range(-0.045, 0.045)
		var dist_off: float = rng.randf_range(38.0, 48.0) if far_band else rng.randf_range(26.0, 35.0)
		var dist: float = radius + dist_off + extra
		var pos_y: float = rng.randf_range(-9.5, -5.5) if far_band else rng.randf_range(-11.8, -8.2)
		var pos: Vector3 = Vector3(cos(angle) * dist, pos_y, sin(angle) * dist)

		var yaw: float = rng.randf_range(0.0, TAU)
		var tree_h: float = (rng.randf_range(13.5, 21.0) if far_band else rng.randf_range(10.5, 17.5)) * scale_y_factor
		var tree_w: float = tree_h * rng.randf_range(0.28, 0.38)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(tree_w, tree_h, tree_w))
		_multimesh.set_instance_transform(i, Transform3D(basis, pos))

		var phase: float = rng.randf_range(0.0, TAU)
		var sway_mul: float = rng.randf_range(0.75, 1.25)
		var tint_var: float = rng.randf_range(0.0, 1.0)
		var haze_amt: float = rng.randf_range(0.45, 0.72) if far_band else rng.randf_range(0.14, 0.34)
		_multimesh.set_instance_custom_data(i, Color(phase, sway_mul, tint_var, haze_amt))

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = NODE_NAME
	_mmi.multimesh = _multimesh
	_mmi.material_override = _shader_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 3.5
	parent.add_child(_mmi)
	return true


func set_domain_dim(blend: float) -> void:
	if _shader_mat != null:
		var dim_val: float = lerpf(1.0, 0.18, clampf(blend, 0.0, 1.0))
		_shader_mat.set_shader_parameter("u_dim", dim_val)


static func _resolve_palette(mode: int) -> Dictionary:
	match mode:
		StageThemes.SKY_ISLANDS:
			return {"base": Color(0.14, 0.34, 0.34), "top": Color(0.76, 0.78, 0.44), "haze": Color(0.56, 0.72, 0.68), "sway": 0.78}
		StageThemes.STAR_TEMPLE:
			return {"base": Color(0.14, 0.13, 0.30), "top": Color(0.46, 0.38, 0.74), "haze": Color(0.28, 0.24, 0.48), "sway": 0.62}
		StageThemes.FROST_CITADEL:
			return {"base": Color(0.12, 0.22, 0.36), "top": Color(0.60, 0.80, 0.92), "haze": Color(0.29, 0.42, 0.55), "sway": 0.52}
		StageThemes.CYBER_TOWER:
			return {"base": Color(0.05, 0.18, 0.26), "top": Color(0.18, 0.64, 0.72), "haze": Color(0.12, 0.30, 0.42), "sway": 0.58}
		_:
			return {"base": Color(0.08, 0.23, 0.18), "top": Color(0.32, 0.62, 0.42), "haze": Color(0.36, 0.52, 0.45), "sway": 0.72}


static func _build_pine_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_frustum(st, 0.0, 0.28, 0.14, 0.08, 5, 0.0, 0.12)
	_add_frustum(st, 0.20, 0.58, 0.58, 0.12, 6, 0.20, 1.0)
	_add_frustum(st, 0.44, 0.80, 0.46, 0.09, 6, 0.55, 1.0)
	_add_frustum(st, 0.68, 1.00, 0.32, 0.00, 6, 0.90, 1.0)
	st.generate_normals()
	return st.commit()


static func _add_frustum(
	st: SurfaceTool, y0: float, y1: float, r0: float, r1: float,
	sides: int, yaw_off: float, uv_x_rim: float
) -> void:
	for s: int in range(sides):
		var a0: float = TAU * float(s) / float(sides) + yaw_off
		var a1: float = TAU * float(s + 1) / float(sides) + yaw_off
		var b0: Vector3 = Vector3(cos(a0) * r0, y0, sin(a0) * r0)
		var b1: Vector3 = Vector3(cos(a1) * r0, y0, sin(a1) * r0)
		var t0: Vector3 = Vector3(cos(a0) * r1, y1, sin(a0) * r1)
		var t1: Vector3 = Vector3(cos(a1) * r1, y1, sin(a1) * r1)
		st.set_uv(Vector2(uv_x_rim, y0))
		st.add_vertex(b0)
		st.set_uv(Vector2(uv_x_rim, y0))
		st.add_vertex(b1)
		st.set_uv(Vector2(uv_x_rim * 0.5, y1))
		st.add_vertex(t1)
		if r1 > 0.001:
			st.set_uv(Vector2(uv_x_rim, y0))
			st.add_vertex(b0)
			st.set_uv(Vector2(uv_x_rim * 0.5, y1))
			st.add_vertex(t1)
			st.set_uv(Vector2(uv_x_rim * 0.5, y1))
			st.add_vertex(t0)
