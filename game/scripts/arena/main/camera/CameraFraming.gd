extends RefCounted
## 镜头构图、换锁转向加减速、机臂圆弧跟随、巨型场地拉远与锁定准星。

const CameraCollision = preload("res://scripts/arena/main/camera/CameraCollision.gd")
const Motion = CameraCollision.Motion

const SWITCH_TIME := 0.65
const SWITCH_ACCEL := 55.0
const SWITCH_START := 1.5
const SWITCH_SPEED := 8.5
const SETTLE_SQ := CameraCollision.SETTLE_SQ


static func height_offset() -> float:
	match GameState.camera_height_level:
		0:
			return -0.85
		2:
			return 1.25
		_:
			return 0.0


static func distance_factor() -> float:
	match GameState.camera_distance_level:
		0:
			return 0.82
		2:
			return 1.26
		_:
			return 1.0


static func has_vertical_enemy(arena: ArenaMain, me: FighterController) -> bool:
	return enemy_height_span(arena, me) > 1.8


static func enemy_height_span(arena: ArenaMain, me: FighterController) -> float:
	var span := 0.0
	var height := me.global_position.y
	for foe: FighterController in arena.fighters:
		if not ArenaMain._live(foe) or foe == me or foe.is_dead:
			continue
		if GameState.are_allies(me.team_id, foe.team_id, GameState.match_format):
			continue
		var gap := absf(foe.global_position.y - height)
		if is_finite(gap):
			span = maxf(span, gap)
	return span


static func slew_yaw(motion: Motion, current: float, yaw: float, target_id: int,
		multiplayer_match: bool, delta: float, initial: bool) -> float:
	if not is_finite(current):
		current = 0.0
	if not is_finite(yaw):
		yaw = current
	delta = clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	var turn := wrapf(yaw - current, -PI, PI)
	var switching := multiplayer_match and target_id != 0 and motion.target_id != target_id
	motion.target_id = target_id
	if initial or target_id == 0:
		motion.slew_time = 0.0
		motion.slew_sign = 0.0
	elif switching:
		motion.slew_time = SWITCH_TIME
		motion.slew_sign = signf(turn)
	if initial:
		return yaw
	var step := (16.0 if target_id == 0 else 9.0) * delta
	if motion.slew_time > 0.0:
		# 只给换人加减速。正后方目标在 ±π 附近横移时保持已选择的转向。
		if absf(turn) > PI - 0.12 and turn * motion.slew_sign < 0.0:
			turn += motion.slew_sign * TAU
		# 在帧内积分加速段和匀速段，低帧率换锁也不会用帧末速度走完整帧。
		var speed := minf(SWITCH_SPEED, SWITCH_START + (SWITCH_TIME - motion.slew_time) * SWITCH_ACCEL)
		var ramp := minf(delta, (SWITCH_SPEED - speed) / SWITCH_ACCEL)
		var travel := (speed + 0.5 * SWITCH_ACCEL * ramp) * ramp + SWITCH_SPEED * (delta - ramp)
		step = minf(travel, absf(turn) * (1.0 - exp(-16.0 * delta)))
		motion.slew_time = maxf(0.0, motion.slew_time - delta) if absf(turn) > 0.01 else 0.0
	return wrapf(current + clampf(turn, -step, step), -PI, PI)


## 以相同的水平转角插值机臂和半径，快速转身时不沿弦切近角色。
static func _orbit_arm(current: Vector3, goal: Vector3, weight: float) -> Vector3:
	var start := Vector2(current.x, current.z)
	var end := Vector2(goal.x, goal.z)
	var radius := start.length()
	var next_radius := end.length()
	if radius < 0.5 or next_radius < 0.5 or start.distance_squared_to(end) < SETTLE_SQ:
		return current.lerp(goal, weight)
	var flat := start.rotated(start.angle_to(end) * weight) * (lerpf(radius, next_radius, weight) / radius)
	return Vector3(flat.x, lerpf(current.y, goal.y, weight), flat.y)


static func follow(arena: ArenaMain, motion: Motion, origin: Vector3, clear_pos: Vector3,
		desired_look: Vector3, tracking: bool, spectating: bool, delta: float) -> void:
	# 分开跟随角色平移和机臂旋转。空闪与跳台只带动一个平滑、有限的滞后量，落地不预冲。
	var previous := motion.follow_origin
	var lag := (previous - origin) * exp(-15.0 * delta)
	lag.y = clampf(lag.y, -0.85, 0.85)
	lag = lag.limit_length(1.2)
	if lag.length_squared() < SETTLE_SQ:
		lag = Vector3.ZERO
	motion.follow_origin = origin + lag
	var arm := arena.cam_current_pos - previous
	var goal := clear_pos - origin
	var rate := 5.5 if spectating else (7.5 if tracking else 14.0)
	var blocked := motion.arm_limit >= 0.0
	if blocked and goal.length_squared() < arm.length_squared():
		rate = 24.0
	var weight := 1.0 - exp(-rate * delta)
	var next := arm.lerp(goal, weight) if blocked or spectating else _orbit_arm(arm, goal, weight)
	arena.cam_current_pos = motion.follow_origin + next
	var look_weight := 1.0 - exp(-(9.5 if tracking else 14.0) * delta)
	arena.cam_current_look = motion.follow_origin + (arena.cam_current_look - previous).lerp(desired_look - origin, look_weight)
	if arena.cam_current_pos.distance_squared_to(clear_pos) < SETTLE_SQ:
		arena.cam_current_pos = clear_pos
	if arena.cam_current_look.distance_squared_to(desired_look) < SETTLE_SQ:
		arena.cam_current_look = desired_look


static func update_giant_framing(arena: ArenaMain, tracking: bool, arena_r: float,
		dist: float, initial: bool, delta: float) -> void:
	var far_t := 0.0
	if tracking and GameState.is_giant_radius(arena_r):
		far_t = smoothstep(16.0, 34.0, dist)
	if initial or not is_finite(arena._giant_cam_pull) or not is_finite(arena._giant_cam_lift):
		arena._giant_cam_pull = 2.8 * far_t
		arena._giant_cam_lift = 0.9 * far_t
		return
	var pull_w := 1.0 - exp(-3.5 * delta)
	arena._giant_cam_pull = lerpf(arena._giant_cam_pull, 2.8 * far_t, pull_w)
	arena._giant_cam_lift = lerpf(arena._giant_cam_lift, 0.9 * far_t, pull_w)


## 计算目标机位与焦点并直接写入 motion.desired_pos / motion.desired_look，零每帧堆分配。
static func compute_desired_pose(arena: ArenaMain, motion: Motion, anchor: FighterController,
		origin: Vector3, back: Vector3, offset: Vector3, flat_dist: float, dist: float,
		max_cam_r: float, tracking: bool, spectating: bool, finishing: bool,
		first_person: bool, over_shoulder: bool, height_off: float, dist_factor: float,
		initial: bool, delta: float) -> void:
	var desired_pos := origin
	var desired_look := origin + Vector3.UP * 1.35
	if not first_person and (tracking or spectating):
		var cam_dist := clampf(6.8 + dist * 0.16, 6.8, 12.2)
		var cam_h := clampf(3.3 + dist * 0.08, 3.3, 5.8)
		var shoulder := 1.15
		var weight := 0.50 if arena.is_clash_active() else 0.56
		if spectating:
			var span := flat_dist if tracking else 8.0
			cam_dist = clampf(8.6 + span * 0.14, 8.6, 13.6)
			cam_h = clampf(4.5 + span * 0.06 - arena.cam_user_pitch * 2.0, 3.8, 7.2)
			shoulder = 0.0
			weight = 0.35
		elif finishing:
			weight = 0.68 if anchor == arena._winner else 0.32
		else:
			cam_h = clampf(cam_h - (arena.cam_user_pitch + 0.22) * 2.8, 2.0, 7.6)
			var span := enemy_height_span(arena, anchor) if arena.fighters.size() > 2 else absf(offset.y)
			var vertical := smoothstep(1.35, 3.6, span)
			cam_dist += 1.2 * vertical
			cam_h += 0.55 * vertical
		if arena.is_domain_active():
			cam_dist += 2.2 if spectating else 2.6
			cam_h += 1.0 if spectating else 1.4
		cam_dist += arena._giant_cam_pull
		cam_h += arena._giant_cam_lift
		if not spectating and not finishing:
			if over_shoulder:
				cam_dist *= 0.72
				shoulder = 1.38
				cam_h -= 0.55
			cam_dist *= dist_factor
			cam_h += height_off
		desired_pos = origin + back * cam_dist + Vector3.UP.cross(back) * shoulder + Vector3.UP * cam_h
		# 超远距离不把焦点推到半个场地外，近身仍然按双方实际距离取景。
		desired_look -= back * minf(flat_dist * weight, cam_dist)
		desired_look.y += clampf(offset.y * weight, -2.5, 3.5)
	elif not first_person:
		# 自由第三人称球面轨道镜头：支持鼠标/触控 360° 水平旋转 + 上下俯仰，并沿镜头轴防穿墙。
		var pitch_clamped := clampf(arena.cam_user_pitch, -0.55, 0.36)
		var flat := Vector3(origin.x, 0.0, origin.z)
		var along := flat.dot(back)
		var wall_dist := sqrt(maxf(0.0, along * along + max_cam_r * max_cam_r - flat.length_squared())) - along
		var base_dist := clampf(wall_dist, 0.0, 8.6) * dist_factor
		var horiz_dist := base_dist * cos(pitch_clamped)
		var cam_h := clampf(3.5 - sin(pitch_clamped) * 5.0, 1.45, 7.6) + height_off
		var free_shoulder := 0.0
		if over_shoulder:
			horiz_dist *= 0.72
			cam_h -= 0.55
			free_shoulder = 1.38
		desired_pos = origin + back * horiz_dist + Vector3.UP.cross(back) * free_shoulder + Vector3.UP * cam_h
		desired_look = origin + Vector3.UP * (1.42 + sin(pitch_clamped) * 2.6) - back * 4.5
	else:
		# 只在硬锁时跟敌。按水平转角而非两目标的世界坐标插值，避免换人穿过眼点。
		desired_pos = origin + Vector3.UP * (1.56 + float(GameState.camera_height_level - 1) * 0.12) - back * 0.24
		var pitch := clampf(arena.cam_user_pitch + 0.22, -0.35, 0.55)
		if tracking:
			var aim_pitch := atan2(origin.y + offset.y + 1.35 - desired_pos.y, maxf(flat_dist - 0.24, 0.25))
			motion.lock_pitch = aim_pitch if initial else lerpf(motion.lock_pitch, aim_pitch, 1.0 - exp(-14.0 * delta))
			pitch += motion.lock_pitch
		else:
			motion.lock_pitch = 0.0
		pitch = clampf(pitch, -1.48, 1.48)
		desired_look = desired_pos + (Vector3.UP * sin(pitch) - back * cos(pitch)) * 8.0
	motion.desired_pos = desired_pos
	motion.desired_look = desired_look


static func add_reticle_mesh(parent: Node3D, mesh: Mesh, gold: StandardMaterial3D) -> MeshInstance3D:
	var part: MeshInstance3D = MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = gold
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part


static func create_lock_reticle(arena: ArenaMain) -> void:
	arena.lock_reticle = Node3D.new()
	arena.lock_reticle.hide()
	arena.add_child(arena.lock_reticle)
	var gold: StandardMaterial3D = StandardMaterial3D.new()
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold.albedo_color = ArenaMain.RETICLE_COLOR_HARD
	gold.no_depth_test = true
	gold.render_priority = 1
	arena._reticle_mat = gold

	# 四段圆环形成外菱形，内环的四枚刻度随环反向转动。
	var diamond: TorusMesh = TorusMesh.new()
	diamond.rings = 4
	diamond.ring_segments = 6
	diamond.inner_radius = 0.78
	diamond.outer_radius = 0.84
	arena._reticle_diamond = arena._add_reticle_mesh(arena.lock_reticle, diamond, gold)
	arena._reticle_diamond.rotation.x = PI * 0.5

	var ring: TorusMesh = TorusMesh.new()
	ring.rings = 48
	ring.ring_segments = 6
	ring.inner_radius = 0.37
	ring.outer_radius = 0.41
	arena._reticle_ring = arena._add_reticle_mesh(arena.lock_reticle, ring, gold)
	arena._reticle_ring.rotation.x = PI * 0.5
	var bar: BoxMesh = BoxMesh.new()
	bar.size = Vector3(0.12, 0.02, 0.055)
	for i: int in range(4):
		var tick: MeshInstance3D = arena._add_reticle_mesh(arena._reticle_ring, bar, gold)
		tick.rotation.y = i * PI * 0.5
		tick.position = tick.basis.x * 0.47


static func draw_reticle(arena: ArenaMain, reticle_target: FighterController,
		is_hard_reticle: bool, delta: float) -> void:
	var show := ArenaMain._live(reticle_target) and reticle_target.global_position.is_finite()
	if arena.lock_reticle.visible != show:
		arena.lock_reticle.visible = show
	if not show:
		return
	var center := reticle_target.global_position + Vector3(0, 1.15, 0)
	var distance := arena.camera.global_position.distance_to(center)
	var base_scale := clampf(distance * 0.05, 0.6, 2.5)
	var size := Vector3.ONE * (base_scale if is_hard_reticle else base_scale * 0.82)
	var pose := Transform3D(arena.camera.global_basis.scaled(size), center)
	if arena.lock_reticle.global_transform != pose:
		arena.lock_reticle.global_transform = pose
	var color := ArenaMain.RETICLE_COLOR_HARD if is_hard_reticle else ArenaMain.RETICLE_COLOR_SOFT
	if arena._reticle_mat != null and arena._reticle_mat.albedo_color != color:
		arena._reticle_mat.albedo_color = color
	if ArenaMain._live(arena._reticle_diamond):
		if arena._reticle_diamond.visible != is_hard_reticle:
			arena._reticle_diamond.visible = is_hard_reticle
		if is_hard_reticle and delta > 0.0:
			arena._reticle_diamond.rotate_z(delta * 0.45)
	if delta > 0.0 and ArenaMain._live(arena._reticle_ring):
		arena._reticle_ring.rotate_z(-delta * (0.75 if is_hard_reticle else 0.55))
