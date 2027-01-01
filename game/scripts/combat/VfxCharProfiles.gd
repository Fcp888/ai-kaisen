extends RefCounted
## 四角色专属特效配置与参数构建：集中管理角色色调、形态轮廓与斩击着色器参数。

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxAssetCache = preload("res://scripts/combat/VfxAssetCache.gd")
const StrokeMesh = VfxAssetCache.StrokeMesh

const _EMPTY: Dictionary = {}
const CHAR_VFX_PROFILES: Dictionary = {
	"whale": {"arc": 195.0, "th": 0.58, "ew": 0.036, "dis": 0.45, "stk": 0.35, "ns": 0.65, "fl": 2.8, "cc": Color(0.76, 0.98, 1.0), "gc": Color(0.10, 0.68, 1.0), "tc": Color(0.03, 0.22, 0.55), "ce": 2.3, "ge": 1.6, "in": 1.45, "me": 1.38},
	"claude": {"arc": 132.0, "th": 0.28, "ew": 0.015, "dis": 0.85, "stk": 0.92, "ns": 1.35, "fl": 2.2, "cc": Color(1.0, 0.88, 0.48), "gc": Color(0.98, 0.24, 0.16), "tc": Color(0.32, 0.04, 0.06), "ce": 2.6, "ge": 1.85, "in": 1.65, "me": 1.62},
	"chatgpt": {"arc": 168.0, "th": 0.38, "ew": 0.045, "dis": 0.55, "stk": 0.75, "ns": 1.6, "fl": 2.6, "cc": Color(1.0, 1.0, 1.0), "gc": Color(0.55, 0.92, 1.0), "tc": Color(0.18, 0.42, 0.68), "ce": 2.8, "ge": 1.75, "in": 1.55, "me": 1.78},
	"gemini": {"arc": 156.0, "th": 0.44, "ew": 0.028, "dis": 0.92, "stk": 0.68, "ns": 2.4, "fl": 4.0, "cc": Color(1.0, 0.86, 0.48), "gc": Color(0.52, 0.28, 1.0), "tc": Color(0.92, 0.28, 0.72), "ce": 2.5, "ge": 1.85, "in": 1.60, "me": 1.56},
}

static func resolve_char_id(char_id: String, color: Color) -> String:
	var id: String = char_id.strip_edges().to_lower()
	if CHAR_VFX_PROFILES.has(id):
		return id
	if color.a <= 0.01:
		return ""
	if color.r > 0.74 and color.g > 0.82 and color.b > 0.88: return "chatgpt"
	if color.r > 0.72 and color.b < 0.48: return "claude"
	if color.r > 0.34 and color.b > 0.72 and color.g < 0.68: return "gemini"
	if color.b > 0.68 and color.r < 0.42: return "whale"
	return ""

static func combat_colors(char_id: String) -> Dictionary:
	var colors: Dictionary = CombatFeelConfig.get_accent_pair(char_id)
	match char_id:
		"whale":
			colors.primary = Color("#0a66ff")
			colors.core = colors.rim
		"chatgpt":
			colors.primary = Color("#e4f3ff")
			colors.core = Color("#ffffff")
		"claude":
			colors.primary = Color("#ff5126")
			colors.core = Color("#ffd470")
		"gemini":
			colors.primary = Color("#683eff")
			colors.core = Color("#ffda74")
	return colors

static func motif_energy(char_id: String, primary: Color) -> float:
	var resolved: String = resolve_char_id(char_id, primary)
	return float(CHAR_VFX_PROFILES.get(resolved, _EMPTY).get("me", 1.28))

static func build_char_motif(mesh: StrokeMesh, style: String, slices: int, primary: Color, core: Color) -> bool:
	match style:
		"whale":
			for i: int in 3:
				mesh.band(slices, 1.0 - i * 0.18, 0.115 - i * 0.02, core if i == 1 else primary, TAU * i / 3.0, 4.9, 0.35)
			for i: int in 6:
				var ang: float = TAU * float(i) / 6.0
				mesh.band(6, 0.11, 0.045, core, 0.0, TAU, 0.0, Vector3(cos(ang), sin(ang), 0.0) * 1.12)
			return true
		"claude":
			mesh.band(4, 1.0, 0.11, primary, PI * 0.25)
			mesh.band(4, 0.81, 0.035, core, PI * 0.25)
			for i: int in 4:
				var spk: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, PI * float(i) * 0.5)
				mesh.band(4, 0.27, 0.09, core, PI * 0.25, TAU, 0.0, spk * 0.34)
				mesh.lance(spk * 0.62, spk * 1.24, spk.cross(Vector3.BACK) * 0.09, primary)
			return true
		"gemini":
			mesh.band(4, 0.72, 0.07, primary)
			mesh.band(8, 0.94, 0.032, Color(core, 0.78), PI * 0.125)
			for i: int in 4:
				var spoke: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, PI * i * 0.5)
				mesh.lance(-spoke * 0.28, spoke * 1.22, spoke.cross(Vector3.BACK) * 0.16, core)
				mesh.lance(Vector3.ZERO, spoke.rotated(Vector3.BACK, PI * 0.25) * 0.76, spoke * 0.13, primary)
			return true
		"chatgpt":
			mesh.band(slices, 0.96, 0.048, core)
			mesh.band(slices, 0.76, 0.068, primary)
			for i: int in 8:
				var ray: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, TAU * float(i) / 8.0)
				mesh.lance(ray * 0.42, ray * (1.28 if i % 2 == 0 else 1.06), ray.cross(Vector3.BACK) * 0.085, core if i % 2 == 0 else primary)
			return true
	return false

static func apply_sword_material(mat: ShaderMaterial, color: Color, heavy: bool, black_flash: bool, char_id: String = "") -> ShaderMaterial:
	var resolved: String = resolve_char_id(char_id, color)
	if not CHAR_VFX_PROFILES.has(resolved):
		return mat
	var p: Dictionary = CHAR_VFX_PROFILES[resolved]
	var boost: float = 1.18 if heavy else 0.92
	mat.set_shader_parameter(&"arc_degrees", clampf(float(p["arc"]) + (28.0 if black_flash else (12.0 if heavy else -14.0)), 80.0, 260.0))
	mat.set_shader_parameter(&"thickness", clampf(float(p["th"]) * (1.16 if black_flash else 1.0), 0.16, 0.72))
	mat.set_shader_parameter(&"edge_width", float(p["ew"]))
	mat.set_shader_parameter(&"dissolve", float(p["dis"]))
	mat.set_shader_parameter(&"streaks", float(p["stk"]))
	mat.set_shader_parameter(&"noise_scale", float(p["ns"]))
	mat.set_shader_parameter(&"flow_speed", float(p["fl"]))
	if not black_flash:
		mat.set_shader_parameter(&"core_color", p["cc"])
		mat.set_shader_parameter(&"glow_color", (p["gc"] as Color).lerp(color, 0.35))
		mat.set_shader_parameter(&"tail_color", p["tc"])
		mat.set_shader_parameter(&"core_energy", float(p["ce"]) * boost)
		mat.set_shader_parameter(&"glow_energy", float(p["ge"]) * boost)
		mat.set_shader_parameter(&"intensity", float(p["in"]) * boost)
	return mat

static func attach_char_slash_sub(mesh: MeshInstance3D, mat: ShaderMaterial, tw: Tween, dur: float, resolved: String, heavy: bool, black_flash: bool) -> void:
	if resolved != "gemini" or not (heavy or black_flash):
		return
	var sub_mat: ShaderMaterial = mat.duplicate() as ShaderMaterial
	sub_mat.set_shader_parameter(&"flip", not bool(mat.get_shader_parameter(&"flip")))
	sub_mat.set_shader_parameter(&"glow_color", Color(0.96, 0.36, 0.78))
	var sub: MeshInstance3D = MeshInstance3D.new()
	sub.mesh = mesh.mesh
	sub.material_override = sub_mat
	sub.scale = Vector3.ONE * 0.88
	sub.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.add_child(sub)
	tw.parallel().tween_method(func(v: float) -> void:
		if is_instance_valid(sub_mat): sub_mat.set_shader_parameter(&"progress", v)
	, 0.02, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
