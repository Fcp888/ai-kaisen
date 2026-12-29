extends RefCounted
## 镜头输入、构图、避障和准星。机位与第一人称隐藏对象始终由 ArenaMain 持有。


static func get_camera_aim_direction(arena: ArenaMain, _from_pos: Vector3) -> Vector3:
	var flat_fwd := Vector3(-sin(arena._camera_yaw), 0.0, -cos(arena._camera_yaw))
	if ArenaMain._live(arena.camera) and arena.camera.is_inside_tree() and arena.camera.global_transform.is_finite():
		var cf := -arena.camera.global_transform.basis.z
		cf.y = 0.0
		if cf.length_squared() > 0.0001:
			flat_fwd = cf.normalized()
	if flat_fwd.length_squared() < 0.0001:
		flat_fwd = Vector3.FORWARD
	else:
		flat_fwd = flat_fwd.normalized()
	# 中性俯角 (-0.22) 对应水平平射，向上抬视角可瞄准屋顶/空中目标，避免平射时子弹扎地。
	var rel_pitch := clampf(arena.cam_user_pitch + 0.22, -0.35, 0.55)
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
		me.model_root.visible = false
		arena._fp_hidden_fighter = me
	elif arena._fp_hidden_fighter != null:
		if is_instance_valid(arena._fp_hidden_fighter) and is_instance_valid(arena._fp_hidden_fighter.model_root):
			arena._fp_hidden_fighter.model_root.visible = true
		arena._fp_hidden_fighter = null


static func apply_look_delta(arena: ArenaMain, rel: Vector2, yaw_sens: float, pitch_sens: float) -> void:
	if not rel.is_finite() or arena._touch_settings_or_keybind_open():
		return
	var me: FighterController = arena.get_local_fighter()
	var locked_active: bool = ArenaMain._live(me) and me.is_soft_locked() and not arena._can_spectate_local(me)
	arena._cam_mouse_idle_time = 0.0
	var sens: float = GameState.camera_sensitivity
	var pitch_input := rel.y * (-1.0 if GameState.camera_invert_y else 1.0)
	if locked_active:
		arena.cam_user_yaw = clampf(arena.cam_user_yaw - rel.x * yaw_sens * sens, -ArenaMain.LOCK_CAM_YAW_LIMIT, ArenaMain.LOCK_CAM_YAW_LIMIT)
		arena.cam_user_pitch = clampf(arena.cam_user_pitch - pitch_input * pitch_sens * sens, -0.48, 0.30)
	else:
		arena.cam_user_yaw = wrapf(arena.cam_user_yaw - rel.x * yaw_sens * sens, -PI, PI)
		arena.cam_user_pitch = clampf(arena.cam_user_pitch - pitch_input * pitch_sens * sens, -0.55, 0.36)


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
	for foe in arena.fighters:
		if not ArenaMain._live(foe) or foe == me or foe.is_dead:
			continue
		if GameState.are_allies(me.team_id, foe.team_id, GameState.match_format):
			continue
		if absf(foe.global_position.y - me.global_position.y) > 1.8:
			return true
	return false


static func clear_path(arena: ArenaMain, pivot: Vector3, endpoint: Vector3) -> Vector3:
	if not pivot.is_finite():
		return arena.cam_current_pos if arena.cam_current_pos.is_finite() else Vector3.UP * 1.5
	if not endpoint.is_finite() or pivot.distance_squared_to(endpoint) < 0.000001:
		return pivot
	var world: World3D = arena.get_world_3d()
	if world == null or world.direct_space_state == null:
		return endpoint
	# 球扫覆盖近裁剪面，斜擦墙角时不能只保护镜头中心。正撞保留原 0.45m 余量。
	var extra := ArenaMain.CAMERA_MARGIN - ArenaMain.CAMERA_SKIN
	var arm := endpoint - pivot
	arena._camera_probe.transform = Transform3D(Basis.IDENTITY, pivot)
	arena._camera_probe.motion = arm + arm.normalized() * extra
	var cast := world.direct_space_state.cast_motion(arena._camera_probe)
	if cast.size() != 2 or cast[0] >= 1.0:
		return endpoint
	return pivot.move_toward(endpoint, maxf(0.0, arena._camera_probe.motion.length() * cast[0] - extra))


static func bounds(pos: Vector3, max_radius: float) -> Vector3:
	var flat := Vector2(pos.x, pos.z).limit_length(max_radius)
	return Vector3(flat.x, maxf(pos.y, 1.35), flat.y)


static func place_camera(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	# 插值、震屏与胜利环绕都走最终硬限位，受阻后从实际机位逐步拉回。
	var requested: Vector3 = arena._camera_bounds(arena.cam_current_pos + shake, max_radius)
	var safe: Vector3 = arena._clear_camera_path(pivot, requested)
	if not safe.is_equal_approx(requested):
		arena.cam_current_pos = safe
		arena._camera_recovery = 0.45
	arena.camera.global_position = safe
	var target := arena.cam_current_look + shake * 0.35
	var view := target - safe
	if not view.is_finite() or view.length_squared() < 0.000001:
		return
	# 俯视正下方时保持原来的水平朝向，避免 look_at 的前向与上轴共线。
	if Vector2(view.x, view.z).length_squared() < 0.0001:
		target = safe + Vector3.UP * view.y + Vector3.FORWARD.rotated(Vector3.UP, arena._camera_yaw) * 0.01
	arena.camera.look_at(target, Vector3.UP)


static func update(arena: ArenaMain, delta: float, initial: bool) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.camera) or not ArenaMain._live(arena.lock_reticle) \
			or not is_finite(delta) or delta < 0.0:
		return
	var me: FighterController = arena.get_local_fighter()
	if not ArenaMain._live(me):
		arena._sync_first_person_model(null, false)
		arena.lock_reticle.hide()
		return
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
	if finishing:
		foe = arena._ko_loser if anchor == arena._winner else arena._winner
		delta /= maxf(Engine.time_scale, 0.001)
	delta = minf(delta, 0.1)
	var locked: bool = not spectating and (me.is_soft_locked() or finishing)
	var has_target: bool = ArenaMain._live(foe) and foe.global_position.is_finite() and (finishing or (not foe.is_dead and foe.hp > 0.0))
	initial = initial or not arena.cam_current_pos.is_finite() or not arena.cam_current_look.is_finite()
	_sync_lock_transition(arena, initial, locked)

	var arena_r: float = arena.get_arena_radius()
	var max_cam_r := arena_r + 1.8
	var tracking: bool = has_target and (locked or spectating)
	var offset := foe.global_position - origin if tracking else Vector3.ZERO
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
	if tracking:
		yaw = arena._camera_yaw
		if flat_dist > 0.25:
			yaw = wrapf(atan2(-offset.x, -offset.z) + arena.cam_user_yaw, -PI, PI)
	elif locked:
		yaw = arena._camera_yaw
	var turn := wrapf(yaw - arena._camera_yaw, -PI, PI)
	var turn_rate := 16.0 if not tracking else 9.0
	arena._camera_yaw = yaw if initial else wrapf(arena._camera_yaw + clampf(turn, -turn_rate * delta, turn_rate * delta), -PI, PI)
	var back := Vector3(sin(arena._camera_yaw), 0.0, cos(arena._camera_yaw))
	_update_giant_framing(arena, tracking, arena_r, dist, initial, delta)

	# 个性化镜头偏好：默认档位（第三人称 + 中高度 + 中距离）系数为 1.0 / 0.0，机位与改前完全一致。
	var view_mode: int = GameState.camera_view_mode
	var over_shoulder: bool = view_mode == GameState.CameraViewMode.OVER_SHOULDER
	var first_person: bool = view_mode == GameState.CameraViewMode.FIRST_PERSON and not spectating and not finishing
	var height_off: float = arena._camera_height_offset()
	var dist_factor: float = arena._camera_distance_factor()

	var desired_pos: Vector3
	var desired_look := origin + Vector3.UP * 1.35
	if tracking or spectating:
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
			if arena.fighters.size() > 2 and arena._has_vertical_enemy(anchor):
				cam_dist += 1.2
				cam_h += 0.55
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
	else:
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

	if first_person:
		# 眼部机位：高度档仅做 ±0.12m 微调；朝向锁敌目标或镜头前方。
		desired_pos = origin + Vector3.UP * (1.56 + float(GameState.camera_height_level - 1) * 0.12) - back * 0.24
		if has_target:
			desired_look = foe.global_position + Vector3.UP * 1.35
		else:
			desired_look = origin + Vector3.UP * 1.5 - back * 8.0
	arena._sync_first_person_model(me, first_person)

	var pivot := origin + Vector3.UP * 1.5
	desired_pos = arena._camera_bounds(desired_pos, max_cam_r)
	var clear_pos: Vector3 = arena._clear_camera_path(pivot, desired_pos)
	var rate := 5.5 if spectating else (14.0 if not tracking else 7.5)
	if not clear_pos.is_equal_approx(desired_pos):
		# 背贴墙时从肩膀向上找空间，避免镜头退到头模内。
		var lift := 1.4 - pivot.distance_to(clear_pos)
		if lift > 0.0:
			clear_pos = arena._clear_camera_path(pivot, clear_pos + Vector3.UP * lift)
		arena._camera_recovery = 0.45
		rate = 24.0 if pivot.distance_squared_to(clear_pos) < pivot.distance_squared_to(arena.cam_current_pos) else 4.5
	elif arena._camera_recovery > 0.0:
		arena._camera_recovery = maxf(0.0, arena._camera_recovery - delta)
		rate = 4.5
	arena.cam_current_pos = clear_pos if initial else arena.cam_current_pos.lerp(clear_pos, 1.0 - exp(-rate * delta))
	var look_rate := 9.5 if locked and has_target else 14.0
	arena.cam_current_look = desired_look if initial else arena.cam_current_look.lerp(desired_look, 1.0 - exp(-look_rate * delta))

	var shake_off := _shake_offset(arena, delta)
	arena._place_camera(pivot, shake_off, max_cam_r)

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
	if not is_finite(delta) or delta <= 0.0 or not ArenaMain._live(arena._winner) or not arena._winner.global_position.is_finite():
		return
	arena._orbit_angle = wrapf(arena._orbit_angle + deg_to_rad(22.0) * delta, -PI, PI)
	var focus := arena._winner.global_position + Vector3.UP * 1.3
	var offset := Vector3(sin(arena._orbit_angle) * 3.8, 0.55, cos(arena._orbit_angle) * 3.8)
	var blend := 1.0 - exp(-3.5 * delta)
	arena.cam_current_look = arena.cam_current_look.lerp(focus, blend)
	arena.cam_current_pos = arena.cam_current_pos.lerp(focus + offset, blend)
	arena._place_camera(focus, Vector3.ZERO, arena.get_arena_radius() + 1.8)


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
		far_t = clampf((dist - 16.0) / 18.0, 0.0, 1.0)
	var pull_w := 1.0 if initial else 1.0 - exp(-3.5 * delta)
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
	return shake_off


static func _draw_reticle(arena: ArenaMain, reticle_target: FighterController, is_hard_reticle: bool, delta: float) -> void:
	arena.lock_reticle.visible = ArenaMain._live(reticle_target)
	if arena.lock_reticle.visible:
		arena.lock_reticle.global_position = reticle_target.global_position + Vector3(0, 1.15, 0)
		arena.lock_reticle.global_basis = arena.camera.global_basis
		var distance: float = arena.camera.global_position.distance_to(arena.lock_reticle.global_position)
		var base_scale := clampf(distance * 0.05, 0.6, 2.5)
		arena.lock_reticle.scale = Vector3.ONE * (base_scale if is_hard_reticle else base_scale * 0.82)
		if arena._reticle_mat != null:
			arena._reticle_mat.albedo_color = ArenaMain.RETICLE_COLOR_HARD if is_hard_reticle else ArenaMain.RETICLE_COLOR_SOFT
		if ArenaMain._live(arena._reticle_diamond):
			arena._reticle_diamond.visible = is_hard_reticle
			if is_hard_reticle:
				arena._reticle_diamond.rotate_z(delta * 0.45)
		if ArenaMain._live(arena._reticle_ring):
			arena._reticle_ring.rotate_z(-delta * (0.75 if is_hard_reticle else 0.55))
