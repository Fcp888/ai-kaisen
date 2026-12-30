extends RefCounted
## 镜头输入、构图、避障和准星。机位与第一人称隐藏对象始终由 ArenaMain 持有。

const MOTION_KEY := &"_arena_camera_motion"
const FOV_IN := 6.0
const FOV_OUT := 2.0
const ARM_APPROACH := 0.55
const ARM_HOLD := 0.075
const ARM_RELEASE_RATE := 5.5
const COVER_DISTANCE := 3.0
const PIVOT_DROPS := [0.0, 0.35, 0.7, 1.0]
const SWITCH_TIME := 0.65
const SWITCH_ACCEL := 55.0
const SWITCH_START := 1.5
const SWITCH_SPEED := 8.5
const SETTLE_SQ := 0.000001

# 每台相机独立持有，不在静态表中保留角色、场景或物理空间。
class Motion:
	extends RefCounted
	var peak := 0.0
	var age := 0.0
	var frequency := 20.0
	var offset := 0.0
	var arm_limit := -1.0
	var target_id := 0
	var slew_time := 0.0
	var slew_sign := 0.0
	var first_person := false
	var lock_pitch := 0.0
	var hold_bearing := false
	var pivot_drop := 0.0
	var pivot_blocked := false
	var follow_origin := Vector3.ZERO
	var anchor_id := 0


static func _motion(camera: Camera3D) -> Motion:
	if not camera.has_meta(MOTION_KEY):
		camera.set_meta(MOTION_KEY, Motion.new())
	return camera.get_meta(MOTION_KEY) as Motion


## 临界阻尼弹簧从静止位移释放的解析解。低帧率、顿帧都不会过冲。
static func _spring(peak: float, age: float, frequency: float) -> float:
	if not is_finite(peak) or absf(peak) < 0.001:
		return 0.0
	var t := maxf(age * frequency, 0.0)
	if not is_finite(t) or t >= 16.0:
		return 0.0
	var value := peak * (1.0 + t) * exp(-t)
	return value if absf(value) >= 0.001 else 0.0


## 正值拉远、负值推近。短促位移可直接调用，原 trigger_fov_punch 仍保留命中优先级与 KO 停留。
static func trigger_fov_impulse(arena: ArenaMain, degrees: float = 1.8, frequency: float = 20.0) -> void:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera) or not is_finite(degrees):
		return
	var motion := _motion(arena.camera)
	var kick := clampf(degrees, -FOV_IN, FOV_OUT)
	var current := _spring(motion.peak, motion.age, motion.frequency)
	if (kick < 0.0 and kick <= current) or (kick > 0.0 and kick >= current and current >= 0.0):
		motion.peak = kick
		motion.age = 0.0
		motion.frequency = clampf(frequency, 10.0, 40.0) if is_finite(frequency) else 20.0
	advance_fov(arena, 0.0)


## 在 ArenaHitFeedback.update_fov 之后合成一次，不累加同一击，不写回其峰值和时间戳。
static func advance_fov(arena: ArenaMain, delta: float = 0.0) -> float:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera):
		return 60.0
	var motion := _motion(arena.camera)
	var base := clampf(arena.base_fov, 7.0, 177.0) if is_finite(arena.base_fov) else 60.0
	if not AudioManager.camera_shake_enabled:
		motion.peak = 0.0
		motion.offset = 0.0
	else:
		if motion.peak != 0.0 and is_finite(delta) and delta > 0.0:
			motion.age = minf(motion.age + delta, 2.0)
		var extra := _spring(motion.peak, motion.age, motion.frequency)
		if extra == 0.0:
			motion.peak = 0.0
		# 命中和挑飞快速释放，领域展开略慢；KO 的 release_at 在定格结束后才到达。
		var peak := clampf(arena._fov_peak, -FOV_IN, 0.0) if is_finite(arena._fov_peak) else 0.0
		var hit := 0.0
		if peak < 0.0:
			var age := maxf(0.0, float(Time.get_ticks_msec() - arena._fov_release_at) * 0.001)
			var rate := 13.0 if peak < -3.2 else (20.0 if peak <= -1.2 else 31.0)
			hit = _spring(peak, age, rate)
		if hit < -0.1 and extra > 0.0:
			# 命中打断冲刺，不能在命中结束后重新弹远。
			motion.peak = 0.0
			extra = 0.0
		var value := minf(extra, hit) if extra <= 0.0 else extra + hit
		var gain := 0.45 if motion.first_person else 1.0
		motion.offset = clampf(value, -FOV_IN, FOV_OUT) * gain
	var fov := base + motion.offset
	if arena.camera.fov != fov:
		arena.camera.fov = fov
	return arena.camera.fov


static func get_camera_feedback(arena: ArenaMain) -> Dictionary:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera):
		return {}
	var motion := _motion(arena.camera)
	return {"fov": arena.camera.fov, "offset": motion.offset, "arm_limit": motion.arm_limit,
			"hold": arena._camera_recovery, "first_person": motion.first_person, "slewing": motion.slew_time > 0.0}


static func get_camera_aim_direction(arena: ArenaMain, _from_pos: Vector3) -> Vector3:
	if not is_instance_valid(arena):
		return Vector3.FORWARD
	var yaw := arena._camera_yaw if is_finite(arena._camera_yaw) else 0.0
	var flat_fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	if ArenaMain._live(arena.camera):
		var cf := -arena.camera.global_basis.z
		cf.y = 0.0
		if is_finite(cf.length_squared()) and cf.length_squared() > 0.0001:
			flat_fwd = cf.normalized()
	# 中性俯角 (-0.22) 对应水平平射，向上抬视角可瞄准屋顶/空中目标，避免平射时子弹扎地。
	var rel_pitch := clampf(arena.cam_user_pitch + 0.22, -0.35, 0.55) if is_finite(arena.cam_user_pitch) else 0.0
	var dir := (flat_fwd * cos(rel_pitch) + Vector3.UP * sin(rel_pitch)).normalized()
	return dir if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.FORWARD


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


## 第一人称隐藏本地头模防挡镜头；切回第三人称 / 越肩、观战、KO / 胜利环绕或退场时务必恢复可见。
static func sync_first_person_model(arena: ArenaMain, me: FighterController, hide: bool) -> void:
	if hide and ArenaMain._live(me) and is_instance_valid(me.model_root):
		if arena._fp_hidden_fighter != null and arena._fp_hidden_fighter != me:
			if is_instance_valid(arena._fp_hidden_fighter) and is_instance_valid(arena._fp_hidden_fighter.model_root):
				arena._fp_hidden_fighter.model_root.visible = true
		if me.model_root.visible:
			me.model_root.visible = false
		if arena._fp_hidden_fighter != me:
			arena._fp_hidden_fighter = me
	elif arena._fp_hidden_fighter != null:
		if is_instance_valid(arena._fp_hidden_fighter) and is_instance_valid(arena._fp_hidden_fighter.model_root):
			arena._fp_hidden_fighter.model_root.visible = true
		arena._fp_hidden_fighter = null


static func apply_look_delta(arena: ArenaMain, rel: Vector2, yaw_sens: float, pitch_sens: float) -> void:
	if not rel.is_finite() or not is_finite(yaw_sens) or not is_finite(pitch_sens) \
			or not ArenaMain._live(arena) or arena._touch_settings_or_keybind_open():
		return
	var sens: float = GameState.camera_sensitivity
	var yaw_input := rel.x * yaw_sens * sens
	var pitch_input := rel.y * pitch_sens * sens * (-1.0 if GameState.camera_invert_y else 1.0)
	if not is_finite(yaw_input) or not is_finite(pitch_input):
		return
	var me: FighterController = arena.get_local_fighter()
	var locked_active: bool = ArenaMain._live(me) and me.is_soft_locked() and not arena._can_spectate_local(me)
	arena._cam_mouse_idle_time = 0.0
	if locked_active:
		arena.cam_user_yaw = clampf(arena.cam_user_yaw - yaw_input, -ArenaMain.LOCK_CAM_YAW_LIMIT, ArenaMain.LOCK_CAM_YAW_LIMIT)
		arena.cam_user_pitch = clampf(arena.cam_user_pitch - pitch_input, -0.48, 0.30)
	else:
		arena.cam_user_yaw = wrapf(arena.cam_user_yaw - yaw_input, -PI, PI)
		arena.cam_user_pitch = clampf(arena.cam_user_pitch - pitch_input, -0.55, 0.36)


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


static func has_vertical_enemy(arena: ArenaMain, me: FighterController) -> bool:
	return _enemy_height_span(arena, me) > 1.8


static func _enemy_height_span(arena: ArenaMain, me: FighterController) -> float:
	var span := 0.0
	var height := me.global_position.y
	for foe in arena.fighters:
		if not ArenaMain._live(foe) or foe == me or foe.is_dead:
			continue
		if GameState.are_allies(me.team_id, foe.team_id, GameState.match_format):
			continue
		var gap := absf(foe.global_position.y - height)
		if is_finite(gap):
			span = maxf(span, gap)
	return span


static func clear_path(arena: ArenaMain, pivot: Vector3, endpoint: Vector3) -> Vector3:
	if not ArenaMain._live(arena):
		return pivot if pivot.is_finite() else Vector3.UP * 1.5
	if not pivot.is_finite():
		return arena.cam_current_pos if arena.cam_current_pos.is_finite() else Vector3.UP * 1.5
	var arm := endpoint - pivot
	var length := arm.length()
	if not is_finite(length) or length < 0.001:
		return pivot
	var world: World3D = arena.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var probe := arena._camera_probe
	if space == null or probe == null or probe.shape == null:
		return endpoint
	# 球扫覆盖近裁剪面，斜擦墙角时不能只保护镜头中心。正撞保留原 0.45m 余量。
	var extra := ArenaMain.CAMERA_MARGIN - ArenaMain.CAMERA_SKIN
	var travel := length + extra
	# 复用 ArenaMain 初始化的球体、查询参数和排除列表。引擎返回的结果只在本次调用中使用。
	probe.transform = Transform3D(Basis.IDENTITY, pivot)
	probe.motion = arm * (travel / length)
	var cast := space.cast_motion(probe)
	if cast.size() != 2 or not is_finite(cast[0]):
		return pivot
	if cast[0] >= 1.0:
		return endpoint
	return pivot + arm * (maxf(0.0, travel * cast[0] - extra) / length)


static func _pivot_free(space: PhysicsDirectSpaceState3D, probe: PhysicsShapeQueryParameters3D,
		point: Vector3) -> bool:
	probe.transform = Transform3D(Basis.IDENTITY, point)
	return space.intersect_shape(probe, 1).is_empty()


static func _clear_pivot(arena: ArenaMain, pivot: Vector3, delta: float = 0.0) -> Vector3:
	# cast_motion 忽略起点已重叠的形状。檐下先降到胸口，离开时逐步升高，每个起点都验空。
	var motion := _motion(arena.camera)
	motion.pivot_blocked = false
	var world := arena.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var probe := arena._camera_probe
	if space == null or probe == null or probe.shape == null:
		return pivot
	probe.motion = Vector3.ZERO
	var next_drop := move_toward(motion.pivot_drop, 0.0, 2.5 * delta)
	var raised := pivot - Vector3.UP * next_drop
	if _pivot_free(space, probe, raised):
		motion.pivot_drop = next_drop
		return raised
	if motion.pivot_drop > next_drop:
		var previous := pivot - Vector3.UP * motion.pivot_drop
		if _pivot_free(space, probe, previous):
			return previous
	for drop: float in PIVOT_DROPS:
		if drop <= motion.pivot_drop:
			continue
		var candidate := pivot - Vector3.UP * drop
		if _pivot_free(space, probe, candidate):
			motion.pivot_drop = drop
			return candidate
	# 全部重叠时保留上一帧机位，下一帧从头重试，避免从几何体内扫到墙后。
	motion.pivot_drop = 0.0
	motion.pivot_blocked = true
	return pivot


## 限制的是相对角色的臂长。墙角短暂离开探针时保持距离，确认畅通后才缓慢伸长。
static func resolve_obstruction(arena: ArenaMain, pivot: Vector3, desired: Vector3,
		delta: float = 0.0, initial: bool = false, first_person: bool = false) -> Vector3:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera):
		return pivot if pivot.is_finite() else Vector3.UP * 1.5
	var motion := _motion(arena.camera)
	if initial or first_person or not is_finite(motion.arm_limit) or not is_finite(arena._camera_recovery):
		motion.arm_limit = -1.0
		arena._camera_recovery = 0.0
	var arm := desired - pivot
	var length := arm.length()
	if not is_finite(length):
		return clear_path(arena, pivot, pivot)
	if first_person or length < 0.001:
		return desired
	# 向前多探一段。接近墙面时用二次曲线衔接自由臂长与硬上限，始终落在安全侧。
	var probe_end := desired + arm * (ARM_APPROACH / length)
	var safe := clear_path(arena, pivot, probe_end)
	var blocked := safe != probe_end
	var under_cover := false
	if not blocked:
		if motion.arm_limit < 0.0:
			return desired
		safe = desired
	else:
		var gap := pivot.distance_to(safe) - length
		if gap > -ARM_APPROACH:
			var inset := ARM_APPROACH - gap
			safe = pivot.move_toward(desired, maxf(0.0, length - inset * inset / (4.0 * ARM_APPROACH)))
		# 斜向上撞到桥底时，在已通过的高度尝试平缓退后。仍要球扫，不能绕过立柱。
		if arm.y > 0.1 and pivot.distance_squared_to(safe) < COVER_DISTANCE * COVER_DISTANCE:
			var low := pivot + arm.limit_length(COVER_DISTANCE)
			low.y = safe.y
			var alternate := clear_path(arena, pivot, low)
			if pivot.distance_to(alternate) > pivot.distance_to(safe) + 0.05:
				safe = alternate
				under_cover = true
	var distance := pivot.distance_to(safe)
	if blocked and (motion.arm_limit < 0.0 or distance <= motion.arm_limit + 0.01):
		motion.arm_limit = distance if motion.arm_limit < 0.0 else minf(motion.arm_limit, distance)
		arena._camera_recovery = ARM_HOLD
	elif motion.arm_limit >= 0.0:
		var dt := clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
		var release_dt := maxf(0.0, dt - arena._camera_recovery)
		arena._camera_recovery = maxf(0.0, arena._camera_recovery - dt)
		if distance > motion.arm_limit:
			motion.arm_limit = lerpf(motion.arm_limit, distance, 1.0 - exp(-ARM_RELEASE_RATE * release_dt))
		if not blocked and distance <= motion.arm_limit + 0.01 and arena._camera_recovery <= 0.0:
			motion.arm_limit = -1.0
	if motion.arm_limit >= 0.0:
		safe = pivot.move_toward(safe, motion.arm_limit)
		# 紧贴柱子时沿安全侧抬高镜头，二次球扫防止退入桥面。
		var lift := 1.4 - pivot.distance_to(safe)
		if lift > 0.0 and not under_cover:
			var lifted := clear_path(arena, pivot, safe + Vector3.UP * lift)
			if pivot.distance_squared_to(lifted) > pivot.distance_squared_to(safe):
				safe = lifted
	return safe


static func bounds(pos: Vector3, max_radius: float) -> Vector3:
	var flat := Vector2(pos.x, pos.z).limit_length(max_radius)
	return Vector3(flat.x, maxf(pos.y, 1.35), flat.y)


static func place_camera(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	_place_checked(arena, pivot, shake, max_radius, Vector3.INF)


static func _place_checked(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float,
		checked: Vector3) -> void:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera) or not pivot.is_finite():
		return
	# 只有本帧、同一起点且终点完全相同时才能省略复扫。插值后的弦可能穿过墙角。
	var requested := arena._camera_bounds(arena.cam_current_pos, max_radius)
	var safe := requested if requested == checked else arena._clear_camera_path(pivot, requested)
	arena.cam_current_pos = safe
	if safe != requested:
		var motion := _motion(arena.camera)
		var limit := pivot.distance_to(safe)
		if motion.arm_limit < 0.0 or limit < motion.arm_limit:
			motion.arm_limit = limit
			arena._camera_recovery = ARM_HOLD
	# 震屏只移动渲染机位。擦过柱边时舍弃会大幅拉近镜头的偏移，不能污染跟随臂长。
	if shake.is_finite() and shake != Vector3.ZERO:
		var shaken := arena._clear_camera_path(pivot, arena._camera_bounds(safe + shake, max_radius))
		if shaken.distance_squared_to(safe) <= shake.length_squared() + SETTLE_SQ:
			safe = shaken
	_aim_camera(arena, safe, shake)


static func _aim_camera(arena: ArenaMain, safe: Vector3, shake: Vector3) -> void:
	if not safe.is_finite():
		return
	var view := arena.cam_current_look - safe
	if shake.is_finite():
		view += shake * 0.35
	var view_sq := view.length_squared()
	# 直接用相对向量建基，远处也不会因给世界坐标补极小量而丢掉水平分量。
	if not is_finite(view_sq) or view_sq < SETTLE_SQ or Vector2(view.x, view.z).length_squared() < view_sq * 0.0001:
		var yaw := arena._camera_yaw if is_finite(arena._camera_yaw) else 0.0
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		if not is_finite(view_sq) or view_sq < SETTLE_SQ:
			view = forward
		else:
			view = Vector3.UP * view.y + forward * (absf(view.y) * 0.015)
	var pose := Transform3D(Basis.looking_at(view, Vector3.UP), safe)
	if arena.camera.global_transform != pose:
		arena.camera.global_transform = pose


static func _slew_yaw(motion: Motion, current: float, yaw: float, target_id: int,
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


static func _follow(arena: ArenaMain, motion: Motion, origin: Vector3, clear_pos: Vector3,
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


static func update(arena: ArenaMain, delta: float, initial: bool) -> void:
	if not is_instance_valid(arena) or not arena._arena_live() or not ArenaMain._live(arena.camera) or not ArenaMain._live(arena.lock_reticle) \
			or not is_finite(delta) or delta < 0.0:
		return
	var me: FighterController = arena.get_local_fighter()
	if not ArenaMain._live(me):
		arena._sync_first_person_model(null, false)
		arena.lock_reticle.hide()
		return
	# ArenaMain._process 已在本帧更新观战信息。初始化和外部手动刷新仍需同步。
	if initial or delta == 0.0 or (arena._can_spectate_local(me) and not arena._is_spectate_target_alive()):
		arena._update_spectator_state()
	var spectating: bool = arena._can_spectate_local(me) and arena._is_spectate_target_alive() and arena._spectate_target != me
	var finishing: bool = arena.match_state == "ko" and ArenaMain._live(arena._winner) and ArenaMain._live(arena._ko_loser)
	var anchor: FighterController = arena._spectate_target if spectating else me
	# 多人局最后一击不一定发生在本地玩家身边。
	if finishing and anchor != arena._winner:
		anchor = arena._ko_loser
	var origin := anchor.global_position
	if not origin.is_finite():
		arena._sync_first_person_model(null, false)
		arena.lock_reticle.hide()
		return
	var foe: FighterController = anchor.opponent
	var real_delta := minf(delta / maxf(Engine.time_scale, 0.001), 0.25)
	if finishing:
		foe = arena._ko_loser if anchor == arena._winner else arena._winner
		delta = real_delta
	delta = minf(delta, 0.1)
	var locked: bool = not spectating and (me.is_soft_locked() or finishing)
	var has_target: bool = ArenaMain._live(foe) and foe.global_position.is_finite() and (finishing or (not foe.is_dead and foe.hp > 0.0))
	if not is_finite(arena.free_cam_yaw):
		arena.free_cam_yaw = 0.0
	if not is_finite(arena.cam_user_yaw):
		arena.cam_user_yaw = 0.0
	if not is_finite(arena.cam_user_pitch):
		arena.cam_user_pitch = -0.22
	if not is_finite(arena._cam_mouse_idle_time):
		arena._cam_mouse_idle_time = 0.0
	initial = initial or not arena.cam_current_pos.is_finite() or not arena.cam_current_look.is_finite() or not is_finite(arena._camera_yaw)
	if initial:
		arena.camera.set_meta(MOTION_KEY, Motion.new())
	var motion := _motion(arena.camera)
	var anchor_id := anchor.get_instance_id()
	if motion.anchor_id != anchor_id:
		motion.anchor_id = anchor_id
		motion.follow_origin = origin
		motion.pivot_drop = 0.0
		motion.arm_limit = -1.0
		arena._camera_recovery = 0.0
	_sync_lock_transition(arena, initial, locked)

	var arena_r: float = arena.get_arena_radius()
	var max_cam_r := arena_r + 1.8
	var tracking: bool = has_target and (locked or spectating)
	var offset := foe.global_position - origin if tracking else Vector3.ZERO
	if not is_finite(offset.length_squared()):
		offset = Vector3.ZERO
		tracking = false
		has_target = false
	var flat_dist := Vector2(offset.x, offset.z).length()
	var dist := maxf(offset.length(), 1.0)
	# 锁定时允许鼠标微调偏移，松手 1.6s 后平滑回中；自由视角则完全由鼠标/触控旋转控制。
	if locked and not spectating and not finishing:
		if not is_zero_approx(arena.cam_user_yaw):
			arena._cam_mouse_idle_time += delta
			if arena._cam_mouse_idle_time > ArenaMain.LOCK_CAM_RECENTER_DELAY:
				arena.cam_user_yaw = lerpf(arena.cam_user_yaw, 0.0, 1.0 - exp(-4.5 * delta))
				if absf(arena.cam_user_yaw) < 0.004:
					arena.cam_user_yaw = 0.0
	# 切到背后目标时让机位和视线沿同一个圆弧转动，重叠或垂直交错时保留上一个方位。
	var yaw := wrapf(arena.free_cam_yaw + arena.cam_user_yaw, -PI, PI)
	var target_id := foe.get_instance_id() if tracking else 0
	if tracking:
		yaw = arena._camera_yaw
		# 经过正上方时水平投影的微小抖动可能令方位翻转 180°，出入死区用不同阈值。
		var dead_zone := clampf(absf(offset.y) * 0.10, 0.25, 0.65)
		if motion.hold_bearing and target_id == motion.target_id:
			dead_zone += 0.15
		motion.hold_bearing = flat_dist <= dead_zone
		if not motion.hold_bearing:
			yaw = wrapf(atan2(-offset.x, -offset.z) + arena.cam_user_yaw, -PI, PI)
	elif locked:
		yaw = arena._camera_yaw
	arena._camera_yaw = _slew_yaw(motion, arena._camera_yaw, yaw, target_id, arena.fighters.size() > 2, delta, initial)
	var back := Vector3(sin(arena._camera_yaw), 0.0, cos(arena._camera_yaw))
	_update_giant_framing(arena, tracking, arena_r, dist, initial, delta)

	# 个性化镜头偏好：默认档位（第三人称 + 中高度 + 中距离）系数为 1.0 / 0.0，机位与改前完全一致。
	var view_mode: int = GameState.camera_view_mode
	var over_shoulder: bool = view_mode == GameState.CameraViewMode.OVER_SHOULDER
	var first_person: bool = view_mode == GameState.CameraViewMode.FIRST_PERSON and not spectating and not finishing
	motion.first_person = first_person
	if not initial and ArenaMain._live(arena.screen_fx):
		arena.screen_fx.sync_combat(arena, me, real_delta)
	advance_fov(arena, real_delta)
	var height_off: float = arena._camera_height_offset()
	var dist_factor: float = arena._camera_distance_factor()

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
			var span := _enemy_height_span(arena, anchor) if arena.fighters.size() > 2 else absf(offset.y)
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
	arena._sync_first_person_model(me, first_person)

	var pivot := origin + Vector3.UP * 1.5
	var shake_off := _shake_offset(arena, delta)
	if first_person:
		motion.follow_origin = origin
		motion.pivot_drop = 0.0
		arena.cam_current_pos = resolve_obstruction(arena, pivot, desired_pos, delta, initial, true)
		arena.cam_current_look = desired_look
		_aim_camera(arena, arena.cam_current_pos, shake_off.limit_length(0.12))
	else:
		motion.lock_pitch = 0.0
		pivot = _clear_pivot(arena, pivot, delta)
		if not motion.pivot_blocked:
			desired_pos = arena._camera_bounds(desired_pos, max_cam_r)
			var clear_pos := resolve_obstruction(arena, pivot, desired_pos, delta, initial)
			if initial:
				arena.cam_current_pos = clear_pos
				arena.cam_current_look = desired_look
			else:
				_follow(arena, motion, origin, clear_pos, desired_look, tracking, spectating, delta)
			_place_checked(arena, pivot, shake_off, max_cam_r, clear_pos)

	# 自由镜头实时扫描视野内最佳敌方目标，供技能/攻击自动锁定；硬锁时关闭软锁。
	var reticle_target: FighterController = null
	var is_hard_reticle := false
	if locked and has_target and not finishing:
		arena.soft_lock_target = null
		reticle_target = foe
		is_hard_reticle = true
	elif not locked and not spectating and not finishing:
		var prev_soft: FighterController = arena.soft_lock_target if (ArenaMain._live(arena.soft_lock_target)
				and not arena.soft_lock_target.is_dead and arena.soft_lock_target.hp > 0.0) else null
		arena.soft_lock_target = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST, null, prev_soft)
		if ArenaMain._live(arena.soft_lock_target):
			reticle_target = arena.soft_lock_target
	else:
		arena.soft_lock_target = null

	var hud_target_name := ""
	if locked and has_target and arena.fighters.size() > 2:
		hud_target_name = arena._fighter_short_name(foe)
	elif not locked and ArenaMain._live(arena.soft_lock_target):
		hud_target_name = arena._fighter_short_name(arena.soft_lock_target)
	if initial or locked != arena._was_locked or hud_target_name != arena._last_lock_hud_target:
		arena._last_lock_hud_target = hud_target_name
		if ArenaMain._live(arena.hud) and arena.hud.has_method("set_lock_mode"):
			arena.hud.set_lock_mode(locked, hud_target_name)
	arena._was_locked = locked

	_draw_reticle(arena, reticle_target, is_hard_reticle, delta)


## 3D 世界坐标 → 屏幕归一化 UV（钳制 [0.15, 0.85]）；相机无效或点在相机背后时回退屏幕中心。
static func world_to_screen_uv(arena: ArenaMain, world_pos: Vector3) -> Vector2:
	if not ArenaMain._live(arena):
		return Vector2(0.5, 0.5)
	var vp: Viewport = arena.get_viewport()
	if not world_pos.is_finite() or not ArenaMain._live(arena.camera) or vp == null:
		return Vector2(0.5, 0.5)
	if arena.camera.is_position_behind(world_pos):
		return Vector2(0.5, 0.5)
	var sz := vp.get_visible_rect().size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return Vector2(0.5, 0.5)
	var px := arena.camera.unproject_position(world_pos)
	if not px.is_finite():
		return Vector2(0.5, 0.5)
	return Vector2(clampf(px.x / sz.x, 0.15, 0.85), clampf(px.y / sz.y, 0.15, 0.85))


static func orbit_winner(arena: ArenaMain, delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not ArenaMain._live(arena) or not ArenaMain._live(arena.camera) \
			or not ArenaMain._live(arena._winner) or not arena._winner.global_position.is_finite():
		return
	var motion := _motion(arena.camera)
	motion.first_person = false
	arena._sync_first_person_model(null, false)
	advance_fov(arena, delta)
	delta = minf(delta, 0.1)
	if not is_finite(arena._orbit_angle):
		arena._orbit_angle = 0.0
	arena._orbit_angle = wrapf(arena._orbit_angle + deg_to_rad(22.0) * delta, -PI, PI)
	var focus := arena._winner.global_position + Vector3.UP * 1.3
	var pivot := _clear_pivot(arena, focus, delta)
	if motion.pivot_blocked:
		return
	var offset := Vector3(sin(arena._orbit_angle) * 3.8, 0.55, cos(arena._orbit_angle) * 3.8)
	var blend := 1.0 - exp(-3.5 * delta)
	var max_radius := arena.get_arena_radius() + 1.8
	var clear_pos := resolve_obstruction(arena, pivot, arena._camera_bounds(focus + offset, max_radius), delta)
	arena.cam_current_look = arena.cam_current_look.lerp(focus, blend) if arena.cam_current_look.is_finite() else focus
	arena.cam_current_pos = arena.cam_current_pos.lerp(clear_pos, blend) if arena.cam_current_pos.is_finite() else clear_pos
	_place_checked(arena, pivot, Vector3.ZERO, max_radius, clear_pos)


static func _sync_lock_transition(arena: ArenaMain, initial: bool, locked: bool) -> void:
	if initial:
		arena._camera_recovery = 0.0
		arena._camera_yaw = arena.free_cam_yaw
	if arena._was_locked and not locked:
		arena.free_cam_yaw = arena._camera_yaw
		arena.cam_user_yaw = 0.0
		arena._cam_mouse_idle_time = 0.0
	elif not arena._was_locked and locked:
		arena.cam_user_yaw = 0.0
		arena._cam_mouse_idle_time = 0.0
		arena.soft_lock_target = null


static func _update_giant_framing(arena: ArenaMain, tracking: bool, arena_r: float, dist: float, initial: bool, delta: float) -> void:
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


static func _shake_offset(arena: ArenaMain, delta: float) -> Vector3:
	var shake_off := Vector3.ZERO
	if not AudioManager.camera_shake_enabled:
		arena.shake_amount = 0.0
	elif arena.shake_amount > 0.0:
		arena._shake_time += delta * 15.0
		shake_off = Vector3(
			arena._shake_noise.get_noise_2d(arena._shake_time, 0.0),
			arena._shake_noise.get_noise_2d(arena._shake_time, 37.0),
			arena._shake_noise.get_noise_2d(arena._shake_time, 73.0)
		) * arena.shake_amount * arena.shake_amount
		arena.shake_amount = maxf(0.0, arena.shake_amount - delta * 2.2)

	if AudioManager.camera_shake_enabled:
		shake_off += arena._push * arena._punch_remaining()
	return shake_off if shake_off.is_finite() else Vector3.ZERO


static func _draw_reticle(arena: ArenaMain, reticle_target: FighterController, is_hard_reticle: bool, delta: float) -> void:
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
