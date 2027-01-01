extends RefCounted
## 角色六边形力场护盾材质构建与受击脉冲更新（低配/移动端自动回退轻量 StandardMaterial3D）。

const HEX_SHIELD_SHADER: Shader = preload("res://shaders/hex_force_field.gdshader")
const DEFAULT_SHIELD_COLOR: Color = Color(0.18, 0.78, 1.0, 1.0)
const HIT_FLASH_COLOR: Color = Color(0.86, 0.98, 1.0, 1.0)
const BASE_SHADER_ALPHA: float = 0.46
const LOW_PERF_BASE_ALPHA: float = 0.17
const DEFAULT_SHIELD_DURATION: float = 3.0
const FLASH_PULSE_REF_SEC: float = 0.12
const META_BASE_COLOR: StringName = &"shield_base_color"


static func build_shield_material(accent: Color, low_perf: bool) -> Material:
	var tint: Color = _resolve_shield_color(accent)
	if low_perf or OS.has_feature("mobile") or HEX_SHIELD_SHADER == null:
		return _build_fallback_material(tint)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = HEX_SHIELD_SHADER
	mat.set_shader_parameter(&"u_color", tint)
	mat.set_shader_parameter(&"u_alpha", 0.0)
	mat.set_shader_parameter(&"u_pulse", 0.0)
	mat.set_shader_parameter(&"u_hex_scale", 9.0)
	mat.set_shader_parameter(&"u_scan_speed", 0.65)
	return mat


static func update_shield_pulse(mat: Material, active: bool, shield_ratio: float, hit_pulse: float) -> void:
	if mat == null:
		return
	var ratio: float = clampf(shield_ratio, 0.0, 1.0)
	var pulse: float = clampf(hit_pulse, 0.0, 1.5)
	if mat is ShaderMaterial:
		var smat: ShaderMaterial = mat as ShaderMaterial
		if not active:
			smat.set_shader_parameter(&"u_alpha", 0.0)
			smat.set_shader_parameter(&"u_pulse", 0.0)
			return
		var ratio_curve: float = 0.55 + 0.45 * smoothstep(0.0, 0.25, ratio)
		var alpha: float = clampf(BASE_SHADER_ALPHA * ratio_curve + pulse * 0.22, 0.16, 0.88)
		smat.set_shader_parameter(&"u_alpha", alpha)
		smat.set_shader_parameter(&"u_pulse", pulse)
		return
	if mat is StandardMaterial3D:
		var std_mat: StandardMaterial3D = mat as StandardMaterial3D
		var base_col: Color = _read_base_color(std_mat)
		if not active:
			std_mat.albedo_color = Color(base_col.r, base_col.g, base_col.b, LOW_PERF_BASE_ALPHA)
			return
		var ratio_curve: float = 0.55 + 0.45 * smoothstep(0.0, 0.25, ratio)
		var pulsed: Color = base_col.lerp(HIT_FLASH_COLOR, clampf(pulse * 0.55, 0.0, 0.72))
		pulsed.a = clampf(LOW_PERF_BASE_ALPHA * ratio_curve + pulse * 0.20, 0.10, 0.48)
		std_mat.albedo_color = pulsed


static func compute_shield_ratio(shield_timer: float) -> float:
	if shield_timer <= 0.0:
		return 0.0
	return clampf(shield_timer / DEFAULT_SHIELD_DURATION, 0.0, 1.0)


static func compute_hit_pulse(flash_timer: float) -> float:
	if flash_timer <= 0.0:
		return 0.0
	return clampf(flash_timer / FLASH_PULSE_REF_SEC, 0.0, 1.2)


static func _resolve_shield_color(accent: Color) -> Color:
	var blended: Color = DEFAULT_SHIELD_COLOR.lerp(accent, 0.30)
	return Color(blended.r, blended.g, blended.b, 1.0)


static func _build_fallback_material(tint: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(tint.r, tint.g, tint.b, LOW_PERF_BASE_ALPHA)
	mat.set_meta(META_BASE_COLOR, tint)
	return mat


static func _read_base_color(mat: StandardMaterial3D) -> Color:
	if mat.has_meta(META_BASE_COLOR):
		var raw: Variant = mat.get_meta(META_BASE_COLOR)
		if raw is Color:
			return raw as Color
	return DEFAULT_SHIELD_COLOR
