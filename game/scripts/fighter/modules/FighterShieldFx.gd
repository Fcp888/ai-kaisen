extends RefCounted
## 四角色专属力场护盾材质构建与受击脉冲更新（低配/移动端自动回退轻量 StandardMaterial3D）。

const HEX_SHIELD_SHADER: Shader = preload("res://shaders/hex_force_field.gdshader")
const DEFAULT_SHIELD_COLOR: Color = Color(0.18, 0.78, 1.0, 1.0)
const HIT_FLASH_COLOR: Color = Color(0.94, 0.98, 1.0, 1.0)
const BASE_SHADER_ALPHA: float = 0.48
const LOW_PERF_BASE_ALPHA: float = 0.18
const DEFAULT_SHIELD_DURATION: float = 3.0
const FLASH_PULSE_REF_SEC: float = 0.12
const META_BASE_COLOR: StringName = &"shield_base_color"
const META_HIT_FLASH: StringName = &"shield_hit_flash"

const STYLE_WHALE: float = 0.0
const STYLE_CLAUDE: float = 1.0
const STYLE_CHATGPT: float = 2.0
const STYLE_GEMINI: float = 3.0

# 对应 CharacterCatalog 四角色 accent 色，用于在未显式传 char_id 时精准识别角色风格。
const CHAR_ACCENT_REFS: Dictionary = {
	"whale": Color(0.28, 0.88, 0.78),
	"claude": Color(0.90, 0.68, 0.28),
	"chatgpt": Color(0.32, 0.84, 1.0),
	"gemini": Color(0.92, 0.44, 0.82),
}


static func build_shield_material(accent: Color, low_perf: bool, char_id: String = "") -> Material:
	var resolved_id: String = _resolve_char_id(char_id, accent)
	var profile: Dictionary = _shield_profile(resolved_id, accent)
	var primary: Color = profile["color"] as Color
	var secondary: Color = profile["accent"] as Color
	var hit_flash: Color = profile["hit_flash"] as Color
	if low_perf or OS.has_feature("mobile") or HEX_SHIELD_SHADER == null:
		return _build_fallback_material(primary, hit_flash)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = HEX_SHIELD_SHADER
	mat.set_shader_parameter(&"u_color", primary)
	mat.set_shader_parameter(&"u_accent", secondary)
	mat.set_shader_parameter(&"u_style", float(profile["style"]))
	mat.set_shader_parameter(&"u_alpha", 0.0)
	mat.set_shader_parameter(&"u_pulse", 0.0)
	mat.set_shader_parameter(&"u_hex_scale", float(profile["scale"]))
	mat.set_shader_parameter(&"u_scan_speed", float(profile["scan_speed"]))
	return mat


static func resolve_shield_style(char_id: String, accent: Color = Color(0.0, 0.0, 0.0, 0.0)) -> float:
	var resolved_id: String = _resolve_char_id(char_id, accent)
	match resolved_id:
		"whale":
			return STYLE_WHALE
		"claude":
			return STYLE_CLAUDE
		"chatgpt":
			return STYLE_CHATGPT
		"gemini":
			return STYLE_GEMINI
	return STYLE_WHALE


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
		var base_col: Color = _read_meta_color(std_mat, META_BASE_COLOR, DEFAULT_SHIELD_COLOR)
		var flash_col: Color = _read_meta_color(std_mat, META_HIT_FLASH, HIT_FLASH_COLOR)
		if not active:
			std_mat.albedo_color = Color(base_col.r, base_col.g, base_col.b, LOW_PERF_BASE_ALPHA)
			return
		var ratio_curve: float = 0.55 + 0.45 * smoothstep(0.0, 0.25, ratio)
		var pulsed: Color = base_col.lerp(flash_col, clampf(pulse * 0.55, 0.0, 0.72))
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


static func _resolve_char_id(char_id: String, accent: Color) -> String:
	var cid: String = char_id.strip_edges().to_lower()
	if CHAR_ACCENT_REFS.has(cid):
		return cid
	if accent.a <= 0.001:
		return ""
	var best_id: String = ""
	var best_dist_sq: float = 0.045
	for key: String in CHAR_ACCENT_REFS:
		var ref_col: Color = CHAR_ACCENT_REFS[key] as Color
		var dr: float = accent.r - ref_col.r
		var dg: float = accent.g - ref_col.g
		var db: float = accent.b - ref_col.b
		var dist_sq: float = dr * dr + dg * dg + db * db
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best_id = key
	return best_id


static func _shield_profile(char_id: String, accent: Color) -> Dictionary:
	match char_id:
		"whale":
			return {
				"style": STYLE_WHALE,
				"color": Color(0.06, 0.46, 1.0, 1.0),
				"accent": Color(0.42, 0.96, 1.0, 1.0),
				"hit_flash": Color(0.76, 0.99, 1.0, 1.0),
				"scale": 6.5,
				"scan_speed": 0.54,
			}
		"claude":
			return {
				"style": STYLE_CLAUDE,
				"color": Color(0.92, 0.22, 0.18, 1.0),
				"accent": Color(1.0, 0.82, 0.36, 1.0),
				"hit_flash": Color(1.0, 0.91, 0.62, 1.0),
				"scale": 8.6,
				"scan_speed": 0.78,
			}
		"chatgpt":
			return {
				"style": STYLE_CHATGPT,
				"color": Color(0.90, 0.95, 1.0, 1.0),
				"accent": Color(1.0, 0.85, 0.45, 1.0),
				"hit_flash": Color(1.0, 1.0, 1.0, 1.0),
				"scale": 7.6,
				"scan_speed": 0.62,
			}
		"gemini":
			return {
				"style": STYLE_GEMINI,
				"color": Color(0.48, 0.28, 1.0, 1.0),
				"accent": Color(0.22, 0.94, 1.0, 1.0),
				"hit_flash": Color(1.0, 0.68, 0.94, 1.0),
				"scale": 8.2,
				"scan_speed": 0.86,
			}
	var pure: Color = Color(accent.r, accent.g, accent.b, 1.0)
	return {
		"style": STYLE_WHALE,
		"color": pure,
		"accent": pure.lightened(0.42),
		"hit_flash": pure.lightened(0.65),
		"scale": 8.0,
		"scan_speed": 0.65,
	}


static func _build_fallback_material(tint: Color, hit_flash: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(tint.r, tint.g, tint.b, LOW_PERF_BASE_ALPHA)
	mat.set_meta(META_BASE_COLOR, tint)
	mat.set_meta(META_HIT_FLASH, hit_flash)
	return mat


static func _read_meta_color(mat: StandardMaterial3D, key: StringName, fallback: Color) -> Color:
	if mat.has_meta(key):
		var raw: Variant = mat.get_meta(key)
		if raw is Color:
			return raw as Color
	return fallback
