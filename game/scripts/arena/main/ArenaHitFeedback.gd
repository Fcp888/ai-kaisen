extends RefCounted
## 受击方向、镜头震动、视野冲击与局部顿帧。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")


static func on_fighter_hp_changed_direction(arena: ArenaMain, hp: float, max_hp: float, victim: FighterController) -> void:
	if not arena._arena_live() or not ArenaMain._live(victim):
		return
	var id := victim.get_instance_id()
	var prev_hp := float(arena._hp_watch_prev.get(id, maxf(hp, max_hp)))
	arena._hp_watch_prev[id] = hp
	if hp >= prev_hp - 0.001:
		return
	var me: FighterController = arena.get_local_fighter()
	if victim != me and not victim.is_local_player:
		return
	if not ArenaMain._live(arena.hud) or not arena.hud.has_method("show_hit_direction"):
		return
	var info: Dictionary = arena._resolve_hit_direction_source(victim)
	if bool(info.get("found", false)):
		arena.hud.call("show_hit_direction", info["pos"] as Vector3, bool(info.get("heavy", false)))


static func resolve_hit_direction_source(arena: ArenaMain, victim: FighterController) -> Dictionary:
	var vpos := victim.global_position
	var vcenter := vpos + Vector3(0, 0.95, 0)
	# 1. 优先匹配刚命中本地玩家的敌方弹道（queue_free 为帧末延迟销毁，hp_changed 触发时仍在树内）。
	var best_proj: Projectile = null
	var best_proj_d2 := INF
	for child in arena.get_children():
		if not (child is Projectile) or child.is_queued_for_deletion():
			continue
		var p := child as Projectile
		if p.owner_fighter == victim:
			continue
		if ArenaMain._live(p.owner_fighter) and p.owner_fighter is FighterController \
				and GameState.are_allies(victim.team_id,
					(p.owner_fighter as FighterController).team_id, GameState.match_format):
			continue
		var hit_r := maxf(p.radius, 0.6) + 2.4
		var d2 := p.global_position.distance_squared_to(vcenter)
		if d2 <= hit_r * hit_r and d2 < best_proj_d2:
			best_proj = p
			best_proj_d2 = d2
	if best_proj != null:
		var src_pos := Vector3.ZERO
		if ArenaMain._live(best_proj.owner_fighter) and best_proj.owner_fighter is Node3D and best_proj.owner_fighter != victim:
			src_pos = (best_proj.owner_fighter as Node3D).global_position
		else:
			var back_dir := Vector3(best_proj.direction.x, 0.0, best_proj.direction.z)
			src_pos = best_proj.global_position if back_dir.length_squared() < 0.01 else vpos - back_dir.normalized() * 10.0
		var proj_heavy := best_proj.proj_type in ["giant_whale", "fengjin", "gemini_super_star"]
		return {"found": true, "pos": src_pos, "heavy": proj_heavy}

	# 2. 近战/近身技能：选取附近最可能的敌方攻击者。
	var best_foe: FighterController = null
	var best_score := INF
	for f in arena.fighters:
		if not ArenaMain._live(f) or f == victim or f.is_dead or f.hp <= 0.0:
			continue
		if GameState.are_allies(victim.team_id, f.team_id, GameState.match_format):
			continue
		var dist := f.global_position.distance_to(vpos)
		if dist > 8.5:
			continue
		var score := dist - (2.5 if f.state_name in ["attack", "cast"] else 0.0)
		if score < best_score:
			best_score = score
			best_foe = f
	if best_foe != null:
		return {"found": true, "pos": best_foe.global_position, "heavy": best_foe.attack_step >= 3}

	# 3. 领域持续伤害/扣血：来源为敌方阵主。
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) and arena.domain_overlay.is_active \
			and arena.domain_overlay.owner_fighter != null and is_instance_valid(arena.domain_overlay.owner_fighter) \
			and arena.domain_overlay.owner_fighter is Node3D and arena.domain_overlay.owner_fighter != victim \
			and arena.is_enemy_affected_by_domain(arena.domain_overlay.owner_fighter, victim):
		return {"found": true, "pos": (arena.domain_overlay.owner_fighter as Node3D).global_position, "heavy": false}
	return {"found": false}


static func punch_remaining(arena: ArenaMain) -> float:
	return 1.0 - smoothstep(0.0, Feel.CAMERA_PUNCH_MS, float(Time.get_ticks_msec() - arena._push_time))


static func trigger_camera_punch(arena: ArenaMain, dir: Vector3, strength: float, fov_kick: float) -> void:
	if not ArenaMain._live(arena.camera) or not AudioManager.camera_shake_enabled or arena.match_state in ["ko", "over"]:
		return
	if not is_finite(strength) or not is_finite(fov_kick):
		return
	var force := clampf(strength, 0.0, 0.65)
	if force * 0.32 >= arena._push.length() * arena._punch_remaining():
		arena._push = Feel.safe_hit_dir(Vector3.ZERO, dir) * force * 0.32
		arena._push_time = Time.get_ticks_msec()
	arena.add_screen_shake(force * 0.6)
	var kick := minf(absf(fov_kick), Feel.HEAVY_IMPACT_FOV)
	if kick > absf(arena._fov_punch):
		arena.trigger_fov_punch(-kick)


static func add_screen_shake(arena: ArenaMain, v: float) -> void:
	if not is_finite(v) or not AudioManager.camera_shake_enabled:
		return
	arena.shake_amount = minf(1.0, maxf(arena.shake_amount, v))


static func on_fighter_perfect_dodge(arena: ArenaMain, f: FighterController) -> void:
	if not arena._arena_live() or not ArenaMain._live(f):
		return
	var human_duel := GameState.match_format == GameState.MatchFormat.DUEL_1V1 and not f.is_ai
	if f.is_local_player or human_duel:
		arena.trigger_hitstop(0.055)
	if is_instance_valid(arena.hud):
		arena.hud.push_event("⚡ %s 触发极限闪避！" % GameState.get_char(f.char_id)["short"], Color("#78F2FF"))


static func trigger_local_hitstop(arena: ArenaMain, attacker: FighterController, victim: FighterController, profile: Dictionary) -> void:
	if not arena.is_match_running():
		return
	var local: Dictionary = Feel.get_local_hitstop_profile(profile)
	var duration := float(local.local_hitstop)
	if duration <= 0.0:
		return
	var attacker_alive := ArenaMain._live(attacker) and not attacker.is_dead and attacker.hp > 0.0
	var victim_alive := ArenaMain._live(victim) and not victim.is_dead and victim.hp > 0.0
	if not attacker_alive and not victim_alive:
		return
	var rate := float(local.local_time_scale)
	var crit := bool(local.black_flash_crit)
	var flash := float(profile.get("flash_strength", 0.9))
	if attacker_alive:
		attacker.apply_local_hitstop(duration, rate, crit, flash)
	if victim_alive and victim != attacker:
		victim.apply_local_hitstop(duration, rate, crit, flash)
	if crit:
		if victim_alive:
			var slash_yaw := attacker.rotation.y if attacker_alive else victim.rotation.y
			arena.spawn_sword_slash_arc(victim.global_position + Vector3.UP * 1.15, slash_yaw, Color(1.0, 0.18, 0.14), true, true)
		if is_instance_valid(arena.screen_fx) and not arena.screen_fx.is_queued_for_deletion():
			arena.screen_fx.trigger_chromatic(4.8, Feel.BLACK_FLASH_CHROMATIC_SECONDS)
		if GameState.mode != GameState.GameMode.TRAINING:
			arena.trigger_hitstop(minf(duration, ArenaMain.MAX_IMPACT_HITSTOP))


static func on_shake_changed(arena: ArenaMain, enabled: bool) -> void:
	# 设置面板打开时战斗可能已暂停，立即撤销镜头效果。
	if not enabled:
		arena.shake_amount = 0.0
		arena._fov_peak = 0.0
		arena._fov_punch = 0.0
		arena._push = Vector3.ZERO
		arena._fov_release_at = 0
		if ArenaMain._live(arena.camera):
			arena.camera.fov = arena.base_fov


static func trigger_fov_punch(arena: ArenaMain, delta_fov: float) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.camera) or not is_finite(delta_fov):
		return
	if not AudioManager.camera_shake_enabled:
		arena._on_shake_changed(false)
		return
	# 忽略旧的出招拉远请求，只在命中或领域展开时推近。
	if delta_fov >= 0.0 or delta_fov > arena._fov_punch:
		return
	arena._fov_peak = delta_fov
	arena._fov_release_at = Time.get_ticks_msec()
	arena._update_fov()


static func update_fov(arena: ArenaMain) -> void:
	if not ArenaMain._live(arena.camera):
		return
	if not AudioManager.camera_shake_enabled:
		arena._on_shake_changed(false)
		return
	# 用真实时间消除顿帧影响，KO 慢放结束后再回弹。
	var elapsed := Time.get_ticks_msec() - arena._fov_release_at
	arena._fov_punch = arena._fov_peak * (1.0 - smoothstep(0.0, float(ArenaMain.FOV_RELEASE_MS), float(elapsed)))
	arena.camera.fov = clampf(arena.base_fov + arena._fov_punch, arena.base_fov - 6.0, arena.base_fov + 2.0)
