extends RefCounted
## 战斗特效共享资源缓存与预热辅助：集中管理场景/着色器/几何体/材质模板缓存及退树清理。

const SCENES: Dictionary = {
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
const COMBAT_CORE: Array[String] = ["lightning", "impact", "azure", "steel", "gold"]
const MOTIF_CACHE_LIMIT: int = 128
const _EMPTY: Dictionary = {}
const SWORD_SLASH_SHADER_PATH: String = "res://assets/vfx_shaders/batch3/sword_slash_arc.gdshader"

static var _scene_cache: Dictionary = {}
static var _slash_arc_shader: Shader = null
static var _motif_mesh_cache: Dictionary = {}
static var _motif_count: int = 0
static var _motif_mat_template: StandardMaterial3D = null
static var _primitive_mesh_cache: Dictionary = {}
static var _slash_quad_cache: Dictionary = {}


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


static func ensure_exit_hook() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.connect(clear_cache, Object.CONNECT_ONE_SHOT)


static func get_motif_material_template() -> StandardMaterial3D:
	if _motif_mat_template == null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_motif_mat_template = mat
		ensure_exit_hook()
	return _motif_mat_template


static func new_motif_material() -> StandardMaterial3D:
	return get_motif_material_template().duplicate() as StandardMaterial3D


static func get_slash_quad(heavy: bool, black_flash: bool) -> QuadMesh:
	var key: String = "bf" if black_flash else ("heavy" if heavy else "light")
	var quad: QuadMesh = _slash_quad_cache.get(key) as QuadMesh
	if quad == null:
		quad = QuadMesh.new()
		var side: float = 3.9 if black_flash else (3.35 if heavy else 2.55)
		quad.size = Vector2(side, side)
		_slash_quad_cache[key] = quad
		ensure_exit_hook()
	return quad


static func get_slash_shader() -> Shader:
	if _slash_arc_shader == null and ResourceLoader.exists(SWORD_SLASH_SHADER_PATH, "Shader"):
		_slash_arc_shader = ResourceLoader.load(SWORD_SLASH_SHADER_PATH, "Shader") as Shader
		if _slash_arc_shader != null:
			ensure_exit_hook()
	return _slash_arc_shader


static func load_scene(key: String) -> PackedScene:
	if not SCENES.has(key):
		return null
	var path: String = str(SCENES[key])
	var scene: PackedScene = _scene_cache.get(path) as PackedScene
	if scene == null:
		if not ResourceLoader.exists(path, "PackedScene"):
			return null
		scene = ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene == null:
			return null
		ensure_exit_hook()
		_scene_cache[path] = scene
	return scene


static func preload_combat_core() -> void:
	for key: String in COMBAT_CORE:
		load_scene(key)
	get_motif_material_template()
	get_slash_shader()


static func shared_torus(key: StringName, inner: float, outer: float, rings: int) -> TorusMesh:
	var ring: TorusMesh = _primitive_mesh_cache.get(key) as TorusMesh
	if ring == null:
		ring = TorusMesh.new()
		ring.inner_radius = inner
		ring.outer_radius = outer
		ring.rings = rings
		ring.ring_segments = 6
		_primitive_mesh_cache[key] = ring
		ensure_exit_hook()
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
		ensure_exit_hook()
	return sp


static func get_cached_motif(style: String, key: Vector3i) -> StrokeMesh:
	var variants: Dictionary = _motif_mesh_cache.get(style, _EMPTY)
	return variants.get(key) as StrokeMesh


static func store_cached_motif(style: String, key: Vector3i, mesh: StrokeMesh) -> void:
	if _motif_count >= MOTIF_CACHE_LIMIT:
		return
	var variants: Dictionary = _motif_mesh_cache.get(style, _EMPTY)
	if variants.is_empty():
		variants = {}
		_motif_mesh_cache[style] = variants
	variants[key] = mesh
	_motif_count += 1
	ensure_exit_hook()


static func sword_material(color: Color, heavy: bool, black_flash: bool) -> ShaderMaterial:
	var shader: Shader = get_slash_shader()
	if shader == null:
		return null
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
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
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.disconnect(clear_cache)
