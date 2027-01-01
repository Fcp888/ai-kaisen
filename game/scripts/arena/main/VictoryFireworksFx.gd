extends Node3D
## 终局胜利高空星芒礼花（零外部贴图、零定时器节点、纯 _process 驱动、0 ObjectDB 泄漏）。

const FX_NODE_NAME: StringName = &"VictoryFireworksFx"
const MAX_SPARKS: int = 84
const GRAVITY: float = 5.4
const WAVE_TIMES: Array[float] = [0.06, 0.52, 1.04, 1.62]
const GOLD_COLOR: Color = Color(1.0, 0.88, 0.42, 1.0)
const CYAN_WHITE: Color = Color(0.82, 0.97, 1.0, 1.0)

var _center: Vector3 = Vector3.ZERO
var _accent: Color = GOLD_COLOR
var _elapsed: float = 0.0
var _wave_idx: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _rocket_mesh: SphereMesh = null
var _spark_mesh: BoxMesh = null
var _mat_accent: StandardMaterial3D = null
var _mat_gold: StandardMaterial3D = null
var _mat_cyan: StandardMaterial3D = null

var _rockets: Array[Dictionary] = []
var _sparks: Array[Dictionary] = []


static func trigger(arena: Node3D, center: Vector3, accent: Color, low_perf: bool) -> void:
	if DisplayServer.get_name() == "headless" or low_perf:
		return
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return
	if not center.is_finite():
		return
	clear(arena)
	var fx: Node3D = new()
	fx.name = FX_NODE_NAME
	fx.call("_setup", center, accent)
	arena.add_child(fx)


static func clear(arena: Node) -> void:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion():
		return
	var existing: Node = arena.get_node_or_null(NodePath(FX_NODE_NAME))
	if is_instance_valid(existing) and not existing.is_queued_for_deletion():
		if existing.has_method("_cleanup_all"):
			existing.call("_cleanup_all")
		existing.queue_free()


func _setup(center: Vector3, accent: Color) -> void:
	_center = center
	_accent = Color(accent.r, accent.g, accent.b, 1.0)
	_rng.randomize()
	_rocket_mesh = SphereMesh.new()
	_rocket_mesh.radius = 0.14
	_rocket_mesh.height = 0.28
	_rocket_mesh.radial_segments = 6
	_rocket_mesh.rings = 4
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.09, 0.09, 0.62)
	_mat_accent = _make_glow_mat(_accent)
	_mat_gold = _make_glow_mat(GOLD_COLOR)
	_mat_cyan = _make_glow_mat(CYAN_WHITE)


func _make_glow_mat(col: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = col
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	return mat


func _process(dt: float) -> void:
	if not is_finite(dt) or dt <= 0.0:
		return
	var step: float = minf(dt, 0.05)
	_elapsed += step
	while _wave_idx < WAVE_TIMES.size() and _elapsed >= WAVE_TIMES[_wave_idx]:
		var count: int = 2 if (_wave_idx == 1 or _wave_idx == 3) else 1
		for i: int in count:
			_launch_rocket(_wave_idx, i)
		_wave_idx += 1
	_tick_rockets(step)
	_tick_sparks(step)
	if _wave_idx >= WAVE_TIMES.size() and _rockets.is_empty() and _sparks.is_empty():
		queue_free()


func _launch_rocket(wave_index: int, sub_index: int) -> void:
	var angle: float = _rng.randf_range(0.0, TAU) + float(wave_index) * 1.15 + float(sub_index) * PI
	var radius: float = _rng.randf_range(4.2, 11.6)
	var apex_y: float = _rng.randf_range(6.8, 13.2)
	var offset: Vector3 = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	var start_pos: Vector3 = Vector3(_center.x + offset.x * 0.85, maxf(_center.y + 1.4, 1.4), _center.z + offset.z * 0.85)
	var apex_pos: Vector3 = Vector3(_center.x + offset.x, _center.y + apex_y, _center.z + offset.z)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = _rocket_mesh
	node.material_override = _mat_gold if (wave_index % 2 == 0) else _mat_cyan
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_position = start_pos
	_rockets.append({
		"node": node,
		"start": start_pos,
		"apex": apex_pos,
		"age": 0.0,
		"dur": _rng.randf_range(0.42, 0.58),
		"trail_cd": 0.0,
	})


func _tick_rockets(dt: float) -> void:
	for i: int in range(_rockets.size() - 1, -1, -1):
		var r: Dictionary = _rockets[i]
		var node: MeshInstance3D = r["node"] as MeshInstance3D
		if not is_instance_valid(node):
			_rockets.remove_at(i)
			continue
		var age: float = float(r["age"]) + dt
		var dur: float = float(r["dur"])
		var t: float = clampf(age / dur, 0.0, 1.0)
		var ease_t: float = 1.0 - (1.0 - t) * (1.0 - t)
		var pos: Vector3 = (r["start"] as Vector3).lerp(r["apex"] as Vector3, ease_t)
		node.global_position = pos
		node.scale = Vector3.ONE * lerpf(1.15, 0.65, t)
		r["age"] = age
		var tcd: float = float(r["trail_cd"]) - dt
		if tcd <= 0.0:
			tcd = 0.07
			_spawn_spark(pos, Vector3(_rng.randf_range(-0.6, 0.6), -1.8, _rng.randf_range(-0.6, 0.6)), _mat_gold, 0.28, 0.55)
		r["trail_cd"] = tcd
		if t >= 1.0:
			node.queue_free()
			_rockets.remove_at(i)
			_burst_at(pos)


func _burst_at(origin: Vector3) -> void:
	var spark_count: int = 16
	var mats: Array[StandardMaterial3D] = [_mat_accent, _mat_gold, _mat_cyan]
	for i: int in spark_count:
		var phi: float = acos(1.0 - 2.0 * (float(i) + 0.5) / float(spark_count))
		var theta: float = float(i) * 2.39996 + _rng.randf_range(-0.18, 0.18)
		var dir: Vector3 = Vector3(sin(phi) * cos(theta), cos(phi), sin(phi) * sin(theta)).normalized()
		var speed: float = _rng.randf_range(4.2, 7.6)
		var mat: StandardMaterial3D = mats[i % mats.size()]
		var life: float = _rng.randf_range(0.68, 1.08)
		_spawn_spark(origin, dir * speed, mat, life, _rng.randf_range(0.85, 1.35))


func _spawn_spark(origin: Vector3, vel: Vector3, mat: StandardMaterial3D, life: float, scale_mul: float) -> void:
	if _sparks.size() >= MAX_SPARKS:
		var oldest: Dictionary = _sparks.pop_front()
		var old_node: MeshInstance3D = oldest.get("node") as MeshInstance3D
		if is_instance_valid(old_node):
			old_node.queue_free()
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = _spark_mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_position = origin
	_orient_spark(node, vel)
	_sparks.append({
		"node": node,
		"vel": vel,
		"age": 0.0,
		"life": life,
		"scale": scale_mul,
	})


func _orient_spark(node: MeshInstance3D, vel: Vector3) -> void:
	if vel.length_squared() > 0.001:
		var dir: Vector3 = vel.normalized()
		var up: Vector3 = Vector3.RIGHT if absf(dir.y) > 0.92 else Vector3.UP
		node.basis = Basis.looking_at(dir, up)


func _tick_sparks(dt: float) -> void:
	for i: int in range(_sparks.size() - 1, -1, -1):
		var s: Dictionary = _sparks[i]
		var node: MeshInstance3D = s["node"] as MeshInstance3D
		if not is_instance_valid(node):
			_sparks.remove_at(i)
			continue
		var age: float = float(s["age"]) + dt
		var life: float = float(s["life"])
		if age >= life:
			node.queue_free()
			_sparks.remove_at(i)
			continue
		var vel: Vector3 = s["vel"] as Vector3
		vel.y -= GRAVITY * dt
		vel *= maxf(0.0, 1.0 - 1.45 * dt)
		node.global_position += vel * dt
		_orient_spark(node, vel)
		var t: float = clampf(age / life, 0.0, 1.0)
		var sc: float = float(s["scale"]) * lerpf(1.0, 0.25, t)
		node.scale = Vector3(sc, sc, sc * lerpf(1.35, 0.45, t))
		node.transparency = t * t
		s["vel"] = vel
		s["age"] = age


func _cleanup_all() -> void:
	for r: Dictionary in _rockets:
		var n: MeshInstance3D = r.get("node") as MeshInstance3D
		if is_instance_valid(n):
			n.queue_free()
	_rockets.clear()
	for s: Dictionary in _sparks:
		var n: MeshInstance3D = s.get("node") as MeshInstance3D
		if is_instance_valid(n):
			n.queue_free()
	_sparks.clear()


func _exit_tree() -> void:
	_cleanup_all()
	_rocket_mesh = null
	_spark_mesh = null
	_mat_accent = null
	_mat_gold = null
	_mat_cyan = null
