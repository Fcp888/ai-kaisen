extends Node3D
class_name GroundSpikesFx
## 纯程序化晶刺/能量地刺爆发特效。零外部贴图、零定时器、退树与结束自动清理。

const MIN_SPIKE_HEIGHT: float = 0.9
const MAX_SPIKE_HEIGHT: float = 2.1
const RISE_DURATION: float = 0.14
const HOLD_DURATION: float = 0.22
const RETRACT_DURATION: float = 0.32
const MAX_STAGGER_DELAY: float = 0.12
const BASE_ALPHA: float = 0.82
const BASE_EMISSION_ENERGY: float = 1.75

static var _cone_mesh: CylinderMesh = null
static var _prism_mesh: PrismMesh = null

var _elapsed: float = 0.0
var _total_life: float = 0.0
var _mat: StandardMaterial3D = null
var _spikes: Array[MeshInstance3D] = []
var _delays: PackedFloat32Array = PackedFloat32Array()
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
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null and is_instance_valid(tree.root) and tree.root.tree_exiting.is_connected(clear_cache):
		tree.root.tree_exiting.disconnect(clear_cache)


static func _get_cone_mesh() -> CylinderMesh:
	if _cone_mesh == null:
		var cone: CylinderMesh = CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.36
		cone.height = 1.0
		cone.radial_segments = 5
		cone.rings = 1
		_cone_mesh = cone
		_ensure_exit_hook()
	return _cone_mesh


static func _get_prism_mesh() -> PrismMesh:
	if _prism_mesh == null:
		var prism: PrismMesh = PrismMesh.new()
		prism.left_to_right = 0.5
		prism.size = Vector3(0.54, 1.0, 0.42)
		_prism_mesh = prism
		_ensure_exit_hook()
	return _prism_mesh


static func spawn(arena: Node, center: Vector3, accent: Color, radius: float = 5.0,
		spike_count: int = 8, low_perf: bool = false) -> void:
	if DisplayServer.get_name() == "headless" or low_perf or not (arena is Node3D):
		return
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return
	if not center.is_finite() or not is_finite(radius) or radius <= 0.0 or spike_count <= 0:
		return
	var fx: GroundSpikesFx = GroundSpikesFx.new()
	fx._configure(center, accent, radius, spike_count)
	arena.add_child(fx)
	if not is_instance_valid(fx) or not fx.is_inside_tree():
		if is_instance_valid(fx) and not fx.is_queued_for_deletion():
			fx.free()


func _configure(center: Vector3, accent: Color, radius: float, spike_count: int) -> void:
	top_level = true
	position = Vector3(center.x, maxf(0.0, center.y), center.z)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_BACK
	mat.roughness = 0.24
	mat.metallic = 0.14
	mat.albedo_color = Color(accent.r, accent.g, accent.b, BASE_ALPHA)
	mat.emission_enabled = true
	mat.emission = accent.lerp(Color.WHITE, 0.18)
	mat.emission_energy_multiplier = BASE_EMISSION_ENERGY
	_mat = mat

	var count: int = clampi(spike_count, 4, 16)
	var safe_radius: float = clampf(radius, 1.8, 9.0)
	var cone_mesh: CylinderMesh = _get_cone_mesh()
	var prism_mesh: PrismMesh = _get_prism_mesh()
	var start_angle: float = randf_range(0.0, TAU)

	for i: int in range(count):
		var is_primary: bool = (i % 2) == 0
		var angle: float = start_angle + (TAU * float(i) / float(count)) + randf_range(-0.18, 0.18)
		var ring_ratio: float = randf_range(0.46, 0.62) if is_primary else randf_range(0.68, 0.90)
		var dist: float = safe_radius * ring_ratio
		var dir_x: float = cos(angle)
		var dir_z: float = sin(angle)
		var raw_height: float = randf_range(1.25, 2.05) if is_primary else randf_range(0.92, 1.55)
		var target_h: float = clampf(raw_height, MIN_SPIKE_HEIGHT, MAX_SPIKE_HEIGHT)
		var base_w: float = randf_range(0.76, 1.12) if is_primary else randf_range(0.64, 0.96)
		var delay: float = clampf((ring_ratio - 0.46) / 0.44, 0.0, 1.0) * MAX_STAGGER_DELAY

		var spike: MeshInstance3D = MeshInstance3D.new()
		spike.mesh = cone_mesh if is_primary else prism_mesh
		spike.material_override = _mat
		spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var yaw: float = atan2(dir_x, dir_z)
		var tilt: float = randf_range(0.24, 0.44)
		var roll: float = randf_range(-0.12, 0.12)
		spike.rotation = Vector3(tilt, yaw, roll)
		spike.position = Vector3(dir_x * dist, -0.35, dir_z * dist)
		spike.scale = Vector3(base_w * 0.2, 0.05, base_w * 0.2)
		spike.visible = false
		add_child(spike)

		_spikes.append(spike)
		_delays.append(delay)
		_heights.append(target_h)
		_widths.append(base_w)
		_base_xz.append(Vector2(dir_x * dist, dir_z * dist))

	_total_life = MAX_STAGGER_DELAY + RISE_DURATION + HOLD_DURATION + RETRACT_DURATION


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_elapsed += delta
	var spike_life: float = RISE_DURATION + HOLD_DURATION + RETRACT_DURATION
	var hold_end: float = RISE_DURATION + HOLD_DURATION
	var max_alpha: float = 0.0

	for i: int in range(_spikes.size()):
		var spike: MeshInstance3D = _spikes[i]
		if not is_instance_valid(spike):
			continue
		var t: float = _elapsed - _delays[i]
		if t <= 0.0 or t >= spike_life:
			spike.visible = false
			continue
		spike.visible = true
		var h_factor: float = 1.0
		var w_factor: float = 1.0
		var alpha_factor: float = 1.0
		if t < RISE_DURATION:
			var u_rise: float = clampf(t / RISE_DURATION, 0.0, 1.0)
			var inv: float = 1.0 - u_rise
			var ease_out: float = 1.0 - inv * inv * inv
			h_factor = lerpf(0.06, 1.0, ease_out)
			w_factor = lerpf(0.45, 1.0, ease_out)
			alpha_factor = clampf(u_rise * 2.2, 0.0, 1.0)
		elif t < hold_end:
			var u_hold: float = clampf((t - RISE_DURATION) / HOLD_DURATION, 0.0, 1.0)
			h_factor = 1.0 - 0.04 * u_hold
		else:
			var u_out: float = clampf((t - hold_end) / RETRACT_DURATION, 0.0, 1.0)
			h_factor = maxf(0.04, 1.0 - u_out * u_out)
			w_factor = maxf(0.12, 1.0 - u_out * 0.72)
			alpha_factor = 1.0 - u_out

		var cur_h: float = _heights[i] * h_factor
		var cur_w: float = _widths[i] * w_factor
		var xz: Vector2 = _base_xz[i]
		spike.scale = Vector3(cur_w, cur_h, cur_w)
		spike.position = Vector3(xz.x, cur_h * 0.44 - 0.14, xz.y)
		if alpha_factor > max_alpha:
			max_alpha = alpha_factor

	if _mat != null:
		_mat.albedo_color.a = BASE_ALPHA * max_alpha
		_mat.emission_energy_multiplier = BASE_EMISSION_ENERGY * max_alpha

	if _elapsed >= _total_life:
		set_process(false)
		queue_free()


func _exit_tree() -> void:
	set_process(false)
	_spikes.clear()
	_delays.clear()
	_heights.clear()
	_widths.clear()
	_base_xz.clear()
	_mat = null
