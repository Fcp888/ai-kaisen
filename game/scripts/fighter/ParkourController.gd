extends Node
class_name ParkourController
## 3D 攀岩 / 抓边翻越（Ledge Mantle）/ 蹬墙反跳（Wall Jump）模块，挂接在任意 CharacterBody3D 角色节点下

signal climb_started()
signal climb_ended()
signal mantle_started()
signal wall_jumped()
signal stamina_changed(cur: float, max_val: float)

const MAX_STAMINA: float = 100.0
const CLIMB_SPEED: float = 5.8
const WALL_JUMP_UP: float = 11.4
const WALL_JUMP_AWAY: float = 9.4
const MANTLE_DURATION: float = 0.26
const WALL_JUMP_GRACE := 0.10
const MANTLE_EXTRA_REACH := 0.12
const WALL_CHECK_DIST: float = 1.08

var body: CharacterBody3D = null
var stamina: float = MAX_STAMINA
var is_climbing: bool = false
var is_mantling: bool = false
var wall_normal: Vector3 = Vector3.FORWARD
var grab_cooldown: float = 0.0
var mantle_elapsed: float = 0.0
var mantle_start: Vector3 = Vector3.ZERO
var mantle_target: Vector3 = Vector3.ZERO
var _wall_grace := 0.0
var _wall_contact := Vector3.ZERO
var _wall_jump_anim_timer: float = 0.0
var _step_sfx_timer: float = 0.0

func setup(target_body: CharacterBody3D) -> void:
	body = target_body
	stamina = MAX_STAMINA
	cancel_traversal(0.0)

# 受击和 KO 时角色会跳过 step_traversal，仍需清空蹬墙宽限期。
func _physics_process(_delta: float) -> void:
	if _interrupted():
		cancel_traversal(0.0)

func _interrupted() -> bool:
	return is_instance_valid(body) and (body.get("is_dead") == true or ("hitstun_timer" in body and float(body.get("hitstun_timer")) > 0.0))

func cancel_traversal(cooldown: float = 0.24) -> void:
	var was_climbing := is_climbing
	is_climbing = false
	is_mantling = false
	mantle_elapsed = 0.0
	mantle_start = Vector3.ZERO
	mantle_target = Vector3.ZERO
	_wall_grace = 0.0
	_wall_contact = Vector3.ZERO
	_wall_jump_anim_timer = 0.0
	_step_sfx_timer = 0.0
	wall_normal = Vector3.FORWARD
	grab_cooldown = cooldown
	if was_climbing:
		climb_ended.emit()

func reset_for_new_round() -> void:
	cancel_traversal(0.0)
	stamina = MAX_STAMINA
	stamina_changed.emit(stamina, MAX_STAMINA)

func is_busy() -> bool:
	# 输入层在 step_traversal 前询问，避免同一次按键先消耗普通跳跃。
	return is_climbing or is_mantling or _can_grace_jump(get_physics_process_delta_time())

func _can_grace_jump(dt: float) -> bool:
	return _wall_grace > 0.0 and _wall_grace + 0.000001 >= dt and not body.is_on_floor()

func get_recommended_anim() -> String:
	if is_mantling:
		return "Ledge_Mantle"
	if is_climbing:
		return "Wall_Climb"
	if _wall_jump_anim_timer > 0.0:
		return "Wall_Jump"
	return ""

func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if body == null or not is_instance_valid(body):
		return {}
	var world := body.get_world_3d()
	if world == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1 # 只探测场景，忽略台沿上的角色胶囊体。
	q.exclude = [body.get_rid()]
	q.collide_with_areas = false
	q.collide_with_bodies = true
	return world.direct_space_state.intersect_ray(q)

func _is_valid_climb_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var n: Vector3 = hit.get("normal", Vector3.UP)
	if not n.is_finite() or n.length_squared() < 0.000001 or absf(n.normalized().y) > 0.28:
		return false
	var col = hit.get("collider", null)
	if col is Node and (col as Node).is_in_group("climbable"):
		return true
	return false

func _probe_ledge_top(normal: Vector3, wall_hit_pos: Vector3) -> Dictionary:
	var into := Vector3(-normal.x, 0.0, -normal.z).normalized()
	var head_from := body.global_position + Vector3(0, 1.98 + MANTLE_EXTRA_REACH, 0)
	var head_to := head_from + into * (WALL_CHECK_DIST + 0.35)
	if not _raycast(head_from, head_to).is_empty():
		return {}
	var over_x := wall_hit_pos.x + into.x * 0.58
	var over_z := wall_hit_pos.z + into.z * 0.58
	var top_from := Vector3(over_x, body.global_position.y + 2.45 + MANTLE_EXTRA_REACH, over_z)
	var top_to := Vector3(over_x, body.global_position.y + 0.35, over_z)
	var top_hit := _raycast(top_from, top_to)
	if top_hit.is_empty():
		return {}
	var tn: Vector3 = top_hit.get("normal", Vector3.ZERO)
	if not tn.is_finite() or tn.y < 0.72:
		return {}
	return top_hit

func step_traversal(wish_dir: Vector3, jump_just_pressed: bool, dt: float) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion() or _interrupted():
		cancel_traversal(0.0)
		return false
	if not is_finite(dt) or dt <= 0.0:
		return false
	if not wall_normal.is_finite() or Vector2(wall_normal.x, wall_normal.z).length_squared() < 0.000001:
		cancel_traversal(0.0)
		return false
	wish_dir = wish_dir.limit_length() if wish_dir.is_finite() else Vector3.ZERO
	grab_cooldown = maxf(0.0, grab_cooldown - dt)
	_wall_jump_anim_timer = maxf(0.0, _wall_jump_anim_timer - dt)

	# 1) 正在翻越台沿
	if is_mantling:
		mantle_elapsed = minf(MANTLE_DURATION, mantle_elapsed + dt)
		var t := mantle_elapsed / MANTLE_DURATION
		# 抬升先行，前跨与抬升在 28%～65% 之间重叠。
		var next_pos := mantle_start.lerp(mantle_target, smoothstep(0.28, 1.0, t))
		next_pos.y = lerpf(mantle_start.y, mantle_target.y, smoothstep(0.0, 0.65, t))
		body.velocity = Vector3.ZERO
		var motion := (next_pos - body.global_position).limit_length(0.36)
		var collision := body.move_and_collide(motion)
		if collision != null:
			# 贴墙起步时胶囊下缘可能仍抵着台沿。仅补走未完成的上升量，顶板或前方阻挡仍中断。
			var normal := collision.get_normal()
			var rise_left := collision.get_remainder().y
			if rise_left <= 0.0 or normal.y < -0.001 or normal.dot(wall_normal) <= 0.0:
				cancel_traversal()
				return true
			if body.move_and_collide(Vector3.UP * rise_left) != null:
				cancel_traversal()
				return true
		if t >= 1.0 and body.global_position.distance_squared_to(mantle_target) < 0.000001:
			is_mantling = false
			body.velocity = Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized() * 3.5
			if body.get("jumps_left") != null:
				body.set("jumps_left", 2)
		return true

	if jump_just_pressed and (is_climbing or _can_grace_jump(dt)):
		var was_climbing := is_climbing
		_wall_grace = 0.0
		is_climbing = false
		grab_cooldown = 0.24
		_wall_jump_anim_timer = 0.36
		body.velocity = Vector3(wall_normal.x * WALL_JUMP_AWAY, WALL_JUMP_UP, wall_normal.z * WALL_JUMP_AWAY)
		body.rotation.y = atan2(-wall_normal.x, -wall_normal.z)
		if body.get("jumps_left") != null:
			body.set("jumps_left", 1)
		AudioManager.play("whoosh_light", -2.0)
		if was_climbing:
			climb_ended.emit()
		wall_jumped.emit()
		_spawn_traversal_fx(true)
		return true

	_wall_grace = 0.0 if body.is_on_floor() else maxf(0.0, _wall_grace - dt)

	# 2) 正在攀岩
	if is_climbing:
		var into := Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized()
		var check_from := body.global_position + Vector3(0, 1.02, 0)
		var hit := _raycast(check_from, check_from + into * (WALL_CHECK_DIST + 0.35))
		var pushing_away := wish_dir.length_squared() > 0.04 and wish_dir.dot(wall_normal) > 0.55
		if hit.is_empty() or not _is_valid_climb_hit(hit) or pushing_away or stamina <= 0.5:
			is_climbing = false
			grab_cooldown = 0.14
			_wall_grace = WALL_JUMP_GRACE if stamina > 0.5 else 0.0
			climb_ended.emit()
			return false

		wall_normal = (hit["normal"] as Vector3).normalized()
		_wall_contact = hit["position"]
		var ledge := _probe_ledge_top(wall_normal, hit["position"] as Vector3)
		if not ledge.is_empty():
			is_climbing = false
			is_mantling = true
			mantle_elapsed = 0.0
			mantle_start = body.global_position
			var lp: Vector3 = ledge["position"]
			mantle_target = Vector3(lp.x, lp.y + 0.08, lp.z)
			AudioManager.play("mantle", -1.5)
			climb_ended.emit()
			mantle_started.emit()
			_spawn_traversal_fx(false)
			return true

		into = -Vector3(wall_normal.x, 0.0, wall_normal.z).normalized()
		var tangent := Vector3.UP.cross(wall_normal).normalized()
		var lateral := wish_dir.dot(tangent) * 3.6
		body.velocity = (tangent * lateral + Vector3.UP * CLIMB_SPEED + into * 1.4).limit_length(0.30 / dt)
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-into.x, -into.z), minf(1.0, dt * 14.0))
		stamina = maxf(0.0, stamina - dt * 14.0)
		stamina_changed.emit(stamina, MAX_STAMINA)
		_step_sfx_timer -= dt
		if _step_sfx_timer <= 0.0:
			_step_sfx_timer = 0.24
			AudioManager.play("climb_step", -6.0)
		return true

	# 3) 未在攀岩：回复体力并探测前方可攀爬墙面
	var regen := 36.0 if body.is_on_floor() else 14.0
	if stamina < MAX_STAMINA:
		stamina = minf(MAX_STAMINA, stamina + regen * dt)
		stamina_changed.emit(stamina, MAX_STAMINA)

	if grab_cooldown > 0.0 or stamina < 10.0 or wish_dir.length_squared() < 0.04:
		return false
	var probe_dir := wish_dir.normalized()
	var origin := body.global_position + Vector3(0, 1.02, 0)
	var hit := _raycast(origin, origin + probe_dir * WALL_CHECK_DIST)
	if not _is_valid_climb_hit(hit):
		return false
	var wn := (hit["normal"] as Vector3).normalized()
	if probe_dir.dot(-wn) < 0.35:
		return false

	# 矮墙边缘直接触发抓边翻越，否则进入攀岩
	var ledge := _probe_ledge_top(wn, hit["position"] as Vector3)
	if not ledge.is_empty():
		wall_normal = wn
		is_mantling = true
		mantle_elapsed = 0.0
		mantle_start = body.global_position
		var lp: Vector3 = ledge["position"]
		mantle_target = Vector3(lp.x, lp.y + 0.08, lp.z)
		AudioManager.play("mantle", -1.5)
		mantle_started.emit()
		_spawn_traversal_fx(false)
		return true

	wall_normal = wn
	_wall_contact = hit["position"]
	is_climbing = true
	body.velocity = Vector3.ZERO
	_step_sfx_timer = 0.05
	climb_started.emit()
	return true

func _fx_mesh(parent: Node3D, mesh: Mesh, tint: Color, tween: Tween, duration: float) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tint
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	tween.tween_property(material, "albedo_color:a", 0.0, duration)
	return instance

func _spawn_traversal_fx(wall_jump: bool) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
		return
	var parent := body.get_parent()
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return

	var origin := mantle_target + Vector3.UP * 0.04
	var normal := Vector3.UP
	if wall_jump:
		# 复用最近一次命中的墙面，宽限期内也能将蹬脚点投影回墙上。
		normal = wall_normal
		var foot := body.global_position + Vector3.UP * 0.36
		origin = foot + normal * ((_wall_contact - foot).dot(normal) + 0.018)

	var fx := Node3D.new()
	fx.top_level = true
	fx.transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), origin)
	parent.add_child(fx)
	var duration := 0.24 if wall_jump else 0.22
	var tween := fx.create_tween().set_parallel()
	var torus := TorusMesh.new()
	torus.outer_radius = 0.30
	torus.inner_radius = 0.28
	torus.rings = 32
	torus.ring_segments = 6
	var tint := Color(0.78, 0.85, 0.88, 0.74) if wall_jump else Color(0.72, 0.86, 0.88, 0.56)
	var ring := _fx_mesh(fx, torus, tint, tween, duration)
	ring.scale = Vector3.ONE * 0.36
	var end_scale := 1.55 if wall_jump else 0.94
	tween.tween_property(ring, "scale", Vector3.ONE * end_scale, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	if wall_jump:
		var dust := SphereMesh.new()
		dust.radial_segments = 8
		dust.rings = 4
		for i in range(3):
			var puff := _fx_mesh(fx, dust, Color(0.86, 0.82, 0.75, 0.38), tween, duration)
			var spread := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 3.0)
			puff.position = spread * 0.08
			puff.scale = Vector3.ONE * (0.055 + i * 0.012)
			var drift := spread * 0.21 + Vector3.UP * (0.32 - i * 0.06)
			tween.tween_property(puff, "position", drift, duration)
			tween.tween_property(puff, "scale", puff.scale * 1.8, duration)
	tween.chain().tween_callback(fx.queue_free)
