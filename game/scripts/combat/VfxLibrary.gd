extends RefCounted

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")

const SCENES := {
	"slash": "res://addons/reeboo_vfx/effects/slash.tscn",
	"gold": "res://addons/reeboo_vfx/effects/hit_spark.tscn",
	"pickup": "res://addons/reeboo_vfx/effects/pickup_sparkle.tscn",
	"azure": "res://addons/edgeflux_fx/presets/3d/slash_crescent_azure.tscn",
	"steel": "res://addons/edgeflux_fx/presets/3d/hit_spark_steel.tscn",
	"trail": "res://addons/edgeflux_fx/presets/3d/trail_steel.tscn",
	"bolt": "res://addons/glyphlux_fx/presets/3d/dark_bolt_orb_heavy.tscn",
	"impact": "res://addons/glyphlux_fx/presets/3d/dark_impact.tscn",
	"fireflies": "res://addons/atmolux_fx/presets/3d/fireflies_forest_night.tscn",
	"lightning": "res://addons/emberset/effects/lightning/lightning_strike.tscn",
	"portal": "res://addons/emberset/effects/portal/arcane_portal.tscn",
	"loot": "res://addons/emberset/effects/loot/loot_beam_rare.tscn",
	"campfire": "res://addons/emberset/effects/fire/campfire.tscn",
}
const COMBAT_CORE := ["lightning", "impact", "azure", "steel", "gold"]
const SIZED_SCENES := {"lightning": true, "portal": true, "loot": true, "impact": true}
const MANUAL_PLAY_SCENES := {"azure": true, "steel": true}
const MOTIF_CACHE_LIMIT := 128
const _EMPTY: Dictionary = {}
const PORTAL_TINT_LAYERS := [
	{"path": ^"Void", "core": "void_core", "mid": "void_mid", "edge": "void_edge"},
	{"path": ^"Swirl", "core": "swirl_core", "mid": "swirl_mid", "edge": "swirl_edge"},
	{"path": ^"Rim", "core": "rim_core", "mid": "rim_mid", "edge": "rim_edge"},
]
const PORTAL_COLOR_PARAMS := [["color_core", "core"], ["color_mid", "mid"], ["color_edge", "edge"]]
const SWORD_SLASH_SHADER_PATH := "res://assets/vfx_shaders/batch3/sword_slash_arc.gdshader"
static var _scene_cache: Dictionary = {}
static var _slash_arc_shader: Shader = null
static var _motif_mesh_cache: Dictionary = {}
static var _motif_count: int = 0
static var _motif_mat_template: StandardMaterial3D = null
static var _primitive_mesh_cache: Dictionary = {}
static var _slash_quad_cache: Dictionary = {}

static func _ensure_exit_hook() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.connect(clear_cache, Object.CONNECT_ONE_SHOT)

static func _get_motif_material_template() -> StandardMaterial3D:
	if _motif_mat_template == null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_motif_mat_template = mat
		_ensure_exit_hook()
	return _motif_mat_template

static func _get_slash_quad(heavy: bool, black_flash: bool) -> QuadMesh:
	var key: String = "bf" if black_flash else ("heavy" if heavy else "light")
	var quad: QuadMesh = _slash_quad_cache.get(key) as QuadMesh
	if quad == null:
		quad = QuadMesh.new()
		var side: float = 3.9 if black_flash else (3.35 if heavy else 2.55)
		quad.size = Vector2(side, side)
		_slash_quad_cache[key] = quad
		_ensure_exit_hook()
	return quad

## 在战斗加载阶段调用。仅缓存场景与共享渲染资源，重复调用不会创建节点或计时器。
static func preload_combat_core() -> void:
	for key: String in COMBAT_CORE:
		_load_scene(key)
	_get_motif_material_template()
	_get_slash_shader()

static func _get_slash_shader() -> Shader:
	if _slash_arc_shader == null and ResourceLoader.exists(SWORD_SLASH_SHADER_PATH, "Shader"):
		_slash_arc_shader = ResourceLoader.load(SWORD_SLASH_SHADER_PATH, "Shader") as Shader
		if _slash_arc_shader != null:
			_ensure_exit_hook()
	return _slash_arc_shader

## 竞技场复用的几何体跟随战斗缓存销毁，缓存不持有节点。
static func shared_torus(key: StringName, inner: float, outer: float, rings: int) -> TorusMesh:
	var ring: TorusMesh = _primitive_mesh_cache.get(key) as TorusMesh
	if ring == null:
		ring = TorusMesh.new()
		ring.inner_radius = inner
		ring.outer_radius = outer
		ring.rings = rings
		ring.ring_segments = 6
		_primitive_mesh_cache[key] = ring
		_ensure_exit_hook()
	return ring

static func shared_sphere() -> SphereMesh:
	var sp: SphereMesh = _primitive_mesh_cache.get(&"sphere") as SphereMesh
	if sp == null:
		sp = SphereMesh.new()
		sp.radius = 1.0
		sp.height = 2.0
		sp.radial_segments = 6
		sp.rings = 4
		_primitive_mesh_cache[&"sphere"] = sp
		_ensure_exit_hook()
	return sp

static func get_cache_stats() -> Dictionary:
	var core_cached: int = 0
	for key: String in COMBAT_CORE:
		if _scene_cache.has(SCENES[key]):
			core_cached += 1
	return {
		"cached_count": _scene_cache.size(), "total_count": SCENES.size(),
		"core_cached": core_cached, "core_total": COMBAT_CORE.size(),
	}

static func clear_cache() -> void:
	_scene_cache.clear()
	_slash_arc_shader = null
	_motif_mesh_cache.clear()
	_motif_count = 0
	_primitive_mesh_cache.clear()
	_motif_mat_template = null
	_slash_quad_cache.clear()
	# 手动清空时也解除独立场景的退出兜底，下次首次加载再挂接。
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.disconnect(clear_cache)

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
	if not SCENES.has(key):
		return null
	var path: String = SCENES[key]
	var scene: PackedScene = _scene_cache.get(path) as PackedScene
	if scene == null:
		if not ResourceLoader.exists(path, "PackedScene"):
			return null
		scene = ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene == null:
			return null
		# 独立舞台测试也会生成拾取特效，但没有 ArenaMain._exit_tree()。
		_ensure_exit_hook()
		_scene_cache[path] = scene
	return scene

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

static func spawn_melee_slash(parent: Node, pos: Vector3, yaw: float, step: int, heavy: bool = false, low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	if heavy or step == 3 or step == 4:
		return _spawn("slash", parent, pos, yaw, 1.35 if heavy else 1.15, 1.5)
	return _spawn("azure", parent, pos, yaw, 0.95 if step == 2 else 0.85, 1.5)

static func spawn_hit_spark(parent: Node, pos: Vector3, heavy: bool, char_id: String = "", low_perf: bool = false) -> Node3D:
	if low_perf:
		return null
	var gold: bool = heavy or _spark_style(char_id) == "gold"
	return _spawn("gold" if gold else "steel", parent, pos, 0.0, 1.15 if heavy else 0.85, 1.5)

## 一层图形只提交一个三角面批次。局部 XY 画环，+Z 指向飞出方向，顶点色控制渐隐。
class StrokeMesh extends ImmediateMesh:
	func point(pos: Vector3, tint: Color) -> void:
		surface_set_color(tint)
		surface_add_vertex(pos)

	func band(segments: int, radius: float, width: float, tint: Color, start: float = 0.0,
			sweep: float = TAU, rise: float = 0.0, offset: Vector3 = Vector3.ZERO) -> void:
		var prev: Vector3 = Vector3(cos(start), sin(start), 0.0)
		var inside: Vector3 = offset + prev * (radius - width)
		var outside: Vector3 = offset + prev * radius
		var closed: bool = is_equal_approx(absf(sweep), TAU) and is_zero_approx(rise)
		var last: Color = tint if closed else Color(tint, 0.0)
		for i: int in range(1, segments + 1):
			var t: float = float(i) / float(segments)
			var angle: float = start + sweep * t
			var radial: Vector3 = Vector3(cos(angle), sin(angle), 0.0)
			var center: Vector3 = offset + Vector3.BACK * rise * t
			var a: Vector3 = center + radial * (radius - width)
			var b: Vector3 = center + radial * radius
			var col: Color = tint if closed else Color(tint, tint.a * sin(PI * t))
			point(inside, last)
			point(outside, last)
			point(a, col)
			point(outside, last)
			point(b, col)
			point(a, col)
			inside = a
			outside = b
			last = col

	# 菱形切面，根部透明。第二个垂直切面保证横看、顺着弹道看都能读出方向。
	func lance(start: Vector3, tip: Vector3, wing: Vector3, tint: Color) -> void:
		var shoulder: Vector3 = start.lerp(tip, 0.32)
		point(start, Color(tint, 0.0))
		point(shoulder + wing, tint)
		point(shoulder - wing, tint)
		point(shoulder + wing, tint)
		point(tip, Color(tint, 0.12))
		point(shoulder - wing, tint)

	func spray(count: int, reach: float, spread: float, width: float, primary: Color, core: Color) -> void:
		for i: int in count:
			var angle: float = float(i) * 2.39996
			var radial: Vector3 = Vector3(cos(angle), sin(angle), 0.0)
			var ray: Vector3 = radial * spread * (0.38 + 0.15 * (i % 5)) + Vector3.BACK * reach * (0.48 + 0.13 * (i % 7))
			var tint: Color = core if i % 3 == 0 else primary
			var tangent: Vector3 = radial.cross(Vector3.BACK) * width
			lance(ray * 0.14, ray, tangent, tint)
			if reach > 0.1:
				lance(ray * 0.14, ray, ray.normalized().cross(tangent), tint)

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

## 施法、尾迹、接触点共用同一轮廓。按 (style, primary, core, low_perf) 缓存网格，零重复建面与 PSO 抖动。
static func motif_mesh(style: String, primary: Color, core: Color, low_perf: bool = false) -> StrokeMesh:
	# 两个 32 位颜色按位存入有符号分量，避免每击拼字符串或构造参数数组。
	var key: Vector3i = Vector3i(primary.to_rgba32() - 0x80000000, core.to_rgba32() - 0x80000000, int(low_perf))
	var variants: Dictionary = _motif_mesh_cache.get(style, _EMPTY)
	var mesh: StrokeMesh = variants.get(key) as StrokeMesh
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
			"whale":
				for i: int in 3:
					mesh.band(slices, 1.0 - i * 0.18, 0.115 - i * 0.02, core if i == 1 else primary,
							TAU * i / 3.0, 4.9, 0.35)
			"claude":
				mesh.band(4, 1.0, 0.11, primary, PI * 0.25)
				mesh.band(4, 0.81, 0.035, core, PI * 0.25)
				for i: int in 4:
					mesh.band(4, 0.27, 0.09, core, PI * 0.25, TAU, 0.0, Vector3.RIGHT.rotated(Vector3.BACK, PI * i * 0.5) * 0.34)
			"gemini":
				mesh.band(4, 0.72, 0.07, primary)
				for i: int in 4:
					var spoke: Vector3 = Vector3.RIGHT.rotated(Vector3.BACK, PI * i * 0.5)
					mesh.lance(-spoke * 0.28, spoke * 1.18, spoke.cross(Vector3.BACK) * 0.16, core)
					mesh.lance(Vector3.ZERO, spoke.rotated(Vector3.BACK, PI * 0.25) * 0.7, spoke * 0.13, primary)
			"chatgpt":
				mesh.band(slices, 1.0, 0.045, core)
				mesh.band(slices, 0.8, 0.075, primary)
				for i: int in 2:
					mesh.band(12, 1.14, 0.095, core if i == 0 else primary, PI * i - 0.85, 1.7, 0.16)
			"dodge", "combo":
				for i: int in 3:
					mesh.band(10, 1.0, 0.075, primary, TAU * i / 3.0, 1.92, 0.16)
					mesh.band(8, 0.88, 0.045, core, TAU * i / 3.0 + 0.38, 1.46, 0.26)
			_:
				mesh.band(slices, 1.0, 0.055, primary)
		mesh.surface_end()
		if _motif_count < MOTIF_CACHE_LIMIT:
			if variants.is_empty():
				variants = {}
				_motif_mesh_cache[style] = variants
			variants[key] = mesh
			_motif_count += 1
			_ensure_exit_hook()
	return mesh

static func new_motif_material() -> StandardMaterial3D:
	return _get_motif_material_template().duplicate() as StandardMaterial3D

static func attach_motif(parent: Node3D, style: String, primary: Color, core: Color,
		low_perf: bool = false) -> MeshInstance3D:
	if not _live(parent):
		return null
	var layer: MeshInstance3D = MeshInstance3D.new()
	layer.mesh = motif_mesh(style, primary, core, low_perf)
	layer.material_override = new_motif_material()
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

## 黑闪池在开场预设材质，单次斩弧沿用相同的着色器和参数。
static func sword_material(color: Color, heavy: bool, black_flash: bool) -> ShaderMaterial:
	if _get_slash_shader() == null:
		return null
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = _slash_arc_shader
	mat.set_shader_parameter(&"progress", 0.02)
	mat.set_shader_parameter(&"flip", false)
	mat.set_shader_parameter(&"seed", 0.0)
	mat.set_shader_parameter(&"trail_length", 0.92 if black_flash else 0.80)
	mat.set_shader_parameter(&"arc_degrees", 215.0 if black_flash else (175.0 if heavy else 135.0))
	mat.set_shader_parameter(&"arc_center_deg", 90.0)
	mat.set_shader_parameter(&"radius", 0.88)
	mat.set_shader_parameter(&"thickness", 0.52 if black_flash else 0.44)
	if black_flash:
		mat.set_shader_parameter(&"core_color", Color(1.0, 0.24, 0.16, 1.0))
		mat.set_shader_parameter(&"glow_color", Color(0.86, 0.04, 0.08, 1.0))
		mat.set_shader_parameter(&"tail_color", Color(0.08, 0.01, 0.02, 1.0))
		mat.set_shader_parameter(&"core_energy", 3.0)
		mat.set_shader_parameter(&"glow_energy", 2.0)
		mat.set_shader_parameter(&"intensity", 1.85)
	else:
		mat.set_shader_parameter(&"core_color", Color(1.0, 0.98, 0.94, 1.0))
		mat.set_shader_parameter(&"glow_color", Color(color.r, color.g, color.b, 1.0))
		mat.set_shader_parameter(&"tail_color", color.darkened(0.55))
		mat.set_shader_parameter(&"core_energy", 2.2 if heavy else 1.8)
		mat.set_shader_parameter(&"glow_energy", 1.5 if heavy else 1.2)
		mat.set_shader_parameter(&"intensity", 1.5 if heavy else 1.1)
	return mat

static func sword_rotation(yaw: float, heavy: bool, mat: ShaderMaterial) -> Quaternion:
	mat.set_shader_parameter(&"progress", 0.02)
	mat.set_shader_parameter(&"flip", randf() < 0.5)
	mat.set_shader_parameter(&"seed", randf_range(0.0, 99.0))
	var tilt: float = randf_range(-0.34, 0.34)
	return Quaternion(Vector3.UP, yaw) * Quaternion(Vector3.RIGHT, -PI * 0.5 + tilt) * Quaternion(Vector3.FORWARD, 0.30 if heavy else -0.22)

## 第 3 批 MIT 弧光斩击（重击终结 / 黑闪暴击专属）：零贴图程序化新月斩弧，节点自管生命周期 0 泄漏。
static func spawn_sword_slash_arc(parent: Node, pos: Vector3, yaw: float, color: Color,
		heavy: bool = false, black_flash: bool = false, low_perf: bool = false) -> Node3D:
	if low_perf or not _live(parent) or not pos.is_finite():
		return null
	var mat: ShaderMaterial = sword_material(color, heavy, black_flash)
	if mat == null:
		return null
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = _get_slash_quad(heavy, black_flash)
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pose: Transform3D = Transform3D(Basis(sword_rotation(yaw, heavy, mat)), pos)
	if parent is Node3D:
		pose = (parent as Node3D).global_transform.affine_inverse() * pose
	mesh.transform = pose
	var dur: float = 0.28 if black_flash else 0.22
	if _attach_and_auto_free(parent, mesh, dur + 0.12) == null:
		return null
	var tw: Tween = mesh.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter(&"progress", v)
	, 0.02, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.finished.connect(mesh.queue_free, Object.CONNECT_ONE_SHOT)
	return mesh
