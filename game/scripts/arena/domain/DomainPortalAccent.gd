extends RefCounted
## 领域核心旋涡装饰层（参考 sketch:portal_preview MIT）。
## 仅在桌面高配/有头环境挂载克制半径的地面旋涡，确保 0 无头/低配开销与 0 ObjectDB 泄漏。

const SHADER_PORTAL: Shader = preload("res://shaders/portal_swirl_accent.gdshader")
const CLAUDE_DOMAIN_MODE: int = 1
const CLAUDE_ORANGE_RED: Color = Color(0.96, 0.38, 0.18, 1.0)
const ACCENT_RADIUS_RATIO: float = 0.24
const ACCENT_RADIUS_MIN: float = 2.8
const ACCENT_RADIUS_MAX: float = 5.2
const ACCENT_Y_OFFSET: float = 0.05
const DEFAULT_RADIUS: float = 16.0
const RENDER_PRIORITY: int = -9


static func compute_accent_radius(radius: float) -> float:
	var safe_radius: float = radius if is_finite(radius) and radius > 0.0 else DEFAULT_RADIUS
	return clampf(safe_radius * ACCENT_RADIUS_RATIO, ACCENT_RADIUS_MIN, ACCENT_RADIUS_MAX)


static func _domain_single_color(domain_info: Dictionary) -> Color:
	if int(domain_info.get("mode", 0)) == CLAUDE_DOMAIN_MODE:
		# 对齐 Claude 建模主色：采用暖橙红色而非蓝紫。
		return CLAUDE_ORANGE_RED
	var raw_primary: Variant = domain_info.get("primary", Color.CYAN)
	if raw_primary is Color:
		return raw_primary as Color
	return Color.CYAN


static func resolve_domain_accent(domain_a: Dictionary, domain_b: Dictionary, clash_active: bool) -> Color:
	var color_a: Color = _domain_single_color(domain_a)
	if not clash_active:
		return color_a
	var color_b: Color = _domain_single_color(domain_b)
	return color_a.lerp(color_b, 0.5)


static func _derive_core_color(accent: Color) -> Color:
	return Color(accent.r * 0.14, accent.g * 0.09, accent.b * 0.12, 1.0)


static func attach(parent: Node3D, radius: float, accent: Color, low_perf: bool) -> MeshInstance3D:
	if DisplayServer.get_name() == "headless" or low_perf or OS.has_feature("mobile"):
		return null
	if parent == null or not is_instance_valid(parent):
		return null
	var accent_radius: float = compute_accent_radius(radius)
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2.ONE * (accent_radius * 2.0)

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SHADER_PORTAL
	mat.render_priority = RENDER_PRIORITY
	mat.set_shader_parameter(&"u_accent", accent)
	mat.set_shader_parameter(&"u_core_color", _derive_core_color(accent))
	mat.set_shader_parameter(&"u_fade", 1.0)

	var mesh_node: MeshInstance3D = MeshInstance3D.new()
	mesh_node.name = "PortalSwirlAccent"
	mesh_node.mesh = plane
	mesh_node.position = Vector3(0.0, ACCENT_Y_OFFSET, 0.0)
	mesh_node.material_override = mat
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh_node)
	return mesh_node


static func update_accent(mesh: MeshInstance3D, radius: float, accent: Color, fade: float) -> void:
	if mesh == null or not is_instance_valid(mesh):
		return
	var accent_radius: float = compute_accent_radius(radius)
	var target_size: Vector2 = Vector2.ONE * (accent_radius * 2.0)
	var plane: PlaneMesh = mesh.mesh as PlaneMesh
	if plane != null and plane.size != target_size:
		plane.size = target_size
	var clamped_fade: float = clampf(fade, 0.0, 1.0) if is_finite(fade) else 0.0
	var mat: ShaderMaterial = mesh.material_override as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"u_accent", accent)
		mat.set_shader_parameter(&"u_core_color", _derive_core_color(accent))
		mat.set_shader_parameter(&"u_fade", clamped_fade)
	mesh.visible = clamped_fade > 0.005


static func clear(mesh: MeshInstance3D) -> void:
	if mesh == null or not is_instance_valid(mesh):
		return
	var parent_node: Node = mesh.get_parent()
	if parent_node != null:
		parent_node.remove_child(mesh)
	mesh.material_override = null
	mesh.mesh = null
	if not mesh.is_queued_for_deletion():
		mesh.free()
