extends RefCounted
## 四角色领域脚下旋涡气场装饰层（参考 sketch:portal_preview MIT）。
## 0=whale 深海同心浪涡；1=claude 绯金刻纹律令旋；2=chatgpt 圣白放射日轮光；3=gemini 紫青双螺旋星云。
## 仅在桌面高配/有头环境挂载克制半径的地面旋涡，确保 0 无头/低配开销与 0 ObjectDB 泄漏。

const SHADER_PORTAL: Shader = preload("res://shaders/portal_swirl_accent.gdshader")
const CLAUDE_DOMAIN_MODE: int = 1
const CLAUDE_ORANGE_RED: Color = Color(0.96, 0.38, 0.18, 1.0)
const CHATGPT_HOLY_WHITE: Color = Color(0.94, 0.97, 1.0, 1.0)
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
	var mode: int = int(domain_info.get("mode", 0))
	if mode == CLAUDE_DOMAIN_MODE:
		# 对齐 Claude 建模主色：采用绯红暖橙金。
		return CLAUDE_ORANGE_RED
	if mode == 2:
		# 对齐 ChatGPT 白龙娘圣白日轮基调。
		return CHATGPT_HOLY_WHITE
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


static func resolve_style(context_node: Node, accent: Color, style_override: int = -1) -> int:
	if style_override >= 0 and style_override <= 3:
		return style_override
	var cur: Node = context_node
	for _step: int in range(3):
		if cur == null:
			break
		if "active_char_id" in cur:
			match str(cur.get("active_char_id")).to_lower():
				"whale": return 0
				"claude": return 1
				"chatgpt": return 2
				"gemini": return 3
		cur = cur.get_parent()
	if accent.r > 0.65 and accent.r > accent.b * 1.4:
		return 1
	if accent.r > 0.80 and accent.g > 0.82 and accent.b > 0.84:
		return 2
	if accent.r > 0.38 and accent.b > 0.65:
		return 3
	if accent.g > 0.72 and accent.b > 0.75:
		return 2
	return 0


static func _apply_style_uniforms(mat: ShaderMaterial, style: int, accent: Color, fade: float) -> void:
	var primary_c: Color = accent
	var secondary_c: Color = Color(0.32, 0.90, 0.92, 1.0)
	var core_c: Color = Color(accent.r * 0.14, accent.g * 0.09, accent.b * 0.12, 1.0)
	var speed: float = 0.90
	var turns: float = 2.8
	var power: float = 1.15
	match style:
		0:
			# Whale：深海同心浪涡
			primary_c = accent.lerp(Color(0.14, 0.58, 1.0, 1.0), 0.25)
			secondary_c = Color(0.34, 0.92, 0.96, 1.0)
			core_c = Color(0.02, 0.06, 0.14, 1.0)
			speed = 0.86
			turns = 2.6
			power = 1.14
		1:
			# Claude：绯金刻纹律令旋
			primary_c = accent
			secondary_c = Color(0.98, 0.78, 0.30, 1.0)
			core_c = Color(0.10, 0.02, 0.02, 1.0)
			speed = 0.94
			turns = 3.2
			power = 1.22
		2:
			# ChatGPT：圣白放射日轮光
			primary_c = CHATGPT_HOLY_WHITE.lerp(accent, 0.22)
			secondary_c = Color(1.0, 0.90, 0.56, 1.0)
			core_c = Color(0.24, 0.32, 0.44, 1.0)
			speed = 1.06
			turns = 2.4
			power = 1.32
		_:
			# Gemini：紫青双螺旋星云
			primary_c = accent.lerp(Color(0.62, 0.36, 1.0, 1.0), 0.25)
			secondary_c = Color(0.26, 0.92, 1.0, 1.0)
			core_c = Color(0.07, 0.03, 0.14, 1.0)
			speed = 1.46
			turns = 4.2
			power = 1.26
	mat.set_shader_parameter(&"u_style", style)
	mat.set_shader_parameter(&"u_accent", primary_c)
	mat.set_shader_parameter(&"u_secondary", secondary_c)
	mat.set_shader_parameter(&"u_core_color", core_c)
	mat.set_shader_parameter(&"u_speed", speed)
	mat.set_shader_parameter(&"u_swirl_turns", turns)
	mat.set_shader_parameter(&"u_intensity", power)
	mat.set_shader_parameter(&"u_fade", fade)


static func attach(parent: Node3D, radius: float, accent: Color, low_perf: bool, style_override: int = -1) -> MeshInstance3D:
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
	var style: int = resolve_style(parent, accent, style_override)
	_apply_style_uniforms(mat, style, accent, 1.0)

	var mesh_node: MeshInstance3D = MeshInstance3D.new()
	mesh_node.name = "PortalSwirlAccent"
	mesh_node.mesh = plane
	mesh_node.position = Vector3(0.0, ACCENT_Y_OFFSET, 0.0)
	mesh_node.material_override = mat
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh_node)
	return mesh_node


static func update_accent(mesh: MeshInstance3D, radius: float, accent: Color, fade: float, style_override: int = -1) -> void:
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
		var style: int = resolve_style(mesh.get_parent(), accent, style_override)
		_apply_style_uniforms(mat, style, accent, clamped_fade)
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
