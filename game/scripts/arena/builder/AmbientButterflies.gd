extends Node3D
## 青竹林谷（苍青/暖白萤蝶）与星海神殿（淡紫/圣白星蝶）外圈飘舞蝶群。
## 使用单个 MultiMeshInstance3D 批量渲染；移动端/无头/低配模式下 0 创建、0 开销，退树即净。

const StageThemes: GDScript = preload("res://scripts/arena/builder/StageThemes.gd")
const BUTTERFLY_SHADER: Shader = preload("res://shaders/butterfly_wing.gdshader")

const MIN_RING_RADIUS: float = 11.0
const MAX_RING_RADIUS: float = 26.0
const MIN_HEIGHT: float = 1.2
const MAX_HEIGHT: float = 6.2
const SWARM_COUNT: int = 28
const PERF_POLL_INTERVAL: float = 0.5

var _mmi: MultiMeshInstance3D = null
var _multimesh: MultiMesh = null
var _shader_mat: ShaderMaterial = null
var _perf_probe: Node = null
var _elapsed: float = 0.0
var _perf_poll_acc: float = 0.0
var _low_perf_hidden: bool = false
var _count: int = 0

var _base_angle: PackedFloat32Array = PackedFloat32Array()
var _ang_speed: PackedFloat32Array = PackedFloat32Array()
var _base_radius: PackedFloat32Array = PackedFloat32Array()
var _rad_amp: PackedFloat32Array = PackedFloat32Array()
var _rad_freq: PackedFloat32Array = PackedFloat32Array()
var _base_y: PackedFloat32Array = PackedFloat32Array()
var _bob_amp: PackedFloat32Array = PackedFloat32Array()
var _bob_freq: PackedFloat32Array = PackedFloat32Array()
var _phase: PackedFloat32Array = PackedFloat32Array()
var _scale_vals: PackedFloat32Array = PackedFloat32Array()


static func is_supported_stage(mode: int) -> bool:
	return mode == StageThemes.BAMBOO_VALLEY or mode == StageThemes.STAR_TEMPLE


static func can_spawn(mode: int, low_perf: bool = false) -> bool:
	if not is_supported_stage(mode):
		return false
	if DisplayServer.get_name() == "headless":
		return false
	if low_perf or OS.has_feature("mobile"):
		return false
	return true


func setup(mode: int, radius: float, low_perf: bool = false) -> bool:
	name = "AmbientButterflies"
	if not can_spawn(mode, low_perf):
		set_process(false)
		return false

	var is_bamboo: bool = mode == StageThemes.BAMBOO_VALLEY
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = BUTTERFLY_SHADER
	if is_bamboo:
		_shader_mat.set_shader_parameter("u_color_primary", Color(0.36, 0.88, 0.78, 1.0))
		_shader_mat.set_shader_parameter("u_color_secondary", Color(0.97, 0.95, 0.80, 1.0))
		_shader_mat.set_shader_parameter("u_edge_color", Color(0.80, 1.0, 0.92, 1.0))
		_shader_mat.set_shader_parameter("u_emission_energy", 0.95)
		_shader_mat.set_shader_parameter("u_flap_speed", 10.0)
	else:
		_shader_mat.set_shader_parameter("u_color_primary", Color(0.75, 0.56, 0.98, 1.0))
		_shader_mat.set_shader_parameter("u_color_secondary", Color(0.96, 0.95, 1.0, 1.0))
		_shader_mat.set_shader_parameter("u_edge_color", Color(0.98, 0.84, 0.56, 1.0))
		_shader_mat.set_shader_parameter("u_emission_energy", 1.12)
		_shader_mat.set_shader_parameter("u_flap_speed", 9.2)
	_shader_mat.set_shader_parameter("u_flap_amp", 0.82)
	_shader_mat.set_shader_parameter("u_dim", 1.0)

	var wing_mesh: PlaneMesh = PlaneMesh.new()
	wing_mesh.size = Vector2(0.46, 0.38)
	wing_mesh.subdivide_width = 4
	wing_mesh.subdivide_depth = 1

	_count = SWARM_COUNT
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_custom_data = true
	_multimesh.mesh = wing_mesh
	_multimesh.instance_count = _count

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261231 if is_bamboo else 20270101
	var inner_r: float = clampf(maxf(MIN_RING_RADIUS, radius * 0.62), MIN_RING_RADIUS, 18.0)
	var outer_r: float = MAX_RING_RADIUS

	_base_angle.resize(_count)
	_ang_speed.resize(_count)
	_base_radius.resize(_count)
	_rad_amp.resize(_count)
	_rad_freq.resize(_count)
	_base_y.resize(_count)
	_bob_amp.resize(_count)
	_bob_freq.resize(_count)
	_phase.resize(_count)
	_scale_vals.resize(_count)

	for i: int in range(_count):
		var dir_sign: float = 1.0 if (i % 2 == 0) else -1.0
		_base_angle[i] = TAU * float(i) / float(_count) + rng.randf_range(-0.18, 0.18)
		_ang_speed[i] = dir_sign * rng.randf_range(0.055, 0.125)
		_base_radius[i] = rng.randf_range(inner_r + 0.8, outer_r - 1.1)
		_rad_amp[i] = rng.randf_range(0.45, 1.05)
		_rad_freq[i] = rng.randf_range(0.32, 0.68)
		_base_y[i] = rng.randf_range(MIN_HEIGHT + 0.55, MAX_HEIGHT - 0.65)
		_bob_amp[i] = rng.randf_range(0.28, 0.58)
		_bob_freq[i] = rng.randf_range(0.65, 1.35)
		_phase[i] = rng.randf_range(0.0, TAU)
		_scale_vals[i] = rng.randf_range(0.76, 1.24)
		var speed_mul: float = rng.randf_range(0.82, 1.22)
		var tint_mix: float = rng.randf_range(0.0, 1.0)
		var alpha_mul: float = rng.randf_range(0.78, 1.0)
		_multimesh.set_instance_custom_data(i, Color(_phase[i], speed_mul, tint_mix, alpha_mul))

	_update_transforms(0.0)

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "ButterflySwarmMesh"
	_mmi.multimesh = _multimesh
	_mmi.material_override = _shader_mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.extra_cull_margin = 2.0
	add_child(_mmi)
	set_process(true)
	return true


func _ready() -> void:
	_perf_probe = _find_perf_probe()
	_sync_perf_state()


func _process(delta: float) -> void:
	if _multimesh == null or _mmi == null:
		set_process(false)
		return
	_perf_poll_acc += delta
	if _perf_poll_acc >= PERF_POLL_INTERVAL:
		_perf_poll_acc = 0.0
		_sync_perf_state()
	if _low_perf_hidden:
		return
	_elapsed += delta
	_update_transforms(_elapsed)


func set_domain_dim(dim: float) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("u_dim", clampf(dim, 0.0, 1.0))


func set_low_perf(enabled: bool) -> void:
	_low_perf_hidden = enabled
	if _mmi != null and is_instance_valid(_mmi):
		_mmi.visible = not enabled


func _find_perf_probe() -> Node:
	var cur: Node = get_parent()
	for _step: int in range(4):
		if cur == null:
			break
		if cur.has_method("_decor_lightweight") or cur.has_method("_is_low_perf"):
			return cur
		cur = cur.get_parent()
	return null


func _sync_perf_state() -> void:
	if _perf_probe == null or not is_instance_valid(_perf_probe):
		return
	var is_low: bool = false
	if _perf_probe.has_method("_decor_lightweight"):
		is_low = bool(_perf_probe.call("_decor_lightweight"))
	elif _perf_probe.has_method("_is_low_perf"):
		is_low = bool(_perf_probe.call("_is_low_perf"))
	if is_low != _low_perf_hidden:
		set_low_perf(is_low)


func _update_transforms(t: float) -> void:
	for i: int in range(_count):
		var ph: float = _phase[i]
		var ang: float = _base_angle[i] + _ang_speed[i] * t
		var rw: float = _rad_freq[i] * t + ph
		var bw: float = _bob_freq[i] * t + ph * 1.3
		var r: float = clampf(_base_radius[i] + sin(rw) * _rad_amp[i], MIN_RING_RADIUS, MAX_RING_RADIUS)
		var y: float = clampf(_base_y[i] + sin(bw) * _bob_amp[i], MIN_HEIGHT, MAX_HEIGHT)
		var ca: float = cos(ang)
		var sa: float = sin(ang)
		var pos: Vector3 = Vector3(ca * r, y, sa * r)

		var dr: float = cos(rw) * _rad_amp[i] * _rad_freq[i]
		var vx: float = dr * ca - r * sa * _ang_speed[i]
		var vz: float = dr * sa + r * ca * _ang_speed[i]
		var vy: float = cos(bw) * _bob_amp[i] * _bob_freq[i]
		var fwd: Vector3 = Vector3(vx, vy * 0.45, vz).normalized()
		if fwd.length_squared() < 0.001:
			fwd = Vector3(-sa, 0.0, ca)
		var right: Vector3 = Vector3.UP.cross(fwd).normalized()
		if right.length_squared() < 0.001:
			right = Vector3.RIGHT
		var up: Vector3 = fwd.cross(right).normalized()
		var s: float = _scale_vals[i]
		var basis: Basis = Basis(right * s, up * s, fwd * s)
		_multimesh.set_instance_transform(i, Transform3D(basis, pos))


func _exit_tree() -> void:
	set_process(false)
	_perf_probe = null
	_mmi = null
	_multimesh = null
	_shader_mat = null
