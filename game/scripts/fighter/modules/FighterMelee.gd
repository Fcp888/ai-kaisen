extends RefCounted
## 按攻击进度推进蓄势、突进和命中。一次挥击可命中多名敌人，只结算一次连击和镜头反馈。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HitRules = preload("res://scripts/combat/HitReactionRules.gd")
const CharacterFeelProfiles = preload("res://scripts/fighter/CharacterFeelProfiles.gd")
const _ACTIVE_AT := 0.24
const _HIT_AT := 0.34
const _LUNGE_END := 0.52
const _CHAIN_WINDOW := 0.72
const _DAMAGE := [42.0, 54.0, 68.0, 98.0]
const _EMPTY_PROFILE := {}

static func attack_duration(step: int, char_id: String = "") -> float:
	if not char_id.is_empty():
		var melee: Dictionary = CharacterFeelProfiles.of(char_id)["melee"] as Dictionary
		var durations: Array = melee["durations"] as Array
		var idx: int = clampi(step - 1, 0, durations.size() - 1)
		return float(durations[idx])
	match step:
		1:
			return 0.42
		2:
			return 0.48
		3:
			return 0.56
		_:
			return 0.86

static func attack_lunge(step: int, char_id: String = "") -> float:
	if not char_id.is_empty():
		var melee: Dictionary = CharacterFeelProfiles.of(char_id)["melee"] as Dictionary
		var lunges: Array = melee["lunges"] as Array
		var idx: int = clampi(step - 1, 0, lunges.size() - 1)
		return float(lunges[idx])
	match step:
		1:
			return 6.0
		2:
			return 8.4
		3:
			return 7.4
		_:
			return 9.0

## 只关本次挥击。主动取消保留控制器给的续段时间，硬直和 KO 断段。
static func _close_swing(fighter: FighterController, interrupted: bool) -> void:
	fighter.attack_active_started = false
	fighter.attack_hit_done = false
	fighter.attack_elapsed = 0.0
	fighter.attack_duration = 0.0
	if interrupted or fighter.attack_combo_window <= 0.0:
		fighter.attack_step = 0
		fighter.attack_combo_window = 0.0

static func update_attack(fighter: FighterController, dt: float) -> void:
	if (fighter.state_name != "attack" or fighter.is_dead or fighter.hitstun_timer > 0.0
			or not is_finite(dt) or dt <= 0.0):
		return
	var melee: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["melee"] as Dictionary
	if fighter.attack_elapsed <= 0.0:
		var char_dur: float = attack_duration(fighter.attack_step, fighter.char_id)
		if char_dur > 0.0:
			fighter.attack_duration = char_dur
	var elapsed: float = fighter.attack_elapsed + dt
	var duration: float = fighter.attack_duration
	fighter.attack_elapsed = elapsed
	fighter.state_timer = maxf(0.0, duration - elapsed)
	var p: float = clampf(elapsed / maxf(duration, 0.01), 0.0, 1.0)
	var basis: Basis = fighter.global_basis
	var fwd: Vector3 = -basis.z
	var flat: Vector3 = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	var active_at: float = float(melee.get("active_at", _ACTIVE_AT))
	var hit_at: float = float(melee.get("hit_at", _HIT_AT))
	var lunge_end: float = float(melee.get("lunge_end", _LUNGE_END))
	var chain_win: float = float(melee.get("chain_window", _CHAIN_WINDOW))
	var side_sway: float = float(melee.get("side_sway", 2.2))

	# 按跨过的阈值触发，单步越过整个突进段也不漏起手反馈或第 4 段腾空。
	if p >= active_at and not fighter.attack_active_started:
		begin_attack_active(fighter)
	if p < active_at:
		flat = flat.move_toward(-fwd * 0.85, 20.0 * dt)
	elif p < lunge_end:
		var active_p: float = smoothstep(active_at, lunge_end, p)
		var lunge: float = attack_lunge(fighter.attack_step, fighter.char_id) * lerpf(1.0, 0.38, active_p)
		flat = fwd * lunge
		if fighter.attack_step == 3:
			flat += basis.x * sin(active_p * PI) * side_sway
	else:
		flat = flat.move_toward(fwd * 0.65, 20.0 * dt)

	fighter.velocity.x = flat.x
	fighter.velocity.z = flat.z
	if not fighter.attack_hit_done and p >= hit_at:
		fighter.attack_hit_done = true
		if not fighter.remote_action_only:
			resolve_melee_hit(fighter)
			if fighter.state_name != "attack" or not fighter.attack_hit_done or fighter.is_queued_for_deletion():
				return  # 散热核心反击或 KO 已接管动作，不能再播回攻击片段。

	fighter._play_attack_anim(p)
	if p >= 1.0:
		fighter.state_name = "idle"
		fighter.state_timer = 0.0
		# 跨过收招点的时间已经过去，不能因帧率低而多送一帧续段时间。
		fighter.attack_combo_window = maxf(0.0, chain_win - (elapsed - duration))
		_close_swing(fighter, false)
		fighter.remote_action_only = false
		fighter.spring_pitch_vel += 0.65

static func begin_attack_active(fighter: FighterController) -> void:
	if fighter.attack_active_started or fighter.is_dead or fighter.hitstun_timer > 0.0:
		return
	var melee: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["melee"] as Dictionary
	fighter.attack_active_started = true
	fighter.spring_pitch_vel -= 2.0
	fighter.spring_stretch_vel += 1.9
	if fighter.attack_step == 4 and not fighter.remote_action_only:
		var up_vel: float = float(melee.get("finisher_up_vel", 5.8))
		fighter.velocity.y = maxf(fighter.velocity.y, up_vel)
		fighter.spring_y_vel += 1.8
	AudioManager.play("whoosh_heavy" if fighter.attack_step >= 3 else "whoosh_light", 0.0 if fighter.attack_step < 4 else 1.5)
	var arena := fighter.arena_ref
	if is_instance_valid(arena) and arena.has_method("spawn_slash_arc"):
		arena.spawn_slash_arc(fighter.global_position + Vector3(0, 1.05, 0) - fighter.global_basis.z * 1.15,
				fighter.rotation.y, fighter._character_accent(), fighter.attack_step >= 3)

static func resolve_melee_hit(fighter: FighterController) -> void:
	var step: int = fighter.attack_step
	if (step < 1 or step > 4 or fighter.is_dead or fighter.hp <= 0.0
			or fighter.is_queued_for_deletion() or fighter.hitstun_timer > 0.0):
		return
	fighter._training_release_frame = Engine.get_physics_frames()
	var melee: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["melee"] as Dictionary
	var state: String = fighter.state_name
	var arena := fighter.arena_ref
	var origin: Vector3 = fighter.global_position
	var fwd: Vector3 = -fighter.global_basis.z
	var finisher: bool = step == 4
	var reach: float = float(melee.get("finisher_reach", 3.45)) if finisher else float(melee.get("reach", 2.85))
	var reach_sq: float = reach * reach
	var dmg_arr: Array = melee["damage"] as Array
	var dmg: float = float(dmg_arr[clampi(step - 1, 0, dmg_arr.size() - 1)])
	if fighter.deep_think_timer > 0.0:
		dmg *= 1.3
	if fighter.domain_buff_id == CombatIds.CHAR_WHALE:
		dmg *= 1.20
	var builder: Node = arena.get("arena_builder") if is_instance_valid(arena) else null
	if is_instance_valid(builder) and builder.has_method("query_hit_destructibles"):
		var d_off: float = float(melee.get("destruct_offset", 1.55))
		var d_rad: float = float(melee.get("destruct_radius", 1.85))
		builder.query_hit_destructibles(origin + fwd * d_off + Vector3.UP, d_rad, dmg)
		if (fighter.is_dead or fighter.is_queued_for_deletion() or fighter.hitstun_timer > 0.0
				or fighter.state_name != state or fighter.attack_step != step):
			return
	var my_chest: Vector3 = origin + Vector3.UP * 1.05
	var hit_any: bool = false
	var p: Dictionary = _EMPTY_PROFILE
	var palette: Dictionary = _EMPTY_PROFILE
	# _is_live_enemy 已过滤死亡、退树和友方，主场景无需再生成一份角色数组。
	var targets: Array = arena.fighters if arena is ArenaMain else fighter._combat_targets()
	for cand in targets:
		var foe: FighterController = cand as FighterController
		if not fighter._is_live_enemy(foe) or origin.distance_squared_to(foe.global_position) > reach_sq:
			continue
		# 视线通过后再由 take_hit 统一判定闪避，隔墙挥空不给奖励。
		if not fighter._has_melee_los(my_chest, foe.global_position + Vector3(0, 1.05, 0), foe):
			continue
		if p.is_empty():
			p = Feel.get_melee_profile(step)
			var hs_mul: float = float(melee.get("hitstop_mul", 1.0))
			var ts_mul: float = float(melee.get("time_scale_mul", 1.0))
			p["hitstop"] = minf(float(p["hitstop"]) * hs_mul, Feel.MAX_LOCAL_HITSTOP)
			p["local_hitstop"] = minf(float(p["local_hitstop"]) * hs_mul, Feel.MAX_LOCAL_HITSTOP)
			p["local_time_scale"] = clampf(float(p["local_time_scale"]) * ts_mul, Feel.MIN_LOCAL_TIME_SCALE, 1.0)
			p["shake"] = float(p["shake"]) * float(melee.get("shake_mul", 1.0))
			p["fov_kick"] = float(p["fov_kick"]) * float(melee.get("fov_mul", 1.0))
			p["ring_scale"] = float(p["ring_scale"]) * float(melee.get("ring_mul", 1.0))
			p["sfx_pitch"] = clampf(float(p["sfx_pitch"]) + float(melee.get("sfx_pitch_offset", 0.0)), 0.65, 1.45)
			p["hit_kind"] = Feel.HIT_KIND_HEAVY if finisher else Feel.HIT_KIND_LIGHT
			p["attack_step"] = step
			p["skill_origin"] = "melee_%d" % step
		var hit_dir: Vector3 = Feel.safe_hit_dir(origin, foe.global_position, fwd)
		var kb: Vector3 = HitRules.melee_impulse(step, hit_dir, origin.distance_to(foe.global_position), foe.is_on_floor(), fighter.char_id)
		if not foe.take_hit(dmg, kb, step >= 3, fighter, 0.0, p):
			continue
		if is_instance_valid(arena) and is_instance_valid(foe):
			# 一次横扫只推一次镜头，每名被命中的对手都要顿帧。
			if palette.is_empty():
				palette = Feel.get_accent_pair(fighter.char_id)
			arena.trigger_local_hitstop(fighter, foe, p)
			arena.spawn_combat_burst(foe.global_position + Vector3.UP * 1.05, hit_dir,
				palette.primary, palette.core, p.ring_scale, p.ring_count, p.spark_count, finisher)
			if not hit_any:
				arena.trigger_camera_punch(hit_dir, p.shake, p.fov_kick)
		hit_any = true
		if fighter.is_dead or fighter.is_queued_for_deletion() or fighter.state_name != state or fighter.attack_step != step:
			break
	if hit_any and not fighter.is_dead and not fighter.is_queued_for_deletion():
		var old_mp: float = fighter.mp
		var old_ult: float = fighter.ult
		var mp_gain: float = float(melee.get("mp_gain", 6.0))
		fighter.ult = minf(fighter.max_ult, fighter.ult + (14.0 if finisher else 7.5))
		fighter.mp = minf(fighter.max_mp, fighter.mp + mp_gain)
		fighter.combo_count += 1
		fighter.max_combo_reached = maxi(fighter.max_combo_reached, fighter.combo_count)
		fighter.combo_decay = 3.2
		if fighter.mp != old_mp:
			fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
		if fighter.ult != old_ult:
			fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
		fighter.combo_changed.emit(fighter.combo_count)
		fighter._play_sfx("hit_heavy" if step >= 3 else "hit_light", p.sfx_pitch, p.sfx_db)
		# 本地玩家差异化震动：轻击 10ms，重击/第4段终结 24ms
		fighter._vibrate_mobile(24 if step >= 3 else 10)
