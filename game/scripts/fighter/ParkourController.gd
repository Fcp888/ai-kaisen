extends Node
class_name ParkourController
## 3D 攀岩 / 抓边翻越（Ledge Mantle）/ 蹬墙反跳（Wall Jump）模块，挂接在任意 CharacterBody3D 角色节点下

signal climb_started()
signal climb_ended()
signal wall_slide_started()
signal wall_slide_ended()
signal mantle_started()
signal wall_jumped()
signal stamina_changed(cur: float, max_val: float)

const MAX_STAMINA: float = 100.0
const CLIMB_SPEED: float = 5.8
const WALL_SLIDE_MAX_SPEED: float = 1.8
const WALL_SLIDE_GRIP_DAMP: float = 28.0
const WALL_SLIDE_GRAVITY: float = 4.2
const WALL_SLIDE_STICK_PULL: float = 1.8
const WALL_SLIDE_LATERAL_SPEED: float = 3.2
const WALL_SLIDE_CHECK_DIST: float = 0.78
const WALL_MAX_NORMAL_Y: float = 0.35
const WALL_JUMP_UP: float = 12.2
const WALL_JUMP_AWAY: float = 9.4
const WALL_JUMP_AWAY_SAME: float = 4.4
const WALL_REGRAB_COOLDOWN: float = 0.16
const WALL_JUMP_STEER_WINDOW: float = 0.14
const MANTLE_DURATION: float = 0.26
const WALL_JUMP_GRACE := 0.12
const MANTLE_EXTRA_REACH := 0.12
const WALL_CHECK_DIST: float = 1.08
const WALL_SLIDE_ENTRY_CATCH: float = 0.42
const WALL_REGRAB_MIN_FACING: float = 0.20
const WALL_REGRAB_EXTRA_DIST: float = 0.14
# 边角探测：脚踝/胸口双高度 × 0°/±29° 扇形射线，消除直角边漏探。
const PROBE_FAN_ANGLE: float = 0.50
const PROBE_ANKLE_HEIGHT: float = 0.35
const PROBE_CHEST_HEIGHT: float = 1.02
const EDGE_ASSIST_DIST: float = 0.95
const EDGE_ASSIST_MIN_RISE: float = 0.05
const EDGE_ASSIST_MAX_RISE: float = 0.95
const EDGE_ASSIST_HEADROOM: float = 1.72
const EDGE_ASSIST_DURATION: float = MANTLE_DURATION * 0.68
# 翻越先垂直抬升跨过台沿（前 55%），再水平跨入屋顶；胶囊擦到邻墙法线时沿上滑而不中断。
const MANTLE_PHASE_RISE: float = 0.55
const MANTLE_SLOP: float = 0.0001
const MANTLE_CLEARANCE := 0.08
const MANTLE_OVERRUN := 0.24  # 低帧率下给每步 0.36m 的限速留出追赶时间。

var body: CharacterBody3D = null
var stamina: float = MAX_STAMINA
var is_climbing: bool = false
var is_wall_sliding: bool = false
var is_mantling: bool = false
var is_edge_assist: bool = false
var wall_normal: Vector3 = Vector3.FORWARD
var wall_slide_speed: float = 0.0
var wall_jump_count: int = 0
var wall_grip_time: float = 0.0
var wall_jump_steer_timer: float = 0.0
var grab_cooldown: float = 0.0
var mantle_elapsed: float = 0.0
var mantle_duration: float = MANTLE_DURATION
var mantle_start: Vector3 = Vector3.ZERO
var mantle_target: Vector3 = Vector3.ZERO
var _mantle_support: StaticBody3D
var _wall_grace := 0.0
var _wall_contact := Vector3.ZERO
var _wall_jump_anim_timer: float = 0.0
var _step_sfx_timer: float = 0.0

func setup(target_body: CharacterBody3D) -> void:
	body = target_body
	stamina = MAX_STAMINA
	cancel_traversal(0.0)

# 宿主在受击、出招和闪避期间跳过 step_traversal。翻越中切动作也必须交还移动权。
func _physics_process(delta: float) -> void:
	if _interrupted():
		cancel_traversal(0.0)
	elif is_instance_valid(body) and body.get("state_name") in ["attack", "cast", "dodge", "victory"]:
		if is_climbing or is_wall_sliding or is_mantling or is_edge_assist or _wall_grace > 0.0:
			cancel_traversal(0.18)
		else:
			grab_cooldown = maxf(0.0, grab_cooldown - delta)
			wall_jump_steer_timer = maxf(0.0, wall_jump_steer_timer - delta)
			_wall_jump_anim_timer = 0.0

func _interrupted() -> bool:
	return is_instance_valid(body) and (body.get("is_dead") == true or ("hitstun_timer" in body and float(body.get("hitstun_timer")) > 0.0))

func is_wall_gripping() -> bool:
	return is_wall_sliding or is_climbing

func _end_wall_grip(cooldown: float = 0.0, grace: float = 0.0) -> void:
	var was_climbing: bool = is_climbing
	var was_sliding: bool = is_wall_sliding
	is_climbing = false
	is_wall_sliding = false
	wall_slide_speed = 0.0
	wall_grip_time = 0.0
	_wall_grace = grace
	if cooldown > 0.0:
		grab_cooldown = cooldown
	if was_climbing:
		climb_ended.emit()
	if was_sliding:
		wall_slide_ended.emit()

func cancel_traversal(cooldown: float = 0.24) -> void:
	is_mantling = false
	is_edge_assist = false
	wall_jump_steer_timer = 0.0
	mantle_elapsed = 0.0
	mantle_duration = MANTLE_DURATION
	mantle_start = Vector3.ZERO
	mantle_target = Vector3.ZERO
	_mantle_support = null
	_wall_contact = Vector3.ZERO
	_wall_jump_anim_timer = 0.0
	_step_sfx_timer = 0.0
	wall_normal = Vector3.FORWARD
	grab_cooldown = maxf(cooldown, 0.0) if is_finite(cooldown) else 0.0
	_end_wall_grip(0.0, 0.0)

func reset_for_new_round() -> void:
	cancel_traversal(0.0)
	wall_jump_count = 0
	stamina = MAX_STAMINA
	stamina_changed.emit(stamina, MAX_STAMINA)

func is_busy() -> bool:
	# 输入层在 step_traversal 前询问，避免同一次按键先消耗普通跳跃。
	if not is_instance_valid(body) or body.is_queued_for_deletion() or not body.is_inside_tree():
		return false
	return is_climbing or is_wall_sliding or is_mantling or is_edge_assist or _can_grace_jump(get_physics_process_delta_time())

func _can_grace_jump(dt: float) -> bool:
	return _wall_grace > 0.0 and _wall_grace + 0.000001 >= dt and not body.is_on_floor()

func get_recommended_anim() -> String:
	if is_mantling:
		return "Ledge_Mantle"
	if is_climbing or is_wall_sliding:
		return "Wall_Climb"
	if _wall_jump_anim_timer > 0.0:
		return "Wall_Jump"
	return ""

func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if not is_instance_valid(body) or not body.is_inside_tree() or not from.is_finite() or not to.is_finite():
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

func _is_climbable(collider: Object) -> bool:
	if not is_instance_valid(collider):
		return false
	var wall := collider as StaticBody3D
	return is_instance_valid(wall) and not wall.is_queued_for_deletion() \
		and wall.is_in_group("climbable") and not wall.is_in_group("destructible")

func _is_valid_climb_hit(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var n: Vector3 = hit.get("normal", Vector3.UP)
	if not n.is_finite() or n.length_squared() < 0.000001 or absf(n.normalized().y) >= WALL_MAX_NORMAL_Y:
		return false
	if not _is_climbable(hit.get("collider")):
		return false
	# 防止贴近圆形竞技场最外圈空气墙误触发攀附。
	if is_instance_valid(body) and hit.has("position"):
		var hp: Vector3 = hit["position"]
		var radius := float(body.call("_effective_arena_radius")) if body.has_method("_effective_arena_radius") else GameState.get_active_arena_radius()
		var limit := maxf(1.0, radius - 0.5)
		if is_finite(radius) and (hp.x * hp.x + hp.z * hp.z) > limit * limit:
			return false
	return true

func _can_land_at(top: Vector3) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or not top.is_finite():
		return false
	# 与宿主的场边钳制对齐，使用当前舞台实建半径，避免每帧被拉离目标。
	var radius := float(body.call("_effective_arena_radius")) if body.has_method("_effective_arena_radius") else GameState.get_active_arena_radius()
	var limit := maxf(1.0, radius - GameState.CHAR_FOOTPRINT * 0.5)
	if not is_finite(radius) or Vector2(top.x, top.z).length_squared() > limit * limit:
		return false
	# 中心射线可从两障碍之间穿过，落脚还需容得下整个角色胶囊。
	var landing := body.global_transform
	landing.origin = top + Vector3.UP * MANTLE_CLEARANCE
	return not body.test_move(landing, Vector3.ZERO, null, 0.001, true)

func _probe_ledge_top(normal: Vector3, wall_hit_pos: Vector3) -> Dictionary:
	return _probe_ledge_top_dir(normal, wall_hit_pos, Vector3.ZERO)

# 角落宽容台顶探测：优先沿墙面内法线取屋顶；在建筑 90° 尖角落空时依次改用
# 冲向方向与“内法线 + 冲向”的对角方向，保证从任意对角跳上建筑角都能找到有效落点。
func _probe_ledge_top_dir(normal: Vector3, wall_hit_pos: Vector3, probe_dir: Vector3) -> Dictionary:
	if not is_instance_valid(body) or not body.is_inside_tree() or not wall_hit_pos.is_finite():
		return {}
	var flat_n := Vector3(normal.x, 0.0, normal.z)
	if not flat_n.is_finite() or flat_n.length_squared() < 0.000001:
		return {}
	var into := (-flat_n).normalized()
	var head_from := body.global_position + Vector3(0, 1.98 + MANTLE_EXTRA_REACH, 0)
	var head_to := head_from + into * (WALL_CHECK_DIST + 0.35)
	if not _raycast(head_from, head_to).is_empty():
		return {}
	var offsets: Array[Vector3] = [into * 0.58]
	if probe_dir.is_finite() and probe_dir.length_squared() > 0.000001:
		var pd := probe_dir.normalized()
		offsets.append(pd * 0.65)
		var diag := into + pd
		if diag.length_squared() > 0.000001:
			offsets.append(diag.normalized() * 0.62)
	for offset in offsets:
		var over_x := wall_hit_pos.x + offset.x
		var over_z := wall_hit_pos.z + offset.z
		var top_from := Vector3(over_x, body.global_position.y + 2.45 + MANTLE_EXTRA_REACH, over_z)
		var top_to := Vector3(over_x, body.global_position.y + EDGE_ASSIST_MIN_RISE * 0.5, over_z)
		var top_hit := _raycast(top_from, top_to)
		if top_hit.is_empty() or not _is_climbable(top_hit.get("collider")):
			continue
		var tn: Vector3 = top_hit.get("normal", Vector3.ZERO)
		if not tn.is_finite() or tn.y < 0.72 or not _can_land_at(top_hit["position"]):
			continue
		return top_hit
	return {}

# 多高度 × 扇形墙面探测：脚踝/膝盖与胸口两个高度，各沿 probe_dir、±29° 三条射线。
func _probe_wall(probe_dir: Vector3, min_facing: float = 0.30) -> Dictionary:
	if not probe_dir.is_finite() or probe_dir.length_squared() < 0.000001:
		return {}
	var base := probe_dir.normalized()
	var best: Dictionary = {}
	var best_facing: float = -1.0
	for height in [PROBE_CHEST_HEIGHT, PROBE_ANKLE_HEIGHT]:
		for angle in [0.0, PROBE_FAN_ANGLE, -PROBE_FAN_ANGLE]:
			var dir := base.rotated(Vector3.UP, float(angle))
			var origin := body.global_position + Vector3(0, float(height), 0)
			var hit := _raycast(origin, origin + dir * WALL_CHECK_DIST)
			if not _is_valid_climb_hit(hit):
				continue
			var wn := (hit["normal"] as Vector3).normalized()
			var facing: float = base.dot(-wn)
			if facing < min_facing:
				continue
			# 同等命中优先胸口高度（更接近真实抓沿），其次优先正前方。
			var rank: float = facing + (0.30 if float(height) >= PROBE_CHEST_HEIGHT else 0.0) - absf(float(angle)) * 0.25
			if rank > best_facing:
				best_facing = rank
				best = hit
	return best

func step_traversal(wish_dir: Vector3, jump_just_pressed: bool, dt: float) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion() or _interrupted():
		cancel_traversal(0.0)
		return false
	if not is_finite(dt) or dt <= 0.0:
		return false
	if not wall_normal.is_finite() or Vector2(wall_normal.x, wall_normal.z).length_squared() < 0.000001:
		cancel_traversal(0.0)
		return false
	# 跑酷只使用水平意图，空闪的垂直速度不能把探针指向天花板或脚下。
	wish_dir = Vector3(wish_dir.x, 0, wish_dir.z).limit_length() if wish_dir.is_finite() else Vector3.ZERO
	grab_cooldown = maxf(0.0, grab_cooldown - dt)
	wall_jump_steer_timer = maxf(0.0, wall_jump_steer_timer - dt)
	_wall_jump_anim_timer = maxf(0.0, _wall_jump_anim_timer - dt)
	if body.is_on_floor():
		wall_jump_count = 0

	# 1) 正在翻越台沿（含短翻越 edge assist）
	if is_mantling:
		return _step_mantle(dt)

	# 2) 贴墙起跳 / 宽限期内蹬墙跳（可重复连跳攀登高建筑）
	if jump_just_pressed and (is_climbing or is_wall_sliding or _can_grace_jump(dt)):
		wall_jump_steer_timer = WALL_JUMP_STEER_WINDOW
		_wall_jump_anim_timer = 0.34
		wall_jump_count += 1
		wall_normal = Vector3(wall_normal.x, 0, wall_normal.z).normalized()
		var pushing_away_jump := wish_dir.length_squared() > 0.04 and wish_dir.dot(wall_normal) > 0.35
		var away_speed := WALL_JUMP_AWAY if pushing_away_jump else WALL_JUMP_AWAY_SAME
		var tangent := Vector3.UP.cross(wall_normal).normalized()
		var lateral_boost := Vector3.ZERO if pushing_away_jump else tangent * (wish_dir.dot(tangent) * 3.0)
		body.velocity = wall_normal * away_speed + lateral_boost + Vector3.UP * WALL_JUMP_UP
		if pushing_away_jump:
			body.rotation.y = atan2(-wall_normal.x, -wall_normal.z)
		if "takeoff_timer" in body:
			body.set("takeoff_timer", FighterController.TAKEOFF_TIME)
		refresh_air_charges(body, 1)
		AudioManager.play("whoosh_light", -2.0)
		_end_wall_grip(WALL_REGRAB_COOLDOWN, 0.0)
		wall_jumped.emit()
		_spawn_traversal_fx(true)
		return true

	_wall_grace = 0.0 if body.is_on_floor() else maxf(0.0, _wall_grace - dt)

	# 3) 正在抓墙缓降（Wall-Grip / Wall-Slide）
	if is_climbing or is_wall_sliding:
		if body.is_on_floor():
			wall_jump_count = 0
			_end_wall_grip(0.0, 0.0)
			return false
		if body.is_on_ceiling():
			cancel_traversal()
			return false
		var into := Vector3(-wall_normal.x, 0.0, -wall_normal.z).normalized()
		var check_from := body.global_position + Vector3(0, PROBE_CHEST_HEIGHT, 0)
		var check_len: float = WALL_CHECK_DIST + 0.35
		var hit := _raycast(check_from, check_from + into * check_len)
		if not _is_valid_climb_hit(hit):
			for ang in [PROBE_FAN_ANGLE, -PROBE_FAN_ANGLE]:
				var fan_hit := _raycast(check_from, check_from + into.rotated(Vector3.UP, float(ang)) * check_len)
				if _is_valid_climb_hit(fan_hit):
					hit = fan_hit
					break
		wall_grip_time += dt
		var pushing_away := wish_dir.length_squared() > 0.04 and wish_dir.dot(wall_normal) > 0.55
		var released_stick := wish_dir.length_squared() < 0.04 and wall_grip_time >= 0.08
		if hit.is_empty() or not _is_valid_climb_hit(hit) or pushing_away or released_stick or stamina <= 0.5:
			_end_wall_grip(0.12, WALL_JUMP_GRACE if stamina > 0.5 else 0.0)
			return false

		wall_normal = (hit["normal"] as Vector3).normalized()
		_wall_contact = hit["position"]
		var ledge := _probe_ledge_top_dir(wall_normal, hit["position"] as Vector3, wish_dir)
		if not ledge.is_empty():
			_begin_mantle(ledge["position"] as Vector3, ledge["collider"])
			climb_ended.emit()
			wall_slide_ended.emit()
			return true

		into = -Vector3(wall_normal.x, 0.0, wall_normal.z).normalized()
		var tangent := Vector3.UP.cross(wall_normal).normalized()
		var lateral := wish_dir.dot(tangent) * WALL_SLIDE_LATERAL_SPEED
		var vy := body.velocity.y
		if vy < -WALL_SLIDE_MAX_SPEED:
			vy = lerpf(vy, -WALL_SLIDE_MAX_SPEED, minf(1.0, dt * 11.0))
			vy = move_toward(vy, -WALL_SLIDE_MAX_SPEED, WALL_SLIDE_GRIP_DAMP * 0.65 * dt)
		else:
			vy = maxf(vy - WALL_SLIDE_GRAVITY * (2.1 if vy > 0.0 else 1.0) * dt, -WALL_SLIDE_MAX_SPEED)
		wall_slide_speed = maxf(0.0, -vy)
		body.velocity = tangent * lateral + into * WALL_SLIDE_STICK_PULL + Vector3.UP * vy
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-into.x, -into.z), minf(1.0, dt * 16.0))
		stamina = maxf(0.0, stamina - dt * 5.5)
		stamina_changed.emit(stamina, MAX_STAMINA)
		_step_sfx_timer -= dt
		if _step_sfx_timer <= 0.0:
			_step_sfx_timer = 0.36
			AudioManager.play("climb_step", -9.0)
		return true

	# 4) 未贴墙：回复体力并探测前方可攀爬墙面
	var regen := 36.0 if body.is_on_floor() else 14.0
	if stamina < MAX_STAMINA:
		stamina = minf(MAX_STAMINA, stamina + regen * dt)
		stamina_changed.emit(stamina, MAX_STAMINA)

	if grab_cooldown > 0.0 or stamina < 10.0 or wish_dir.length_squared() < 0.04:
		return false
	var probe_dir := wish_dir.normalized()
	var chaining: bool = wall_jump_count > 0
	var min_facing: float = WALL_REGRAB_MIN_FACING if chaining else 0.30
	var hit := _probe_wall(probe_dir, min_facing)
	if not _is_valid_climb_hit(hit) and chaining and wish_dir.dot(wall_normal) <= 0.35:
		var prev_into := Vector3(-wall_normal.x, 0.0, -wall_normal.z)
		if prev_into.length_squared() > 0.000001:
			hit = _probe_wall(prev_into.normalized(), WALL_REGRAB_MIN_FACING)
	if not _is_valid_climb_hit(hit):
		return false
	var wn := (hit["normal"] as Vector3).normalized()

	# 矮墙边缘直接触发抓边翻越（地面与空中均支持）
	var ledge := _probe_ledge_top_dir(wn, hit["position"] as Vector3, probe_dir)
	if not ledge.is_empty():
		wall_normal = wn
		_begin_mantle(ledge["position"] as Vector3, ledge["collider"])
		return true

	# 高墙抓握缓降仅在空中生效，避免地面步行撞墙误吸附
	if body.is_on_floor():
		return false
	var hit_pos := hit["position"] as Vector3
	if hit_pos.y < body.global_position.y + PROBE_CHEST_HEIGHT - MANTLE_SLOP:
		return false
	var flat_dx := hit_pos.x - body.global_position.x
	var flat_dz := hit_pos.z - body.global_position.z
	var slide_dist: float = WALL_SLIDE_CHECK_DIST + (WALL_REGRAB_EXTRA_DIST if chaining else 0.0)
	if flat_dx * flat_dx + flat_dz * flat_dz > slide_dist * slide_dist:
		return false
	wall_normal = wn
	_wall_contact = hit_pos
	is_climbing = true
	is_wall_sliding = true
	wall_grip_time = 0.0
	# 触墙首帧柔和卸去下坠冲量，再由贴墙阻尼平滑收束至 WALL_SLIDE_MAX_SPEED。
	var caught_vy: float = lerpf(body.velocity.y, -WALL_SLIDE_MAX_SPEED, WALL_SLIDE_ENTRY_CATCH) if body.velocity.y < -WALL_SLIDE_MAX_SPEED else lerpf(minf(body.velocity.y, 2.4), 0.0, 0.30)
	wall_slide_speed = maxf(0.0, -caught_vy)
	var into := -Vector3(wn.x, 0.0, wn.z).normalized()
	body.velocity = Vector3(into.x * WALL_SLIDE_STICK_PULL, caught_vy, into.z * WALL_SLIDE_STICK_PULL)
	_step_sfx_timer = 0.14
	AudioManager.play("climb_step", -7.0)
	climb_started.emit()
	wall_slide_started.emit()
	return true

# 统一启动翻越：默认时长 MANTLE_DURATION，边缘辅助登台用更短的 EDGE_ASSIST_DURATION。
func _begin_mantle(top_pos: Vector3, support: StaticBody3D, short_mantle: bool = false) -> void:
	_mantle_support = support
	is_climbing = false
	is_wall_sliding = false
	wall_slide_speed = 0.0
	wall_grip_time = 0.0
	wall_jump_steer_timer = 0.0
	_wall_grace = 0.0
	_step_sfx_timer = 0.0
	is_mantling = true
	is_edge_assist = short_mantle
	mantle_elapsed = 0.0
	mantle_duration = EDGE_ASSIST_DURATION if short_mantle else MANTLE_DURATION
	mantle_start = body.global_position
	mantle_target = top_pos + Vector3.UP * MANTLE_CLEARANCE
	body.velocity = Vector3.ZERO
	AudioManager.play("mantle", -1.5)
	mantle_started.emit()
	_spawn_traversal_fx(false)

# 翻越推进：前 55% 只做垂直抬升越过 mantle_target.y，之后才水平跨入屋顶。
# 只沿碰撞面滑动一次。中途受阻时仍累计时间，超时交还重力，不补传送。
func _step_mantle(dt: float) -> bool:
	# 舞台重建或台面撤销时立即归还重力，空中不能凭旧目标补跳、补闪。
	if not is_instance_valid(_mantle_support) or not _mantle_support.is_inside_tree() \
			or not _is_climbable(_mantle_support) or (_mantle_support.collision_layer & 1) == 0 \
			or not mantle_target.is_finite() or not mantle_start.is_finite():
		cancel_traversal()
		return false
	mantle_elapsed += dt
	var t := minf(1.0, mantle_elapsed / maxf(mantle_duration, 0.01))
	var rise_p := smoothstep(0.0, MANTLE_PHASE_RISE, t)
	var forward_p := smoothstep(MANTLE_PHASE_RISE, 1.0, t)
	var next_pos := mantle_start.lerp(mantle_target, forward_p)
	next_pos.y = lerpf(mantle_start.y, mantle_target.y, rise_p)
	body.velocity = Vector3.ZERO
	var motion := (next_pos - body.global_position).limit_length(0.36)
	var collision := body.move_and_collide(motion)
	if collision != null:
		var normal := collision.get_normal()
		if normal.y < -0.28:
			cancel_traversal()
			return false
		var slide := collision.get_remainder().slide(normal)
		if slide.dot(motion) > MANTLE_SLOP * MANTLE_SLOP:
			body.move_and_collide(slide)
	if t >= 1.0 and body.global_position.distance_squared_to(mantle_target) < 0.0009:
		_finish_mantle()
	elif mantle_elapsed >= mantle_duration + MANTLE_OVERRUN:
		cancel_traversal()
		return false
	return true

func _finish_mantle() -> void:
	var away := Vector3(-wall_normal.x, 0.0, -wall_normal.z)
	away = away.normalized() if away.length_squared() > 0.000001 else Vector3.FORWARD
	cancel_traversal(0.0)
	wall_jump_count = 0
	body.velocity = away * 3.5
	refresh_air_charges(body)

# 翻越、蹬墙和风柱共用同一次配额更新与 HUD 广播。
# jumps<2 表示蹬墙反跳只补 1 次；空闪配额由宿主 _on_air_charges_refreshed 自行回满。
static func refresh_air_charges(target: CharacterBody3D, jumps: int = 2) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion() or target.get("is_dead") == true:
		return
	if target.get("jumps_left") != null:
		target.set("jumps_left", clampi(jumps, 0, 2))
	if target.has_method("_on_air_charges_refreshed"):
		target.call("_on_air_charges_refreshed")
	elif target.has_method("_emit_air_charges"):
		target.call("_emit_air_charges")

# 边缘辅助登台：跳跃 / 空中 Shift 闪现撞上建筑上沿或 90° 边角时自动顺滑登台。
# 条件：空中或贴墙（含闪现撞墙），前方 0.95m 内命中墙面，屋顶仅高于脚底 0.05~0.95m，头顶净空 >= 1.72m。
func try_edge_assist(wish_dir: Vector3, dt: float) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion() or _interrupted():
		return false
	if grab_cooldown > 0.0 or is_mantling or is_climbing or is_edge_assist:
		return false
	if not is_finite(dt) or dt <= 0.0:
		return false
	if stamina < 10.0:
		return false
	if body.is_on_floor() or body.is_on_ceiling() or body.get("state_name") in ["attack", "cast", "victory"]:
		return false
	if not wish_dir.is_finite():
		return false
	wish_dir.y = 0.0
	if wish_dir.length_squared() < 0.04:
		return false
	var probe_dir := wish_dir.normalized()
	var feet := body.global_position
	var best: Dictionary = {}
	var best_rank: float = -INF
	# 胸口高于短翻越上限。贴脚探针覆盖 0.05m 到脚踝之间的台阶。
	for height in [PROBE_ANKLE_HEIGHT, EDGE_ASSIST_MIN_RISE * 0.5]:
		for angle in [0.0, PROBE_FAN_ANGLE, -PROBE_FAN_ANGLE]:
			var dir := probe_dir.rotated(Vector3.UP, float(angle))
			var origin := feet + Vector3(0, float(height), 0)
			var hit := _raycast(origin, origin + dir * EDGE_ASSIST_DIST)
			if not _is_valid_climb_hit(hit):
				continue
			var wn := (hit["normal"] as Vector3).normalized()
			var facing: float = probe_dir.dot(-wn)
			if facing < 0.35:
				continue
			var rank: float = facing - absf(float(angle)) * 0.25
			if rank <= best_rank:
				continue
			# 屋顶高度必须落在“脚尖刚好够到”的区间内，否则交给常规攀爬/翻越。
			var ledge := _probe_ledge_top_dir(wn, hit["position"] as Vector3, probe_dir)
			if ledge.is_empty():
				continue
			var lp: Vector3 = ledge["position"]
			var rise: float = lp.y - feet.y
			if rise < EDGE_ASSIST_MIN_RISE or rise > EDGE_ASSIST_MAX_RISE:
				continue
			# 头顶净空：以屋顶落点上方 1.72m 内无遮挡为准。
			var head_from := Vector3(lp.x, lp.y + 0.02, lp.z)
			var head_to := Vector3(lp.x, lp.y + EDGE_ASSIST_HEADROOM, lp.z)
			if not _raycast(head_from, head_to).is_empty():
				continue
			best_rank = rank
			best = {"ledge": lp, "normal": wn, "support": ledge["collider"]}
	if best.is_empty():
		return false
	wall_normal = best["normal"] as Vector3
	# 柔和退出宿主的闪避（若正处于 dodge），由宿主状态机在下一物理帧接手 "mantle" 状态。
	if body.get("state_name") != null and str(body.get("state_name")) == "dodge":
		body.set("state_name", "jump")
		if "state_timer" in body:
			body.set("state_timer", 0.0)
		if "dodge_elapsed" in body:
			body.set("dodge_elapsed", float(body.get("dodge_duration")) if body.get("dodge_duration") != null else 0.32)
	_begin_mantle(best["ledge"] as Vector3, best["support"], true)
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
