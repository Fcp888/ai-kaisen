extends RefCounted
## 玩家选敌与镜头辅助。手动切换围绕角色排序，软锁用当前实际机位；观战有独立候选集。

const Sight = preload("res://scripts/combat/ObstacleSight.gd")
const CYCLE_ORDER := &"_target_cycle_order"
const SWITCH_AT := &"_reticle_switch_at"
const PULSE_MS := 210.0


static func _alive(f: Variant) -> bool:
	return ArenaMain._live(f) and not f.is_dead and f.hp > 0.0 and f.global_position.is_finite()


static func _enemy(me: FighterController, cand: Variant) -> bool:
	return _alive(cand) and cand != me and not GameState.are_allies(me.team_id, cand.team_id, GameState.match_format)


static func pick_initial_enemy(arena: ArenaMain, me: FighterController) -> FighterController:
	var best: FighterController = null
	var best_d := INF
	for cand in living_enemies(arena, me):
		var d := me.global_position.distance_squared_to(cand.global_position)
		if d < best_d or (d == best_d and best != null and cand.fighter_slot < best.fighter_slot):
			best_d = d
			best = cand
	return best


static func living_enemies(arena: ArenaMain, me: FighterController) -> Array[FighterController]:
	var enemies: Array[FighterController] = []
	if not _alive(me):
		return enemies
	for cand in arena.fighters:
		if _enemy(me, cand) and not enemies.has(cand):
			enemies.append(cand)
	return enemies


static func sorted_living_enemies(arena: ArenaMain, me: FighterController) -> Array[FighterController]:
	var enemies := living_enemies(arena, me)
	if enemies.size() <= 1:
		return enemies
	var origin := me.global_position
	# 从世界 -Z 顺时针，角度量化后严格比较，避免近似相等破坏排序传递性。
	enemies.sort_custom(func(a: FighterController, b: FighterController) -> bool:
		var da := a.global_position - origin
		var db := b.global_position - origin
		var aa := posmod(roundi(atan2(da.x, -da.z) * 100000.0), roundi(TAU * 100000.0))
		var ab := posmod(roundi(atan2(db.x, -db.z) * 100000.0), roundi(TAU * 100000.0))
		if aa != ab:
			return aa < ab
		if da.length_squared() != db.length_squared():
			return da.length_squared() < db.length_squared()
		return a.fighter_slot < b.fighter_slot)
	return enemies


static func _next_enemy(arena: ArenaMain, me: FighterController, enemies: Array[FighterController],
		step: int) -> FighterController:
	# 一串快速按键内保留起始顺序，敌人横穿也不会在两人之间往返。只存 ID，名单变化立即重排。
	var now := Time.get_ticks_msec()
	var ring: Dictionary = arena.get_meta(CYCLE_ORDER, {})
	var ids: PackedInt64Array = ring.get("ids", PackedInt64Array())
	var reuse := ids.size() == enemies.size() and now - int(ring.get("at", 0)) <= ArenaMain.DOUBLE_TAB_SWITCH_MSEC
	if reuse:
		for foe in enemies:
			if not ids.has(foe.get_instance_id()):
				reuse = false
				break
	if not reuse:
		ids = PackedInt64Array()
		for foe in enemies:
			ids.append(foe.get_instance_id())
	arena.set_meta(CYCLE_ORDER, {"ids": ids, "at": now})
	var current := ids.find(me.opponent.get_instance_id()) if _alive(me.opponent) else -1
	if current >= 0:
		var next_id := ids[posmod(current + (1 if step >= 0 else -1), ids.size())]
		for foe in enemies:
			if foe.get_instance_id() == next_id:
				return foe
	var centered := arena.find_camera_target(me, 65.0, 100.0)
	return centered if centered != null else enemies[0]


static func find_camera_target(arena: ArenaMain, me: FighterController,
		max_angle_deg: float, max_dist: float,
		exclude: FighterController, sticky_target: FighterController) -> FighterController:
	if not _alive(me) or not is_finite(max_angle_deg) or not is_finite(max_dist) or max_dist <= 0.0:
		return null
	var yaw: float = arena._camera_yaw if is_finite(arena._camera_yaw) else 0.0
	var cam_fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var cam_pos := me.global_position - cam_fwd * 8.0 + Vector3.UP * 4.0
	var use_camera := ArenaMain._live(arena.camera) and arena.camera.global_transform.is_finite() \
			and arena.camera.global_basis.z.length_squared() > 0.0001
	if use_camera:
		cam_pos = arena.camera.global_position
		cam_fwd = -arena.camera.global_basis.z.normalized()
	var soft := max_angle_deg <= ArenaMain.SOFT_LOCK_CONE_DEG
	var world: World3D = arena.get_world_3d()
	var my_chest := me.global_position + Vector3.UP * 1.15
	var best: FighterController = null
	var best_score := INF
	for cand in living_enemies(arena, me):
		if cand == exclude or not cand.is_visible_in_tree():
			continue
		var player_dist := me.global_position.distance_to(cand.global_position)
		if not is_finite(player_dist) or player_dist > max_dist:
			continue
		var chest: Vector3 = cand.global_position + Vector3.UP * 1.10
		var to_cand: Vector3 = chest - cam_pos
		if to_cand.length_squared() < 0.0001:
			continue
		var ang_deg := rad_to_deg(acos(clampf(cam_fwd.dot(to_cand.normalized()), -1.0, 1.0)))
		if ang_deg > max_angle_deg:
			continue
		if use_camera and soft and not arena.camera.is_position_in_frustum(chest):
			continue
		# 近敌的距离优势有上限。黏性仅消除准星附近的抖动，不能抢过居中的远敌。
		var reach := player_dist / max_dist
		var score := ang_deg * (1.0 + reach * 0.24) + reach * 0.85
		if cand == sticky_target:
			score -= minf(1.3, ang_deg * 0.35)
		if score > best_score:
			continue
		if world != null:
			var excl: Array[RID] = [me.get_rid(), cand.get_rid()]
			if not Sight.has_melee_los(world, my_chest, chest, excl):
				continue
			if use_camera and not Sight.has_melee_los(world, cam_pos, chest, excl):
				continue
		if score < best_score or (score == best_score and best != null and cand.fighter_slot < best.fighter_slot):
			best_score = score
			best = cand
	return best


static func get_soft_lock_target(arena: ArenaMain, fighter: FighterController) -> FighterController:
	var me := fighter if ArenaMain._live(fighter) else arena.get_local_fighter()
	if not _alive(me) or me != arena.get_local_fighter():
		return null
	var sticky := arena.soft_lock_target if _enemy(me, arena.soft_lock_target) else null
	arena.soft_lock_target = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST, null, sticky)
	return arena.soft_lock_target


static func fighter_short_name(f: FighterController) -> String:
	if not ArenaMain._live(f):
		return ""
	var info: Dictionary = GameState.get_char(f.char_id)
	return str(info.get("short", info.get("name", f.char_id)))


static func _pulse(arena: ArenaMain, age_ms: float) -> void:
	# CameraRig 每帧重算父节点大小。只收放两枚子网格，连续切换覆盖时间戳，不堆 Tween。
	var t := clampf(age_ms / PULSE_MS, 0.0, 1.0)
	var snap := 1.0 - smoothstep(0.0, 0.65, t)
	var settle := smoothstep(0.40, 0.68, t) * (1.0 - smoothstep(0.68, 1.0, t))
	if ArenaMain._live(arena._reticle_diamond):
		arena._reticle_diamond.scale = Vector3.ONE * (1.0 + 0.42 * snap - 0.07 * settle)
	if ArenaMain._live(arena._reticle_ring):
		arena._reticle_ring.scale = Vector3.ONE * (1.0 + 0.26 * snap - 0.04 * settle)
	if t >= 1.0:
		arena.remove_meta(SWITCH_AT)


static func reset_targeting(arena: ArenaMain) -> void:
	arena.soft_lock_target = null
	arena._last_unlocked_target = null
	arena._last_unlock_ms = -100000
	arena._last_wheel_switch_ms = -100000
	arena._last_lock_hud_target = ""
	arena.remove_meta(CYCLE_ORDER)
	_pulse(arena, PULSE_MS)
	if ArenaMain._live(arena.lock_reticle):
		arena.lock_reticle.hide()


static func notify_target_switched(arena: ArenaMain, target: FighterController) -> void:
	if not _alive(target):
		return
	arena.set_meta(SWITCH_AT, Time.get_ticks_msec())
	_pulse(arena, 0.0)
	arena.spawn_shockwave(target.global_position + Vector3.UP * 0.08, Color(1.0, 0.78, 0.22), 1.65, 0.20)
	if is_instance_valid(AudioManager):
		AudioManager.play("ui_click", -3.0)


static func _lock_target(arena: ArenaMain, me: FighterController, picked: FighterController) -> void:
	var changed := picked != me.opponent
	if not me.lock_on and is_finite(arena._camera_yaw):
		# 快速重锁可能打断一次转镜，下一次自由视角应从已经看到的方向接手。
		arena.free_cam_yaw = arena._camera_yaw
	me.opponent = picked
	arena.cam_user_yaw = 0.0
	arena._cam_mouse_idle_time = 0.0
	arena.soft_lock_target = null
	me.set_lock_on(true, not changed)
	if changed:
		arena._notify_target_switched(picked)


static func cycle_local_target(arena: ArenaMain, step: int) -> bool:
	var me := arena.get_local_fighter()
	if not _alive(me) or arena.match_state != "fighting":
		return false
	var enemies := sorted_living_enemies(arena, me)
	if enemies.is_empty():
		me.opponent = null
		reset_targeting(arena)
		return false
	_lock_target(arena, me, _next_enemy(arena, me, enemies, step))
	return true


static func handle_local_lock_toggle(arena: ArenaMain, me: FighterController) -> void:
	if not _alive(me) or me != arena.get_local_fighter() or arena.match_state != "fighting":
		return
	var enemies := sorted_living_enemies(arena, me)
	if enemies.is_empty():
		me.opponent = null
		me.set_lock_on(false)
		reset_targeting(arena)
		return
	var ffa_cycle := GameState.match_format == GameState.MatchFormat.FFA_4P and enemies.size() > 1
	var now := Time.get_ticks_msec()
	var rapid := now - arena._last_unlock_ms <= ArenaMain.DOUBLE_TAB_SWITCH_MSEC
	if me.lock_on and not (ffa_cycle and rapid):
		arena._last_unlock_ms = now
		arena._last_unlocked_target = me.opponent
		me.set_lock_on(false, not ffa_cycle)
		if ffa_cycle:
			# 首次 Tab 保留自由镜头，并把自由视角引向下一人。此后的鼠标移动仍可自由选点。
			me.opponent = _next_enemy(arena, me, enemies, 1)
			arena._update_camera(0.0)
			var diff := me.opponent.global_position - me.global_position
			if Vector2(diff.x, diff.z).length_squared() > 0.0001:
				arena.free_cam_yaw = atan2(-diff.x, -diff.z)
			arena._notify_target_switched(me.opponent)
		arena.soft_lock_target = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST)
		return
	var picked: FighterController = null
	if ffa_cycle:
		# 连按直接走环，不让仍在转动的镜头把目标吸回去。慢按重锁优先新瞄准的对手。
		if not rapid and _alive(arena._last_unlocked_target) and absf(arena.cam_user_yaw) < 0.02:
			picked = _next_enemy(arena, me, enemies, 1)
		elif not rapid:
			picked = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST)
		if picked == null or picked == me.opponent:
			picked = _next_enemy(arena, me, enemies, 1)
		arena._last_unlock_ms = now if rapid else -100000
	elif enemies.size() > 1:
		picked = arena.find_camera_target(me, 48.0, 95.0)
		if rapid and (picked == null or picked == arena._last_unlocked_target):
			picked = _next_enemy(arena, me, enemies, 1)
	if picked == null:
		picked = arena._pick_initial_enemy(me)
	arena._last_unlocked_target = null
	_lock_target(arena, me, picked)


static func refresh_opponent(arena: ArenaMain) -> void:
	if arena.match_state != "fighting":
		return
	if arena.has_meta(SWITCH_AT):
		_pulse(arena, float(Time.get_ticks_msec() - int(arena.get_meta(SWITCH_AT))))
	var me := arena.get_local_fighter()
	if not _alive(me):
		return
	if not _enemy(me, arena.soft_lock_target):
		arena.soft_lock_target = null
	if not _enemy(me, me.opponent) or not arena.fighters.has(me.opponent):
		var picked := arena.find_camera_target(me, 75.0, 120.0)
		if picked == null:
			picked = arena._pick_initial_enemy(me)
		if picked == null:
			me.opponent = null
			reset_targeting(arena)
		elif me.lock_on:
			_lock_target(arena, me, picked)
		else:
			me.opponent = picked
			get_soft_lock_target(arena, me)
		return
	# 轻微偏航仍围绕硬锁者构图。只有主动大幅转镜、另一人已进入准星核心才转移硬锁。
	if not me.lock_on or arena.fighters.size() < 3 or absf(arena.cam_user_yaw) < 0.24 \
			or arena._cam_mouse_idle_time > 0.18 or not ArenaMain._live(arena.camera):
		return
	var to_current := me.opponent.global_position + Vector3.UP * 1.10 - arena.camera.global_position
	if to_current.normalized().dot(-arena.camera.global_basis.z) >= cos(deg_to_rad(14.0)):
		return
	var center := arena.find_camera_target(me, 6.5, ArenaMain.SOFT_LOCK_MAX_DIST, me.opponent)
	if center != null:
		_lock_target(arena, me, center)
