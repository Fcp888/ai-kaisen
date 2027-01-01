extends Node3D
class_name GroundSpikesFx
## 纯程序化晶刺/能量地刺爆发特效。支持四角色专属配色与形态、错峰起伏与单刺独立渐隐，零外部贴图。

const MIN_SPIKE_HEIGHT: float = 0.9
const MAX_SPIKE_HEIGHT: float = 2.15
const RISE_DURATION: float = 0.14
const HOLD_DURATION: float = 0.22
const RETRACT_DURATION: float = 0.34
const MAX_STAGGER_DELAY: float = 0.20
const BASE_ALPHA: float = 0.86
const BASE_EMISSION_ENERGY: float = 1.85

## 四角色地刺视觉配置：Whale 冰青潮刺 / Claude 绯金律柱 / ChatGPT 圣白光晶 / Gemini 紫青星锥
const CHAR_SPIKE_STYLES: Dictionary = {
	"whale": {
		"primary": Color("#38c8ff"), "secondary": Color("#8ef6ff"), "emission": Color("#54e6ff"),
		"energy": 1.90, "tilt_min": 0.22, "tilt_max": 0.42, "rough": 0.18, "metal": 0.10, "hold_mul": 1.05,
	},
	"claude": {
		"primary": Color("#e62c38"), "secondary": Color("#f5c252"), "emission": Color("#ff6a36"),
		"energy": 2.05, "tilt_min": 0.0, "tilt_max": 0.06, "rough": 0.28, "metal": 0.26, "hold_mul": 1.18,
	},
	"chatgpt": {
		"primary": Color("#f0f8ff"), "secondary": Color("#7ce8ff"), "emission": Color("#d4f4ff"),
		"energy": 2.15, "tilt_min": 0.30, "tilt_max": 0.50, "rough": 0.12, "metal": 0.22, "hold_mul": 0.96,
	},
	"gemini": {
		"primary": Color("#7c4dff"), "secondary": Color("#40ebff"), "emission": Color("#9f78ff"),
		"energy": 2.00, "tilt_min": 0.18, "tilt_max": 0.38, "rough": 0.16, "metal": 0.18, "hold_mul": 1.0,
	},
}

static var _cone_mesh: CylinderMesh = null
static var _prism_mesh: PrismMesh = null
static var _pillar_mesh: BoxMesh = null
static var _blade_mesh: PrismMesh = null
static var _star_mesh: CylinderMesh = null

var _elapsed: float = 0.0
var _total_life: float = 0.0
var _base_energy: float = BASE_EMISSION_ENERGY
var _spikes: Array[MeshInstance3D] = []
var _mats: Array[StandardMaterial3D] = []
var _delays: PackedFloat32Array = PackedFloat32Array()
var _holds: PackedFloat32Array = PackedFloat32Array()
var _heights: PackedFloat32Array = PackedFloat32Array()
var _widths: PackedFloat32Array = PackedFloat32Array()
var _base_xz: Array[Vector2] = []


static func _ensure_exit_hook() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.connect(clear_cache, Object.CONNECT_ONE_SHOT)


static func clear_cache() -> void:
	_cone_mesh = null
	_prism_mesh = null
	_pillar_mesh = null
	_blade_mesh = null
	_star_mesh = null
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.disconnect(clear_cache)


static func _get_cone_mesh() -> CylinderMesh:
	if _cone_mesh == null:
		var cone: CylinderMesh = CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.32
		cone.height = 1.0
		cone.radial_segments = 6
		cone.rings = 1
		_cone_mesh = cone
		_ensure_exit_hook()
	return _cone_mesh


static func _get_prism_mesh() -> PrismMesh:
	if _prism_mesh == null:
		var prism: PrismMesh = PrismMesh.new()
		prism.left_to_right = 0.5
		prism.size = Vector3(0.52, 1.0, 0.40)
		_prism_mesh = prism
		_ensure_exit_hook()
	return _prism_mesh


static func _get_pillar_mesh() -> BoxMesh:
	if _pillar_mesh == null:
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(0.46, 1.0, 0.24)
		_pillar_mesh = box
		_ensure_exit_hook()
	return _pillar_mesh


static func _get_blade_mesh() -> PrismMesh:
	if _blade_mesh == null:
		var blade: PrismMesh = PrismMesh.new()
		blade.left_to_right = 0.5
		blade.size = Vector3(0.62, 1.0, 0.24)
		_blade_mesh = blade
		_ensure_exit_hook()
	return _blade_mesh


static func _get_star_mesh() -> CylinderMesh:
	if _star_mesh == null:
		var star: CylinderMesh = CylinderMesh.new()
		star.top_radius = 0.0
		star.bottom_radius = 0.34
		star.height = 1.0
		star.radial_segments = 4
		star.rings = 1
		_star_mesh = star
		_ensure_exit_hook()
	return _star_mesh


static func _resolve_style_id(char_id: String, accent: Color) -> String:
	var id: String = char_id.strip_edges().to_lower()
	if CHAR_SPIKE_STYLES.has(id):
		return id
	if accent.r > 0.74 and accent.g > 0.82 and accent.b > 0.88:
		return "chatgpt"
	if accent.r > 0.72 and accent.b < 0.48:
		return "claude"
	if accent.r > 0.34 and accent.b > 0.72 and accent.g < 0.68:
		return "gemini"
	if accent.b > 0.68 and accent.r < 0.45:
		return "whale"
	return ""


static func _mesh_for_style(style_id: String, is_primary: bool) -> Mesh:
	match style_id:
		"claude":
			return _get_pillar_mesh() if is_primary else _get_prism_mesh()
		"chatgpt":
			return _get_blade_mesh() if is_primary else _get_star_mesh()
		"gemini":
			return _get_star_mesh() if is_primary else _get_cone_mesh()
		_:
			return _get_cone_mesh() if is_primary else _get_prism_mesh()


static func spawn(arena: Node, center: Vector3, accent: Color, radius: float = 5.0,
		spike_count: int = 8, low_perf: bool = false, char_id: String = "") -> void:
	if DisplayServer.get_name() == "headless" or low_perf or not (arena is Node3D):
		return
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return
	if not center.is_finite() or not is_finite(radius) or radius <= 0.0 or spike_count <= 0:
		return
	var fx: GroundSpikesFx = GroundSpikesFx.new()
	fx._configure(center, accent, radius, spike_count, char_id)
	arena.add_child(fx)
	if not is_instance_valid(fx) or not fx.is_inside_tree():
		if is_instance_valid(fx) and not fx.is_queued_for_deletion():
			fx.free()


func _make_spike_mat(albedo: Color, emit: Color, rough: float, metal: float) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.roughness = rough
	mat.metallic = metal
	mat.albedo_color = Color(albedo.r, albedo.g, albedo.b, 0.0)
	mat.emission_enabled = true
	mat.emission = emit
	mat.emission_energy_multiplier = 0.0
	return mat


func _configure(center: Vector3, accent: Color, radius: float, spike_count: int, char_id: String = "") -> void:
	top_level = true
	position = Vector3(center.x, maxf(0.0, center.y), center.z)

	var style_id: String = _resolve_style_id(char_id, accent)
	var has_style: bool = CHAR_SPIKE_STYLES.has(style_id)
	var cfg: Dictionary = CHAR_SPIKE_STYLES[style_id] if has_style else {}
	var primary_col: Color = (cfg["primary"] as Color) if has_style else accent
	var secondary_col: Color = (cfg["secondary"] as Color) if has_style else accent.lerp(Color.WHITE, 0.28)
	var base_emit: Color = (cfg["emission"] as Color) if has_style else accent.lerp(Color.WHITE, 0.18)
	var rough: float = float(cfg.get("rough", 0.24))
	var metal: float = float(cfg.get("metal", 0.14))
	var tilt_min: float = float(cfg.get("tilt_min", 0.24))
	var tilt_max: float = float(cfg.get("tilt_max", 0.44))
	var hold_mul: float = float(cfg.get("hold_mul", 1.0))
	_base_energy = float(cfg.get("energy", BASE_EMISSION_ENERGY))

	var count: int = clampi(spike_count, 4, 16)
	var safe_radius: float = clampf(radius, 1.8, 9.0)
	var start_angle: float = randf_range(0.0, TAU)
	var max_end: float = 0.0

	for i: int in range(count):
		var is_primary: bool = (i % 2) == 0
		var frac: float = float(i) / float(count)
		var angle: float = start_angle + TAU * frac + randf_range(-0.16, 0.16)
		var ring_ratio: float = randf_range(0.44, 0.62) if is_primary else randf_range(0.68, 0.92)
		var dist: float = safe_radius * ring_ratio
		var dir_x: float = cos(angle)
		var dir_z: float = sin(angle)
		var raw_height: float = randf_range(1.28, 2.10) if is_primary else randf_range(0.92, 1.58)
		var target_h: float = clampf(raw_height, MIN_SPIKE_HEIGHT, MAX_SPIKE_HEIGHT)
		var base_w: float = randf_range(0.76, 1.12) if is_primary else randf_range(0.64, 0.96)
		# 径向波前 + 周向错峰：让地刺按涟漪节奏起伏并独立渐隐，不再整组同步生硬消失。
		var radial_t: float = clampf((ring_ratio - 0.44) / 0.48, 0.0, 1.0)
		var wave_t: float = 0.5 + 0.5 * sin(frac * TAU * 2.0)
		var delay: float = clampf(radial_t * 0.68 + wave_t * 0.32, 0.0, 1.0) * MAX_STAGGER_DELAY
		var hold_dur: float = HOLD_DURATION * hold_mul * randf_range(0.84, 1.24)
		max_end = maxf(max_end, delay + RISE_DURATION + hold_dur + RETRACT_DURATION)

		var col: Color = primary_col if is_primary else secondary_col
		var emit_col: Color = base_emit if is_primary else secondary_col.lerp(Color.WHITE, 0.22)
		var mat: StandardMaterial3D = _make_spike_mat(col, emit_col, rough, metal)

		var spike: MeshInstance3D = MeshInstance3D.new()
		spike.mesh = _mesh_for_style(style_id, is_primary)
		spike.material_override = mat
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var yaw: float = atan2(dir_x, dir_z)
		var tilt: float = randf_range(tilt_min, tilt_max)
		var roll: float = randf_range(-0.10, 0.10) if style_id != "claude" else randf_range(-0.03, 0.03)
		spike.rotation = Vector3(tilt, yaw, roll)
		spike.position = Vector3(dir_x * dist, -0.35, dir_z * dist)
		spike.scale = Vector3(base_w * 0.2, 0.05, base_w * 0.2)
		spike.visible = false
		add_child(spike)

		_spikes.append(spike)
		_mats.append(mat)
		_delays.append(delay)
		_holds.append(hold_dur)
		_heights.append(target_h)
		_widths.append(base_w)
		_base_xz.append(Vector2(dir_x * dist, dir_z * dist))

	_total_life = max_end + 0.04


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_elapsed += delta

	for i: int in range(_spikes.size()):
		var spike: MeshInstance3D = _spikes[i]
		if not is_instance_valid(spike):
			continue
		var hold_dur: float = _holds[i]
		var hold_end: float = RISE_DURATION + hold_dur
		var spike_life: float = hold_end + RETRACT_DURATION
		var t: float = _elapsed - _delays[i]
		if t <= 0.0 or t >= spike_life:
			spike.visible = false
			continue
		spike.visible = true
		var h_factor: float = 1.0
		var w_factor: float = 1.0
		var alpha_factor: float = 1.0
		var glow_mul: float = 1.0
		if t < RISE_DURATION:
			var u_rise: float = clampf(t / RISE_DURATION, 0.0, 1.0)
			var inv: float = 1.0 - u_rise
			var ease_out: float = 1.0 - inv * inv * inv
			h_factor = lerpf(0.06, 1.0, ease_out)
			w_factor = lerpf(0.45, 1.0, ease_out)
			alpha_factor = smoothstep(0.0, 0.55, u_rise)
			glow_mul = lerpf(1.35, 1.0, u_rise)
		elif t < hold_end:
			var u_hold: float = clampf((t - RISE_DURATION) / maxf(hold_dur, 0.01), 0.0, 1.0)
			var bob: float = sin(u_hold * PI) * 0.05
			h_factor = 1.0 + bob - 0.04 * u_hold
			glow_mul = 0.92 + 0.14 * sin((_elapsed * 9.0) + float(i) * 0.9)
		else:
			var u_out: float = clampf((t - hold_end) / RETRACT_DURATION, 0.0, 1.0)
			var fade: float = 1.0 - smoothstep(0.0, 1.0, u_out)
			h_factor = maxf(0.04, lerpf(0.04, 1.0, fade * fade))
			w_factor = maxf(0.14, lerpf(0.14, 1.0, fade))
			alpha_factor = fade
			glow_mul = fade

		var cur_h: float = _heights[i] * h_factor
		var cur_w: float = _widths[i] * w_factor
		var xz: Vector2 = _base_xz[i]
		spike.scale = Vector3(cur_w, cur_h, cur_w)
		spike.position = Vector3(xz.x, cur_h * 0.44 - 0.14, xz.y)
		var mat: StandardMaterial3D = _mats[i]
		if mat != null:
			mat.albedo_color.a = BASE_ALPHA * alpha_factor
			mat.emission_energy_multiplier = _base_energy * alpha_factor * glow_mul

	if _elapsed >= _total_life:
		set_process(false)
		queue_free()


func _exit_tree() -> void:
	set_process(false)
	_spikes.clear()
	_mats.clear()
	_delays.clear()
	_holds.clear()
	_heights.clear()
	_widths.clear()
	_base_xz.clear()
