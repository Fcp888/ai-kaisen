extends RefCounted
## 场馆外缘高空风摆垂幅战旗挂件（零外部贴图纯程序化，灵感源自 GDQuest Flag3DDemo MIT）。
## 对称布置于看台外圈高杆，避开牌楼、火炬柱与玩家跑酷动线；无头/低配/移动端自动跳过，无 Timer/Tween。

const BANNER_SHADER: Shader = preload("res://shaders/wind_banner.gdshader")
const ROOT_NAME: String = "WindBannerFxRoot"
const DEFAULT_BANNER_COUNT: int = 8
const BANNER_WIDTH: float = 1.48
const BANNER_HEIGHT: float = 5.40
const POLE_BASE_Y: float = 4.20
const POLE_HEIGHT: float = 10.20


static func attach(root: Node3D, arena_r: float, theme: Dictionary, low_perf: bool = false) -> void:
	if root == null or not is_instance_valid(root):
		return
	if DisplayServer.get_name() == "headless" or low_perf or OS.has_feature("mobile"):
		return
	if root.get_node_or_null(ROOT_NAME) != null:
		return

	var palette: Dictionary = _resolve_palette(theme)
	var primary: Color = palette["primary"] as Color
	var secondary: Color = palette["secondary"] as Color
	var accent: Color = palette["accent"] as Color
	var pole_col: Color = palette["pole"] as Color

	var raw_count: int = int(theme.get("count", DEFAULT_BANNER_COUNT))
	var count: int = clampi(raw_count, 4, 8)
	var ring_r: float = maxf(arena_r, 12.0) + 10.2

	var container: Node3D = Node3D.new()
	container.name = ROOT_NAME

	var cloth_mesh: QuadMesh = _make_cloth_mesh()
	var pole_mesh: CylinderMesh = _make_cylinder(0.09, 0.12, POLE_HEIGHT, 8)
	var bar_mesh: CylinderMesh = _make_cylinder(0.055, 0.055, BANNER_WIDTH + 0.56, 8)
	var finial_mesh: SphereMesh = SphereMesh.new()
	finial_mesh.radius = 0.16
	finial_mesh.height = 0.32
	finial_mesh.radial_segments = 8
	finial_mesh.rings = 4

	var pole_mat: StandardMaterial3D = _make_metal_material(pole_col, 0.42, 0.62, Color.BLACK, 0.0)
	var trim_mat: StandardMaterial3D = _make_metal_material(accent, 0.28, 0.78, accent, 0.45)

	# 偏移 PI/8 对称穿插在四座牌楼（0/90/180/270°）与火炬柱之间，绝不遮挡视线与跑酷动线
	var angle_offset: float = PI / float(count)
	for i: int in range(count):
		var ang: float = TAU * float(i) / float(count) + angle_offset
		var px: float = cos(ang) * ring_r
		var pz: float = sin(ang) * ring_r
		var inward_yaw: float = atan2(-px, -pz)

		var anchor: Node3D = Node3D.new()
		anchor.name = "WindBanner_%d" % i
		anchor.position = Vector3(px, POLE_BASE_Y, pz)
		anchor.rotation.y = inward_yaw

		# 旗杆立柱（微向后偏 0.22m，保证垂幅向前自然悬垂不穿模）
		var pole: MeshInstance3D = _make_mesh_node(pole_mesh, pole_mat)
		pole.position = Vector3(0.0, POLE_HEIGHT * 0.5, -0.22)
		anchor.add_child(pole)

		# 顶部横杆
		var bar_y: float = POLE_HEIGHT - 0.55
		var bar: MeshInstance3D = _make_mesh_node(bar_mesh, trim_mat)
		bar.position = Vector3(0.0, bar_y, 0.0)
		bar.rotation.z = PI * 0.5
		anchor.add_child(bar)

		# 杆顶星辉球饰
		var finial: MeshInstance3D = _make_mesh_node(finial_mesh, trim_mat)
		finial.position = Vector3(0.0, POLE_HEIGHT + 0.14, -0.22)
		anchor.add_child(finial)

		# 垂幅战旗（金/蓝/紫交替，错开相位形成自然连绵风浪）
		var cloth_col: Color = primary if i % 2 == 0 else secondary
		var banner_mat: ShaderMaterial = _make_banner_material(cloth_col, accent, float(i) * 0.87)
		var banner: MeshInstance3D = _make_mesh_node(cloth_mesh, banner_mat)
		banner.position = Vector3(0.0, bar_y - BANNER_HEIGHT * 0.5 - 0.04, 0.0)
		banner.extra_cull_margin = 1.2
		anchor.add_child(banner)

		container.add_child(anchor)

	root.add_child(container)


static func _resolve_palette(theme: Dictionary) -> Dictionary:
	var primary: Color = Color(0.14, 0.30, 0.66)
	var secondary: Color = Color(0.40, 0.20, 0.64)
	var accent: Color = Color(0.96, 0.78, 0.38)
	var pole: Color = Color(0.18, 0.21, 0.32)

	var p_val: Variant = theme.get("primary")
	if p_val is Color:
		primary = p_val as Color
	var s_val: Variant = theme.get("secondary")
	if s_val is Color:
		secondary = s_val as Color
	var a_val: Variant = theme.get("accent")
	if a_val is Color:
		accent = a_val as Color
	var pole_val: Variant = theme.get("pole")
	if pole_val is Color:
		pole = pole_val as Color

	return {
		"primary": primary,
		"secondary": secondary,
		"accent": accent,
		"pole": pole,
	}


static func _make_cloth_mesh() -> QuadMesh:
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(BANNER_WIDTH, BANNER_HEIGHT)
	qm.subdivide_width = 5
	qm.subdivide_depth = 14
	return qm


static func _make_cylinder(top_r: float, bottom_r: float, height: float, segs: int) -> CylinderMesh:
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bottom_r
	cm.height = height
	cm.radial_segments = segs
	return cm


static func _make_metal_material(
	col: Color,
	roughness: float,
	metallic: float,
	emit_col: Color,
	emit_energy: float
) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = roughness
	mat.metallic = metallic
	if emit_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emit_col
		mat.emission_energy_multiplier = emit_energy
	return mat


static func _make_banner_material(cloth_col: Color, accent: Color, phase: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = BANNER_SHADER
	mat.set_shader_parameter("u_cloth_color", cloth_col)
	mat.set_shader_parameter("u_cloth_deep", cloth_col.darkened(0.48))
	mat.set_shader_parameter("u_accent_color", accent)
	mat.set_shader_parameter("u_wave_size", 0.34)
	mat.set_shader_parameter("u_face_distortion", 0.42)
	mat.set_shader_parameter("u_wind_speed", 1.35)
	mat.set_shader_parameter("u_phase", phase)
	mat.set_shader_parameter("u_glow_strength", 0.85)
	mat.set_shader_parameter("u_anim_scale", 1.0)
	return mat


static func _make_mesh_node(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
