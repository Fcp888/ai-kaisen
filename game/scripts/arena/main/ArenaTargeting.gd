extends RefCounted
## 选择敌人、计算软锁评分，处理硬锁切换。观战有独立的候选集。

const Sight = preload("res://scripts/combat/ObstacleSight.gd")


static func pick_initial_enemy(arena: ArenaMain, me: FighterController) -> FighterController:
	var best: FighterController = null
	var best_d := 99999.0
	for cand in arena.fighters:
		if not ArenaMain._live(cand) or cand == me or cand.is_dead or cand.hp <= 0.0 or not cand.global_position.is_finite():
			continue
		if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
			continue
		var d := me.global_position.distance_to(cand.global_position)
		if d < best_d:
			best_d = d
			best = cand
	return best


static func living_enemies(arena: ArenaMain, me: FighterController) -> Array[FighterController]:
	var enemies: Array[FighterController] = []
	if not ArenaMain._live(me):
		return enemies
	for cand in arena.fighters:
		if not ArenaMain._live(cand) or cand == me or cand.is_dead or cand.hp <= 0.0 or not cand.global_position.is_finite():
			continue
		if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
			continue
		enemies.append(cand)
	return enemies


static func sorted_living_enemies(arena: ArenaMain, me: FighterController) -> Array[FighterController]:
	var enemies: Array[FighterController] = arena._living_enemies(me)
	if enemies.size() <= 1:
		return enemies
	var origin := me.global_position
	# 按围绕玩家的世界方位角排序（与镜头当前旋转无关），确保 4P 混战连续切换遍历所有对手不回弹。
	enemies.sort_custom(func(a: FighterController, b: FighterController) -> bool:
		var ang_a := atan2(a.global_position.x - origin.x, a.global_position.z - origin.z)
		var ang_b := atan2(b.global_position.x - origin.x, b.global_position.z - origin.z)
		if not is_equal_approx(ang_a, ang_b):
			return ang_a < ang_b
		return a.fighter_slot < b.fighter_slot)
	return enemies


static func find_camera_target(arena: ArenaMain, me: FighterController,
		max_angle_deg: float, max_dist: float,
		exclude: FighterController, sticky_target: FighterController) -> FighterController:
	if not ArenaMain._live(me) or not me.global_position.is_finite():
		return null
	var enemies: Array[FighterController] = arena._living_enemies(me)
	if enemies.is_empty():
		return null
	var cam_pos := me.global_position + Vector3(sin(arena._camera_yaw) * 8.0, 4.0, cos(arena._camera_yaw) * 8.0)
	var cam_fwd := Vector3(-sin(arena._camera_yaw), 0.0, -cos(arena._camera_yaw)).normalized()
	var use_camera: bool = ArenaMain._live(arena.camera) and arena.camera.is_inside_tree() and arena.camera.global_transform.is_finite()
	if use_camera:
		cam_pos = arena.camera.global_position
		var raw_fwd := -arena.camera.global_transform.basis.z
		if raw_fwd.is_finite() and raw_fwd.length_squared() > 0.0001:
			cam_fwd = raw_fwd.normalized()
	var world: World3D = arena.get_world_3d()
	var my_chest := me.global_position + Vector3.UP * 1.15
	var best: FighterController = null
	var best_score := INF
	for cand in enemies:
		if cand == exclude:
			continue
		var player_dist := me.global_position.distance_to(cand.global_position)
		if not is_finite(player_dist) or player_dist > max_dist:
			continue
		var chest := cand.global_position + Vector3.UP * 1.10
		if use_camera and max_angle_deg <= 89.0 and arena.camera.is_position_behind(chest):
			continue
		var to_cand := chest - cam_pos
		if to_cand.length_squared() < 0.0001:
			continue
		var ang_deg := rad_to_deg(acos(clampf(cam_fwd.dot(to_cand.normalized()), -1.0, 1.0)))
		if ang_deg > max_angle_deg:
			continue
		var score := ang_deg * 1.65 + player_dist * 0.20
		if cand == sticky_target:
			score -= 5.0
		if world != null and world.direct_space_state != null:
			var excl: Array[RID] = [me.get_rid(), cand.get_rid()]
			if Sight.has_melee_los(world, my_chest, chest, excl):
				score -= 6.0
		if score < best_score:
			best_score = score
			best = cand
	return best


static func get_soft_lock_target(arena: ArenaMain, fighter: FighterController) -> FighterController:
	var me: FighterController = fighter if ArenaMain._live(fighter) else arena.get_local_fighter()
	if not ArenaMain._live(me) or me != arena.get_local_fighter():
		return null
	var sticky: FighterController = arena.soft_lock_target if (ArenaMain._live(arena.soft_lock_target)
			and not arena.soft_lock_target.is_dead and arena.soft_lock_target.hp > 0.0) else null
	arena.soft_lock_target = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST, null, sticky)
	return arena.soft_lock_target


static func fighter_short_name(f: FighterController) -> String:
	if not ArenaMain._live(f):
		return ""
	var info: Dictionary = GameState.get_char(f.char_id)
	return str(info.get("short", info.get("name", f.char_id)))


static func notify_target_switched(arena: ArenaMain, target: FighterController) -> void:
	if not ArenaMain._live(target):
		return
	arena.spawn_shockwave(target.global_position + Vector3.UP * 0.08, Color(1.0, 0.78, 0.22), 2.4, 0.26)
	if is_instance_valid(AudioManager):
		AudioManager.play("ui_click", -3.0)


static func cycle_local_target(arena: ArenaMain, step: int) -> bool:
	var me: FighterController = arena.get_local_fighter()
	if not ArenaMain._live(me):
		return false
	var enemies: Array[FighterController] = arena._sorted_living_enemies(me)
	if enemies.is_empty():
		return false
	var prev_opp: FighterController = me.opponent
	var next_target: FighterController = enemies[0]
	if enemies.size() >= 2:
		var cur_idx := enemies.find(me.opponent)
		if cur_idx < 0:
			var cam_foe: FighterController = arena.find_camera_target(me, 65.0, 100.0)
			next_target = cam_foe if cam_foe != null else enemies[0]
		else:
			var delta_idx := 1 if step >= 0 else -1
			next_target = enemies[posmod(cur_idx + delta_idx, enemies.size())]
	me.opponent = next_target
	arena.cam_user_yaw = 0.0
	arena._cam_mouse_idle_time = 0.0
	arena.soft_lock_target = null
	me.set_lock_on(true, prev_opp == next_target)
	if next_target != prev_opp:
		arena._notify_target_switched(next_target)
	return true


static func handle_local_lock_toggle(arena: ArenaMain, me: FighterController) -> void:
	if not ArenaMain._live(me):
		return
	if me.lock_on:
		arena._last_unlock_ms = Time.get_ticks_msec()
		arena._last_unlocked_target = me.opponent
		me.set_lock_on(false, true)
		arena.soft_lock_target = arena.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST)
		return
	var now_ms := Time.get_ticks_msec()
	var quick_double_tap := (now_ms - arena._last_unlock_ms) <= ArenaMain.DOUBLE_TAB_SWITCH_MSEC
	var enemies: Array[FighterController] = arena._sorted_living_enemies(me)
	var picked: FighterController = null
	if enemies.size() >= 2:
		var cam_foe: FighterController = arena.find_camera_target(me, 48.0, 95.0)
		if quick_double_tap and (cam_foe == null or cam_foe == arena._last_unlocked_target):
			var base_idx := enemies.find(arena._last_unlocked_target)
			if base_idx < 0:
				base_idx = enemies.find(me.opponent)
			picked = enemies[(base_idx + 1) % enemies.size()] if base_idx >= 0 else enemies[0]
		elif cam_foe != null:
			picked = cam_foe
		else:
			picked = arena.find_camera_target(me, 179.0, 140.0)
			if picked == null:
				picked = arena._pick_initial_enemy(me)
	elif enemies.size() == 1:
		picked = enemies[0]
	var prev_opp: FighterController = me.opponent
	if picked != null:
		me.opponent = picked
	arena.cam_user_yaw = 0.0
	arena._cam_mouse_idle_time = 0.0
	arena.soft_lock_target = null
	me.set_lock_on(true, true)
	if picked != null and picked != prev_opp and enemies.size() >= 2:
		arena._notify_target_switched(picked)


static func refresh_opponent(arena: ArenaMain) -> void:
	# 目标倒地后自动切换锁定下一个存活敌人（优先镜头内目标）
	var me_cur: FighterController = arena.get_local_fighter()
	if me_cur != null and arena.match_state == "fighting" and (not ArenaMain._live(me_cur.opponent)
			or me_cur.opponent.is_dead or me_cur.opponent.hp <= 0.0):
		var cam_next: FighterController = arena.find_camera_target(me_cur, 75.0, 120.0)
		me_cur.opponent = cam_next if cam_next != null else arena._pick_initial_enemy(me_cur)
