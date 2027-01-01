extends RefCounted
## 青竹林谷外围清雅山花丛（单个 MultiMeshInstance3D，零外部贴图，灵感源自 sketch:flower_field, MIT）。
## 无头、移动端或低配模式下自动跳过创建，0 GPU 开销，无 Timer/Tween，随父节点释放无泄漏。

const FLOWER_SHADER: Shader = preload("res://shaders/stylized_flower.gdshader")
const CLUSTER_COUNT: int = 92
const STEM_COUNT: int = 3
const LEAF_COUNT: int = 4
const PETAL_COUNT: int = 5

var _mmi: MultiMeshInstance3D = null
var _multimesh: MultiMesh = null
var _shader_mat: ShaderMaterial = null


static func can_spawn(low_perf: bool = false) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if low_perf or OS.has_feature("mobile"):
		return false
	return true


func attach(parent: Node3D, arena_r: float, low_perf: bool = false) -> bool:
	if parent == null or not is_instance_valid(parent):
		return false
	if not can_spawn(low_perf):
		return false

	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = FLOWER_SHADER
	_shader_mat.set_shader_parameter("u_dim", 1.0)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2026123102
	var cluster_mesh: ArrayMesh = _build_cluster_mesh(rng)

	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = cluster_mesh
	_multimesh.instance_count = CLUSTER_COUNT

	# 布置在青竹林谷外围竹根/台基边沿（arena_r * 0.86 ~ arena_r * 1.06），避开中心交战区、高台与跑酷路线
	for i: int in range(CLUSTER_COUNT):
		var angle: float = TAU * float(i) / float(CLUSTER_COUNT) + rng.randf_range(-0.032, 0.032)
		var ring_ratio: float = rng.randf_range(0.86, 1.06)
		# 月门正前方（-Z 附近）略向外退，避免与石门底座和出入口视线重叠
		var dir_x: float = cos(angle)
		var dir_z: float = sin(angle)
		if dir_z < -0.92 and absf(dir_x) < 0.28:
			ring_ratio = rng.randf_range(0.95, 1.05)
		var dist: float = arena_r * ring_ratio
		var pos: Vector3 = Vector3(dir_x * dist, -0.02, dir_z * dist)

		var yaw: float = rng.randf_range(0.0, TAU)
		var s_xz: float = rng.randf_range(0.76, 1.24)
		var s_y: float = rng.randf_range(0.78, 1.28)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(Vector3(s_xz, s_y, s_xz))
		_multimesh.set_instance_transform(i, Transform3D(basis, pos))

		var phase: float = rng.randf_range(0.0, TAU)
		var hue_slot: float = rng.randf()
		var sway_mul: float = rng.randf_range(0.78, 1.24)
		var bloom_val: float = rng.randf_range(0.85, 1.15)
		_multimesh.set_instance_custom_data(i, Color(phase, hue_slot, sway_mul, bloom_val))

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "BambooFlowerField"
	_mmi.multimesh = _multimesh
	_mmi.material_override = _shader_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 1.0
	parent.add_child(_mmi)
	return true


func set_low_perf(enabled: bool) -> void:
	if _mmi != null and is_instance_valid(_mmi):
		_mmi.visible = not (enabled or OS.has_feature("mobile"))


func set_domain_dim(blend: float) -> void:
	if _shader_mat != null:
		var dim_val: float = lerpf(1.0, 0.14, clampf(blend, 0.0, 1.0))
		_shader_mat.set_shader_parameter("u_dim", dim_val)


func _build_cluster_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 1) 基部四片舒展嫩绿护叶
	for l: int in range(LEAF_COUNT):
		var yaw: float = TAU * float(l) / float(LEAF_COUNT) + rng.randf_range(-0.22, 0.22)
		_add_leaf_blade(st, yaw, rng.randf_range(0.26, 0.42), rng.randf_range(0.16, 0.28))

	# 2) 三支高低错落的花茎与星形/十字花冠
	for s: int in range(STEM_COUNT):
		var yaw: float = TAU * float(s) / float(STEM_COUNT) + 0.35 + rng.randf_range(-0.25, 0.25)
		var radial: float = rng.randf_range(0.05, 0.18)
		var base_pos: Vector3 = Vector3(cos(yaw) * radial, 0.0, sin(yaw) * radial)
		var stem_h: float = 0.38 + float(s) * 0.11 + rng.randf_range(-0.04, 0.05)
		var lean: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw)) * rng.randf_range(0.05, 0.13)
		var top_pos: Vector3 = base_pos + lean + Vector3.UP * stem_h
		_add_stem_cross(st, base_pos, top_pos, 0.018)
		_add_star_blossom(st, top_pos, yaw, rng.randf_range(0.13, 0.19))

	st.generate_normals()
	return st.commit()


func _add_leaf_blade(st: SurfaceTool, yaw: float, height: float, reach: float) -> void:
	var dir: Vector3 = Vector3(cos(yaw), 0.0, sin(yaw))
	var side: Vector3 = Vector3(-sin(yaw), 0.0, cos(yaw)) * 0.048
	var root: Vector3 = dir * 0.02
	var mid: Vector3 = root + dir * (reach * 0.55) + Vector3.UP * (height * 0.62)
	var tip: Vector3 = root + dir * reach + Vector3.UP * height
	var stem_c: Color = Color(0.0, 0.0, 0.0, 1.0)

	_tri(st, root - side, root + side, mid + side * 0.65, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.55), stem_c)
	_tri(st, root - side, mid + side * 0.65, mid - side * 0.65, Vector2(0.0, 1.0), Vector2(1.0, 0.55), Vector2(0.0, 0.55), stem_c)
	_tri(st, mid - side * 0.65, mid + side * 0.65, tip, Vector2(0.0, 0.55), Vector2(1.0, 0.55), Vector2(0.5, 0.28), stem_c)


func _add_stem_cross(st: SurfaceTool, base_pos: Vector3, top_pos: Vector3, half_w: float) -> void:
	var stem_c: Color = Color(0.0, 0.0, 0.0, 1.0)
	for axis: Vector3 in [Vector3(half_w, 0.0, 0.0), Vector3(0.0, 0.0, half_w)]:
		var b0: Vector3 = base_pos - axis
		var b1: Vector3 = base_pos + axis
		var t0: Vector3 = top_pos - axis * 0.65
		var t1: Vector3 = top_pos + axis * 0.65
		_tri(st, b0, b1, t1, Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.14), stem_c)
		_tri(st, b0, t1, t0, Vector2(0.0, 1.0), Vector2(1.0, 0.14), Vector2(0.0, 0.14), stem_c)


func _add_star_blossom(st: SurfaceTool, center: Vector3, yaw_off: float, radius: float) -> void:
	var c_core: Color = Color(1.0, 0.0, 0.0, 1.0)
	var uv_top: Vector2 = Vector2(0.5, 0.02)
	for p: int in range(PETAL_COUNT):
		var ang: float = yaw_off + TAU * float(p) / float(PETAL_COUNT)
		var dir: Vector3 = Vector3(cos(ang), 0.0, sin(ang))
		var side: Vector3 = Vector3(-sin(ang), 0.0, cos(ang)) * (radius * 0.34)
		var mid: Vector3 = center + dir * (radius * 0.52) + Vector3.UP * (radius * 0.22)
		var tip: Vector3 = center + dir * radius + Vector3.UP * (radius * 0.30)
		var ang_n: float = float(p) / float(PETAL_COUNT)
		var c_mid: Color = Color(1.0, 0.55, ang_n, 1.0)
		var c_tip: Color = Color(1.0, 1.0, ang_n, 1.0)

		_tri_c(st, center, mid - side, tip, uv_top, Vector2(0.2, 0.05), Vector2(0.5, 0.0), c_core, c_mid, c_tip)
		_tri_c(st, center, tip, mid + side, uv_top, Vector2(0.5, 0.0), Vector2(0.8, 0.05), c_core, c_tip, c_mid)

	# 十字立体花心瓣片，保证平视视角下也有饱满花冠轮廓
	for k: int in range(2):
		var ang: float = yaw_off + float(k) * PI * 0.5
		var span: Vector3 = Vector3(cos(ang), 0.0, sin(ang)) * (radius * 0.58)
		var up_v: Vector3 = Vector3.UP * (radius * 0.56)
		var c_edge: Color = Color(1.0, 0.88, float(k) * 0.5, 1.0)
		_tri_c(st, center - span, center + span, center + up_v, Vector2(0.0, 0.08), Vector2(1.0, 0.08), Vector2(0.5, 0.0), c_edge, c_edge, c_core)


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, col: Color) -> void:
	_tri_c(st, a, b, c, ua, ub, uc, col, col, col)


func _tri_c(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ca: Color, cb: Color, cc: Color) -> void:
	st.set_color(ca)
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(uc)
	st.add_vertex(c)
