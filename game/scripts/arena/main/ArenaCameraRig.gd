extends RefCounted
## 镜头输入、FOV 弹簧、模式协调与对外入口。避障与构图分别委托给 camera/ 下子模块。
## 机位与第一人称隐藏对象始终由 ArenaMain 持有。

const CameraCollision = preload("res://scripts/arena/main/camera/CameraCollision.gd")
const CameraFraming = preload("res://scripts/arena/main/camera/CameraFraming.gd")

const Motion = CameraCollision.Motion
const MOTION_KEY := CameraCollision.MOTION_KEY
const FOV_IN := 6.0
const FOV_OUT := 2.0
const ARM_HOLD := CameraCollision.ARM_HOLD


static func _motion(camera: Camera3D) -> Motion:
	return CameraCollision.motion_for(camera)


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
	return CameraFraming.height_offset()


static func distance_factor() -> float:
	return CameraFraming.distance_factor()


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
	return CameraFraming.add_reticle_mesh(parent, mesh, gold)


static func create_lock_reticle(arena: ArenaMain) -> void:
	CameraFraming.create_lock_reticle(arena)


static func has_vertical_enemy(arena: ArenaMain, me: FighterController) -> bool:
	return CameraFraming.has_vertical_enemy(arena, me)


static func clear_path(arena: ArenaMain, pivot: Vector3, endpoint: Vector3) -> Vector3:
	return CameraCollision.clear_path(arena, pivot, endpoint)


static func resolve_obstruction(arena: ArenaMain, pivot: Vector3, desired: Vector3,
		delta: float = 0.0, initial: bool = false, first_person: bool = false) -> Vector3:
	return CameraCollision.resolve_obstruction(arena, pivot, desired, delta, initial, first_person)


static func bounds(pos: Vector3, max_radius: float) -> Vector3:
	return CameraCollision.bounds(pos, max_radius)


static func place_camera(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	CameraCollision.place_camera(arena, pivot, shake, max_radius)


static func _slew_yaw(motion: Motion, current: float, yaw: float, target_id: int,
		multiplayer_match: bool, delta: float, initial: bool) -> float:
	return CameraFraming.slew_yaw(motion, current, yaw, target_id, multiplayer_match, delta, initial)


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
	arena._camera_yaw = CameraFraming.slew_yaw(motion, arena._camera_yaw, yaw, target_id, arena.fighters.size() > 2, delta, initial)
	var back := Vector3(sin(arena._camera_yaw), 0.0, cos(arena._camera_yaw))
	CameraFraming.update_giant_framing(arena, tracking, arena_r, dist, initial, delta)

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

	CameraFraming.compute_desired_pose(arena, motion, anchor, origin, back, offset, flat_dist, dist,
			max_cam_r, tracking, spectating, finishing, first_person, over_shoulder, height_off, dist_factor, initial, delta)
	var desired_pos := motion.desired_pos
	var desired_look := motion.desired_look
	arena._sync_first_person_model(me, first_person)

	var pivot := origin + Vector3.UP * 1.5
	var shake_off := CameraCollision.shake_offset(arena, delta)
	if first_person:
		motion.follow_origin = origin
		motion.pivot_drop = 0.0
		arena.cam_current_pos = CameraCollision.resolve_obstruction(arena, pivot, desired_pos, delta, initial, true)
		arena.cam_current_look = desired_look
		CameraCollision.aim_camera(arena, arena.cam_current_pos, shake_off.limit_length(0.12))
	else:
		motion.lock_pitch = 0.0
		pivot = CameraCollision.clear_pivot(arena, pivot, delta)
		if not motion.pivot_blocked:
			desired_pos = arena._camera_bounds(desired_pos, max_cam_r)
			var clear_pos := CameraCollision.resolve_obstruction(arena, pivot, desired_pos, delta, initial)
			if initial:
				arena.cam_current_pos = clear_pos
				arena.cam_current_look = desired_look
			else:
				CameraFraming.follow(arena, motion, origin, clear_pos, desired_look, tracking, spectating, delta)
			CameraCollision.place_checked(arena, pivot, shake_off, max_cam_r, clear_pos)

	_sync_reticle_and_hud(arena, me, foe, locked, has_target, spectating, finishing, initial, delta)


static func _sync_reticle_and_hud(arena: ArenaMain, me: FighterController, foe: FighterController,
		locked: bool, has_target: bool, spectating: bool, finishing: bool, initial: bool, delta: float) -> void:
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

	CameraFraming.draw_reticle(arena, reticle_target, is_hard_reticle, delta)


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
	var pivot := CameraCollision.clear_pivot(arena, focus, delta)
	if motion.pivot_blocked:
		return
	var offset := Vector3(sin(arena._orbit_angle) * 3.8, 0.55, cos(arena._orbit_angle) * 3.8)
	var blend := 1.0 - exp(-3.5 * delta)
	var max_radius := arena.get_arena_radius() + 1.8
	var clear_pos := CameraCollision.resolve_obstruction(arena, pivot, arena._camera_bounds(focus + offset, max_radius), delta)
	arena.cam_current_look = arena.cam_current_look.lerp(focus, blend) if arena.cam_current_look.is_finite() else focus
	arena.cam_current_pos = arena.cam_current_pos.lerp(clear_pos, blend) if arena.cam_current_pos.is_finite() else clear_pos
	CameraCollision.place_checked(arena, pivot, Vector3.ZERO, max_radius, clear_pos)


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
