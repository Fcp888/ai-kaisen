extends RefCounted

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxAssetCache = preload("res://scripts/combat/VfxAssetCache.gd")
const VfxCharProfiles = preload("res://scripts/combat/VfxCharProfiles.gd")
const StrokeMesh = VfxAssetCache.StrokeMesh

const SCENES: Dictionary = VfxAssetCache.SCENES
const COMBAT_CORE: Array[String] = VfxAssetCache.COMBAT_CORE
const SIZED_SCENES: Dictionary = {"lightning": true, "portal": true, "loot": true, "impact": true}
const MANUAL_PLAY_SCENES: Dictionary = {"azure": true, "steel": true}
const MOTIF_CACHE_LIMIT: int = VfxAssetCache.MOTIF_CACHE_LIMIT
const _EMPTY: Dictionary = {}
const PORTAL_TINT_LAYERS: Array = [
	{"path": ^"Void", "core": "void_core", "mid": "void_mid", "edge": "void_edge"},
	{"path": ^"Swirl", "core": "swirl_core", "mid": "swirl_mid", "edge": "swirl_edge"},
	{"path": ^"Rim", "core": "rim_core", "mid": "rim_mid", "edge": "rim_edge"},
]
const PORTAL_COLOR_PARAMS: Array = [["color_core", "core"], ["color_mid", "mid"], ["color_edge", "edge"]]
const SWORD_SLASH_SHADER_PATH: String = VfxAssetCache.SWORD_SLASH_SHADER_PATH
const CHAR_VFX_PROFILES: Dictionary = VfxCharProfiles.CHAR_VFX_PROFILES

## 在战斗加载阶段调用。仅缓存场景与共享渲染资源，重复调用不会创建节点或计时器。
static func preload_combat_core() -> void:
	VfxAssetCache.preload_combat_core()
static func shared_torus(key: StringName, inner: float, outer: float, rings: int) -> TorusMesh:
	return VfxAssetCache.shared_torus(key, inner, outer, rings)
static func shared_sphere() -> SphereMesh:
	return VfxAssetCache.shared_sphere()
static func get_cache_stats() -> Dictionary:
	return VfxAssetCache.get_cache_stats()
static func clear_cache() -> void:
	VfxAssetCache.clear_cache()
static func _live(node: Node) -> bool:
	return is_instance_valid(node) and not node.is_queued_for_deletion() and node.is_inside_tree()

static func _after(inst: Node3D, seconds: float, action: Callable) -> void:
	if not _live(inst) or not action.is_valid():
		return
	# 回调只活到特效节点销毁，提前退场不会遗留独立计时器。
	inst.create_tween().tween_callback(action).set_delay(maxf(seconds, 0.01))

static func _attach_and_auto_free(parent: Node, inst: Node3D, max_life: float) -> Node3D:
	if not is_instance_valid(inst) or inst.is_queued_for_deletion():
		return null
	if not _live(parent):
		inst.free()
		return null
	if inst.has_signal(&"finished"):
		inst.connect(&"finished", inst.queue_free, Object.CONNECT_ONE_SHOT)
	parent.add_child(inst)
	if not _live(inst) or not _live(parent):
		if is_instance_valid(inst) and not inst.is_queued_for_deletion():
			inst.free()
		return null
	# Zero means parent-owned, with no expiry while playing.
	if max_life > 0.0:
		_after(inst, max_life, inst.queue_free)
	return inst

static func _load_scene(key: String) -> PackedScene:
	return VfxAssetCache.load_scene(key)

static func _set_strike_glow(fx: Node3D, path: NodePath, emission: float, hot: float) -> void:
	var layer: GPUParticles3D = fx.get_node_or_null(path) as GPUParticles3D
	if layer != null and layer.material_override is ShaderMaterial:
		var mat: ShaderMaterial = layer.material_override as ShaderMaterial
		mat.set_shader_parameter(&"emission", emission)
		mat.set_shader_parameter(&"hot", hot)

static func _spawn(key: String, parent: Node, pos: Vector3, yaw: float, factor: float, life: float) -> Node3D:
	if not _live(parent):
		return null
	var scene: PackedScene = _load_scene(key)
	if scene == null:
		return null
	var root: Node = scene.instantiate()
	if not root is Node3D:
		if is_instance_valid(root):
			root.free()
		return null
	var fx: Node3D = root as Node3D
	if key == "lightning":
		# Emberset caches peak energy in _ready() before starting the flash.
		for child: Node in fx.find_children("*", "OmniLight3D", true, false):
			var light: OmniLight3D = child as OmniLight3D
			light.light_energy *= 0.12
			light.light_specular *= 0.06
	# Place before _ready so autoplay particles start at the correct origin.
	var s: float = maxf(factor, 0.05)
	if SIZED_SCENES.has(key):
		fx.set(&"size", float(fx.get(&"size")) * s)
		s = 1.0
	if MANUAL_PLAY_SCENES.has(key):
		fx.set(&"autoplay", false)
	var pose: Transform3D = Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), pos)
	if parent is Node3D:
		pose = (parent as Node3D).global_transform.affine_inverse() * pose
	fx.transform = pose
	if _attach_and_auto_free(parent, fx, life) == null:
		return null
	match key:
		"lightning":
			# Emberset 在 _ready() 中复制材质。分开控制贴地环和两层叠加光，保留 Bolt / Forks。
			_set_strike_glow(fx, ^"Ring", 0.85, 0.0)
			_set_strike_glow(fx, ^"Flash", 0.42, 0.08)
			_set_strike_glow(fx, ^"Afterglow", 0.36, 0.06)
		"azure":
			fx.call(&"slash", false)
		"steel":
			fx.call(&"play")
		"impact":
			fx.call(&"trigger")
	return fx

static func _resolve_char_id(char_id: String, color: Color) -> String:
	return VfxCharProfiles.resolve_char_id(char_id, color)

static func spawn_melee_slash(parent: Node, pos: Vector3, yaw: float, step: int, heavy: bool = false, low_perf: bool = false, char_id: String = "", color: Color = Color(0.0, 0.0, 0.0, 0.0)) -> Node3D:
	if low_perf:
		return null
	var resolved: String = VfxCharProfiles.resolve_char_id(char_id, color)
	if not resolved.is_empty() or color.a > 0.01:
		var tint: Color = color if color.a > 0.01 else (combat_colors(resolved).get("primary", Color.CYAN) as Color)
		return spawn_sword_slash_arc(parent, pos, yaw, tint, heavy or step >= 3, false, low_perf, resolved)
	if heavy or step == 3 or step == 4:
		return _spawn("slash", parent, pos, yaw, 1.35 if heavy else 1.15, 1.5)
	return _spawn("azure", parent, pos, yaw, 0.95 if step == 2 else 0.85, 1.5)

static func spawn_hit_spark(parent: Node, pos: Vector3, heavy: bool, char_id: String = "", low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	var gold: bool = heavy or _spark_style(char_id) == "gold"
	return _spawn("gold" if gold else "steel", parent, pos, 0.0, 1.15 if heavy else 0.85, 1.5)

static func combat_colors(char_id: String) -> Dictionary:
	return VfxCharProfiles.combat_colors(char_id)

## 施法、尾迹、接触点共用同一轮廓。按 (style, primary, core, low_perf) 缓存网格，零重复建面与 PSO 抖动。
static func motif_mesh(style: String, primary: Color, core: Color, low_perf: bool = false) -> StrokeMesh:
	# 两个 32 位颜色按位存入有符号分量，避免每击拼字符串或构造参数数组。
	var key: Vector3i = Vector3i(primary.to_rgba32() - 0x80000000, core.to_rgba32() - 0x80000000, int(low_perf))
	var mesh: StrokeMesh = VfxAssetCache.get_cached_motif(style, key)
	if mesh == null:
		mesh = StrokeMesh.new()
		mesh.resource_name = style
		var slices: int = 16 if low_perf else 32
		mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		match style:
			CombatFeelConfig.HIT_KIND_LIGHT:
				mesh.lance(Vector3(-0.95, -0.48, 0), Vector3(1.05, 0.54, 0), Vector3(-0.045, 0.09, 0), core)
				mesh.spray(5 if low_perf else 9, 1.25, 0.78, 0.035, primary, core)
			CombatFeelConfig.HIT_KIND_HEAVY:
				mesh.band(slices, 0.96, 0.21, Color("#210817"))
				mesh.band(slices, 1.0, 0.07, primary)
				mesh.band(slices, 0.72, 0.06, core)
				mesh.spray(10 if low_perf else 21, 1.15, 1.35, 0.052, primary, core)
			CombatFeelConfig.HIT_KIND_LAUNCH:
				for i: int in 2:
					mesh.band(slices, 0.76 - i * 0.18, 0.09, core if i else primary, PI * i, TAU * 1.35, 1.35)
				mesh.spray(6 if low_perf else 12, 1.7, 0.64, 0.05, primary, core)
			CombatFeelConfig.HIT_KIND_PROJECTILE:
				mesh.band(slices, 0.76, 0.065, primary)
				mesh.band(slices, 0.63, 0.028, core)
				mesh.spray(5 if low_perf else 10, 1.68, 0.68, 0.032, primary, core)
			CombatFeelConfig.HIT_KIND_BEAM:
				for i: int in 2:
					mesh.band(7, 0.72, 0.055, Color(core, 0.46), PI * i + 0.4, 1.7)
				mesh.spray(3 if low_perf else 5, 0.48, 1.05, 0.044, primary, core)
			CombatFeelConfig.HIT_KIND_SHOCKWAVE:
				mesh.band(slices, 1.0, 0.044, primary)
				for i: int in 6:
					mesh.band(5, 0.92, 0.19, Color(core, 0.56), i * TAU / 6.0, 0.98, 0.075)
				mesh.spray(10 if low_perf else 20, 0.08, 1.32, 0.04, primary, core)
			CombatFeelConfig.HIT_KIND_GUARD:
				mesh.band(6, 0.94, 0.055, primary)
				mesh.band(6, 0.29, 0.042, core)
				for i: int in 6:
					var ang: float = (float(i) + 0.5) * TAU / 6.0
					mesh.band(6, 0.26, 0.026, Color(primary, 0.72), 0.0, TAU, 0.0,
							Vector3(cos(ang), sin(ang), 0.0) * 0.5)
			CombatFeelConfig.HIT_KIND_KO:
				mesh.band(slices, 1.0, 0.04, core)
				mesh.band(slices, 0.83, 0.11, primary)
				for i: int in 12:
					mesh.band(3, 1.09, 0.14, core, i * TAU / 12.0, 0.42)
				mesh.spray(16 if low_perf else 32, 2.1, 1.26, 0.032, primary, core)
			"dodge", "combo":
				for i: int in 3:
					mesh.band(10, 1.0, 0.075, primary, TAU * i / 3.0, 1.92, 0.16)
					mesh.band(8, 0.88, 0.045, core, TAU * i / 3.0 + 0.38, 1.46, 0.26)
			_:
				if not VfxCharProfiles.build_char_motif(mesh, style, slices, primary, core):
					mesh.band(slices, 1.0, 0.055, primary)
		mesh.surface_end()
		VfxAssetCache.store_cached_motif(style, key, mesh)
	return mesh

static func new_motif_material(char_id: String = "", primary: Color = Color(1.0, 1.0, 1.0, 1.0)) -> StandardMaterial3D:
	var mat: StandardMaterial3D = VfxAssetCache.new_motif_material()
	var energy: float = VfxCharProfiles.motif_energy(char_id, primary)
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(energy, energy, energy, 1.0)
	return mat

static func attach_motif(parent: Node3D, style: String, primary: Color, core: Color,
		low_perf: bool = false, char_id: String = "") -> MeshInstance3D:
	if not _live(parent):
		return null
	var layer: MeshInstance3D = MeshInstance3D.new()
	layer.mesh = motif_mesh(style, primary, core, low_perf)
	layer.material_override = new_motif_material(char_id if not char_id.is_empty() else style, primary)
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(layer)
	return layer

## 短效层在世界坐标展开。节点随父节点拆除，Tween 只绑定自身。
static func spawn_pulse(parent: Node3D, style: String, pos: Vector3, axis: Vector3, primary: Color,
		core: Color, radius: float, life: float, twist: float = 0.0, travel: float = 0.0,
		low_perf: bool = false) -> MeshInstance3D:
	if not pos.is_finite() or not is_finite(radius) or radius <= 0.0 or not is_finite(life) or life <= 0.0:
		return null
	var layer: MeshInstance3D = attach_motif(parent, style, primary, core, low_perf)
	if layer == null:
		return null
	var normal: Vector3 = CombatFeelConfig.safe_hit_dir(Vector3.ZERO, axis)
	layer.top_level = true
	layer.global_position = pos
	layer.quaternion = Quaternion(Vector3.BACK, normal)
	layer.scale = Vector3.ONE * radius * 0.24
	var tw: Tween = layer.create_tween().set_parallel()
	tw.tween_property(layer, "scale", Vector3.ONE * radius, life).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if not is_zero_approx(twist):
		tw.tween_property(layer, "quaternion", layer.quaternion * Quaternion(Vector3.BACK, twist), life)
	if not is_zero_approx(travel):
		tw.tween_property(layer, "global_position", pos + normal * travel, life)
	tw.tween_property(layer.material_override, "albedo_color:a", 0.0, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(layer.queue_free)
	return layer

## 数据驱动火花风格：优先 GameState.CHARACTERS.spark_style，兼容 CombatFeelConfig 注册的自定义风格。
static func _spark_style(char_id: String) -> String:
	var id: String = char_id.strip_edges().to_lower()
	if id.is_empty():
		return ""
	var style: String = str(GameState.CHARACTERS.get(id, _EMPTY).get("spark_style", ""))
	if style.is_empty():
		style = str(CombatFeelConfig.get_skill_profile(id, "E").get("spark_style", ""))
	return style

static func spawn_pickup_sparkle(parent: Node, pos: Vector3, low_perf: bool = false) -> Node3D:
	return null if low_perf else _spawn("pickup", parent, pos, 0.0, 1.0, 3.0)

static func spawn_lightning_strike(parent: Node, pos: Vector3, scale_val: float = 1.0, low_perf: bool = false, max_scale: float = 0.48) -> Node3D:
	return null if low_perf else _spawn("lightning", parent, pos, 0.0, minf(scale_val, max_scale), 1.8)

static func spawn_arcane_portal(parent: Node, pos: Vector3, yaw: float = 0.0, scale_val: float = 1.0, duration: float = 1.6, low_perf: bool = false, tint_palette: Dictionary = {}) -> Node3D:
	if low_perf:
		return null
	var hold: float = maxf(duration, 0.01)
	var fx: Node3D = _spawn("portal", parent, pos, yaw, scale_val, hold + 2.0)
	if fx != null:
		if not tint_palette.is_empty():
			_apply_portal_tint(fx, tint_palette)
		_after(fx, hold, Callable(fx, &"stop"))
	return fx

## 实例私有配色：Void / Swirl / Rim 材质先 duplicate 再写色，Motes 渐变与 Light 同步换色。
## 绝不写回共享 .tscn 子资源，下一次默认召唤仍是原版紫色传送门。
static func _apply_portal_tint(fx: Node3D, palette: Dictionary) -> void:
	for layer: Dictionary in PORTAL_TINT_LAYERS:
		var mesh: MeshInstance3D = fx.get_node_or_null(layer["path"]) as MeshInstance3D
		if mesh == null or not (mesh.material_override is ShaderMaterial):
			continue
		var mat: ShaderMaterial = (mesh.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		for pair: Array in PORTAL_COLOR_PARAMS:
			var col: Variant = palette.get(layer[pair[1]])
			if col is Color:
				mat.set_shader_parameter(StringName(pair[0]), col)
		mesh.material_override = mat
	var motes: GPUParticles3D = fx.get_node_or_null(^"Motes") as GPUParticles3D
	if motes != null and motes.process_material is ParticleProcessMaterial:
		var prev: ParticleProcessMaterial = motes.process_material as ParticleProcessMaterial
		var pm: ParticleProcessMaterial = prev.duplicate(true) as ParticleProcessMaterial
		var mote_col: Color = Color(1.0, 0.56, 0.26, 1.0)
		if palette.get("mote_color") is Color:
			mote_col = palette["mote_color"]
		# 保留首尾透明 alpha 0 -> 1 -> 1 -> 0 的原渐变节奏。
		var grad: Gradient = Gradient.new()
		grad.offsets = PackedFloat32Array([0.0, 0.2, 0.6, 1.0])
		grad.colors = PackedColorArray([
			Color(mote_col.r, mote_col.g, mote_col.b, 0.0), mote_col, mote_col,
			Color(mote_col.r, mote_col.g, mote_col.b, 0.0)])
		var ramp: GradientTexture1D = GradientTexture1D.new()
		ramp.gradient = grad
		ramp.width = 64
		pm.color_ramp = ramp
		motes.process_material = pm
		# EmbersetEffect 用 _originals 延长被替换材质的寿命，防止共享粒子着色器随原材质提前释放。
		var originals: Variant = fx.get("_originals")
		if originals is Array:
			(originals as Array).append(prev)
	var light: OmniLight3D = fx.get_node_or_null(^"Light") as OmniLight3D
	if light != null:
		var light_col: Variant = palette.get("light_color")
		if light_col is Color:
			light.light_color = light_col

static func spawn_loot_beam(parent: Node, pos: Vector3, scale_val: float = 0.85, low_perf: bool = false) -> Node3D:
	return null if low_perf else _spawn("loot", parent, pos, 0.0, scale_val, 0.0)
static func spawn_dark_orb_impact(parent: Node, pos: Vector3, scale_val: float = 1.0, low_perf: bool = false) -> Node3D:
	return null if low_perf else _spawn("impact", parent, pos, 0.0, scale_val, 2.0)
static func spawn_stage_fireflies(parent: Node, center: Vector3, scale_val: float = 1.0, low_perf: bool = false) -> Node3D:
	return null if low_perf else _spawn("fireflies", parent, center, 0.0, scale_val, 0.0)

## 黑闪池在开场预设材质，单次斩弧按 char_id 驱动专属弧度/厚度/噪波与自发光强度。
static func sword_material(color: Color, heavy: bool, black_flash: bool, char_id: String = "") -> ShaderMaterial:
	var mat: ShaderMaterial = VfxAssetCache.sword_material(color, heavy, black_flash)
	if mat == null:
		return null
	return VfxCharProfiles.apply_sword_material(mat, color, heavy, black_flash, char_id)

static func _get_slash_quad(heavy: bool, black_flash: bool) -> QuadMesh:
	return VfxAssetCache.get_slash_quad(heavy, black_flash)

static func sword_rotation(yaw: float, heavy: bool, mat: ShaderMaterial) -> Quaternion:
	mat.set_shader_parameter(&"progress", 0.02)
	mat.set_shader_parameter(&"flip", randf() < 0.5)
	mat.set_shader_parameter(&"seed", randf_range(0.0, 99.0))
	var tilt: float = randf_range(-0.34, 0.34)
	return Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, -PI * 0.5 + tilt) * Quaternion(Vector3.FORWARD, 0.30 if heavy else -0.22)

## 第 3 批 MIT 弧光斩击（轻/重击与黑闪通用）：按角色呈现专属色调、自发光与形态，节点自管生命周期 0 泄漏。
static func spawn_sword_slash_arc(parent: Node, pos: Vector3, yaw: float, color: Color,
		heavy: bool = false, black_flash: bool = false, low_perf: bool = false, char_id: String = "") -> Node3D:
	if low_perf or not _live(parent) or not pos.is_finite():
		return null
	var resolved: String = VfxCharProfiles.resolve_char_id(char_id, color)
	var mat: ShaderMaterial = sword_material(color, heavy, black_flash, resolved)
	if mat == null:
		return null
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = VfxAssetCache.get_slash_quad(heavy, black_flash)
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pose: Transform3D = Transform3D(Basis(sword_rotation(yaw, heavy, mat)), pos)
	if parent is Node3D:
		pose = (parent as Node3D).global_transform.affine_inverse() * pose
	mesh.transform = pose
	var dur: float = 0.28 if black_flash else (0.22 if heavy else 0.17)
	if _attach_and_auto_free(parent, mesh, dur + 0.12) == null:
		return null
	var tw: Tween = mesh.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter(&"progress", v)
	, 0.02, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	VfxCharProfiles.attach_char_slash_sub(mesh, mat, tw, dur, resolved, heavy, black_flash)
	tw.finished.connect(mesh.queue_free, Object.CONNECT_ONE_SHOT)
	return mesh
