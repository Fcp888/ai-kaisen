extends RefCounted
## 动作入口（跳/闪/攻/技）、技能资源扣减与联机同步逻辑。@rpc 声明留在 FighterController 上并转发至此。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const RangeRules = preload("res://scripts/combat/SkillRangeRules.gd")
const FighterAnimDriver = preload("res://scripts/fighter/modules/FighterAnimDriver.gd")
const FighterLocomotion = preload("res://scripts/fighter/modules/FighterLocomotion.gd")
const FighterMelee = preload("res://scripts/fighter/modules/FighterMelee.gd")
const FighterSkills = preload("res://scripts/fighter/modules/FighterSkills.gd")
const FighterVisuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")

#region 动作入口和释放分派
# 资源和取消窗口都通过后再交接移动权。短翻越可在状态名仍为 jump 时启动。
static func prepare_action(fighter: FighterController) -> void:
	if is_instance_valid(fighter.parkour) and (fighter.parkour.is_climbing or fighter.parkour.is_mantling or fighter.parkour.is_edge_assist):
		fighter.parkour.cancel_traversal(0.18)
	if fighter.state_name == "attack" and fighter.attack_hit_done:
		fighter.attack_combo_window = 0.72
	elif fighter.state_name == "dodge":
		fighter.dodge_elapsed = 0.0
		fighter.dodge_recovery_timer = 0.0
	elif fighter.state_name == "cast":
		fighter.cast_fired = false
	fighter._surge_pending = false
	fighter.cast_slot = ""

static func perform_jump(fighter: FighterController) -> void:
	prepare_action(fighter)
	# 从闪避取消进跳跃：回收无敌/收势残留并继承（封顶的）水平冲刺惯性。
	FighterLocomotion.begin_jump(fighter)
	var coyote: bool = fighter._coyote_timer > 0.0 and not fighter.is_on_floor()
	var ground_jump: bool = fighter.is_on_floor() or coyote
	var second_jump: bool = not ground_jump
	fighter.velocity.y = fighter.jump_velocity * (0.94 if second_jump else 1.0)
	# 土狼跳按地面跳计费：回满后扣 1，二段跳只扣剩余次数。
	if ground_jump:
		fighter.jumps_left = FighterController.MAX_JUMPS
	fighter.jumps_left = maxi(0, fighter.jumps_left - 1)
	fighter._coyote_timer = 0.0
	fighter.state_name = "jump"
	fighter.state_timer = 0.0
	fighter.brake_timer = 0.0
	fighter.landing_timer = 0.0
	fighter.takeoff_timer = FighterController.TAKEOFF_TIME
	fighter.spring_y_vel = 0.30
	fighter._play_anim("Jump_Rise", 0.065, 1.25 if second_jump else 1.15, true)
	fighter._spawn_dust(fighter.global_position + Vector3(0, 0.08, 0), fighter._character_accent(), 1.1 if second_jump else 0.8)
	if second_jump:
		# 二段跳：略高音调（1.18）+ 青白双环尘圈，凭听觉与视觉即可数清跳了几次。
		fighter._play_sfx("whoosh_light", 1.18, -4.0)
		FighterVisuals.spawn_second_jump_rings(fighter)
	else:
		AudioManager.play("whoosh_light", -4.0)
	fighter._emit_air_charges()

static func try_dodge(fighter: FighterController, dir_hint: Vector3) -> bool:
	if not fighter._can_cancel_into("dodge"):
		return false
	var airborne: bool = not fighter.is_on_floor() or (fighter.takeoff_timer > 0.0 and fighter.velocity.y > 0.0)
	if airborne and fighter.air_dashes_left <= 0:
		return false
	prepare_action(fighter)
	fighter.dodge_dir = fighter._flat_dodge_direction(dir_hint)
	# 空中 Shift 消耗 1 次空闪配额；地面 Shift 不消耗空中次数。蹬墙/翻越/风柱/落地自动刷新。
	if airborne:
		fighter.air_dashes_left -= 1
	if fighter.is_ai or not fighter.lock_on:
		fighter.rotation.y = atan2(-fighter.dodge_dir.x, -fighter.dodge_dir.z)
	fighter.state_name = "dodge"
	fighter.dodge_duration = 0.32
	fighter.dodge_elapsed = 0.0
	fighter.state_timer = fighter.dodge_duration
	fighter._dodge_invulnerable = true
	fighter.invuln_timer = 0.36
	fighter.ghost_timer = 0.0
	fighter.ghost_count = 0
	fighter.brake_timer = 0.0
	fighter.dodge_recovery_timer = 0.0
	fighter.remote_action_only = false
	var dash: Vector3 = fighter.global_basis.transposed() * fighter.dodge_dir
	fighter.spring_pitch_vel += dash.z * 0.95
	fighter.spring_roll_vel -= dash.x * 0.75
	fighter.spring_stretch_vel -= 0.55
	fighter._spawn_dodge_ghost()
	fighter.dodge_clip = FighterAnimDriver.dodge_clip_for_dir(fighter, fighter.dodge_dir)
	fighter._play_dodge_anim(0.0)
	AudioManager.play("dodge", -1.0)
	fighter._emit_air_charges()
	if NetworkManager.is_lan_active() and is_lan_sim_owner(fighter):
		fighter.rpc("_rpc_anim_event", "dodge", fighter.global_position, fighter.rotation.y, fighter.dodge_dir)
	return true

static func try_attack(fighter: FighterController) -> bool:
	if not fighter._can_cancel_into("attack"):
		return false
	prepare_action(fighter)
	var aim_target: FighterController = fighter._resolve_aim_target()
	if aim_target != null:
		var to_op: Vector3 = aim_target.global_position - fighter.global_position
		if to_op.length() <= 16.0 and not Vector2(to_op.x, to_op.z).is_zero_approx():
			fighter.rotation.y = atan2(-to_op.x, -to_op.z)
			if not fighter.is_ai and not fighter.lock_on:
				fighter.opponent = aim_target
		elif not fighter.is_ai and not fighter.lock_on:
			fighter._face_free_input()
	else:
		fighter._face_free_input()

	fighter.attack_step = (fighter.attack_step % 4) + 1
	fighter.attack_combo_window = 0.0
	fighter.attack_hit_done = false
	fighter.attack_active_started = false
	fighter.attack_elapsed = 0.0
	fighter.attack_duration = fighter._attack_duration(fighter.attack_step)
	fighter.remote_action_only = false
	fighter.state_name = "attack"
	fighter.state_timer = fighter.attack_duration
	fighter.brake_timer = 0.0
	fighter.dodge_recovery_timer = 0.0
	fighter.velocity.x *= 0.55
	fighter.velocity.z *= 0.55
	fighter.spring_yaw_vel += -0.7 if fighter.attack_step % 2 == 1 else 0.7
	fighter._play_attack_anim(0.0)
	if NetworkManager.is_lan_active() and is_lan_sim_owner(fighter):
		fighter.rpc("_rpc_anim_event", "attack_%d" % fighter.attack_step, fighter.global_position, fighter.rotation.y, Vector3.ZERO)
	if fighter._is_domain_debuff_live(CombatIds.CHAR_WHALE):
		fighter.take_domain_drain(6.0, 3.0)
	return true

static func try_skill(fighter: FighterController, slot: String) -> bool:
	slot = slot.to_upper()
	# 统一取消源：dodge 0.12s 后 / attack 命中后 / cast 释放后摇 0.14s 后均可接技能；cast 未打出前不可自取消。
	if not fighter._can_cancel_into("skill"):
		return false
	if not fighter._has_cast_context() or not fighter.cooldowns.has(slot):
		return false
	var skills: Dictionary = fighter.char_info.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	if sdata.is_empty() or float(fighter.cooldowns.get(slot, 0.0)) > 0.0:
		return false
	var cost: float = float(sdata.get("cost", 0.0))
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	if ult_req > 0.0 and fighter.ult < ult_req:
		return false
	if fighter.mp < cost:
		return false
	if fighter._is_domain_debuff_live(CombatIds.CHAR_CLAUDE) and slot != CombatIds.SLOT_F and slot == fighter.last_cast_slot:
		fighter.silence_timer = maxf(fighter.silence_timer, 1.05)
		fighter.show_combat_status("封禁!", Color("#ff3455"))
		fighter.state_badge_changed.emit("违规连发！封禁 1.0s", Color(1.0, 0.16, 0.22))
		return false
	if slot == CombatIds.SLOT_F:
		if fighter.arena_ref.has_method("is_clash_active") and fighter.arena_ref.is_clash_active():
			fighter.show_combat_status("阵法对顶中!", Color("#ffda65"))
			return false
		if fighter.arena_ref.has_method("is_domain_active") and fighter.arena_ref.is_domain_active() and fighter.arena_ref.has_method("get_domain_owner"):
			var d_owner: Variant = fighter.arena_ref.get_domain_owner()
			if d_owner == fighter:
				fighter.show_combat_status("领域展开中!", fighter._character_accent())
				return false
			if d_owner is FighterController and GameState.are_allies(fighter.team_id, (d_owner as FighterController).team_id, GameState.match_format):
				fighter.show_combat_status("友方领域中!", fighter._character_accent())
				return false

	prepare_action(fighter)
	apply_skill_resource_cost(fighter, slot)
	var aim_target: FighterController = fighter._resolve_aim_target()
	var out_of_range: bool = (RangeRules.is_slot_range_gated(slot)
		and aim_target != null
		and not RangeRules.is_target_in_range(fighter, aim_target, fighter.char_id, slot))
	var aim: Vector3 = Vector3.FORWARD
	if out_of_range:
		aim = RangeRules.resolve_manual_forward(fighter)
	else:
		if aim_target != null and not fighter.is_ai and not fighter.lock_on:
			fighter.opponent = aim_target
		elif not fighter.is_ai and not fighter.lock_on:
			fighter._face_free_input()
		aim = fighter.get_aim_direction()
	if not Vector2(aim.x, aim.z).is_zero_approx():
		fighter.rotation.y = atan2(-aim.x, -aim.z)
	fighter.remote_action_only = false
	fighter._begin_cast(slot, aim)
	if NetworkManager.is_lan_active() and is_lan_sim_owner(fighter):
		fighter.rpc("_rpc_skill_event", slot, fighter.global_position, fighter.rotation.y, aim, GameState.get_slot_domain_barrier(fighter.fighter_slot))
	if fighter._is_domain_debuff_live(CombatIds.CHAR_WHALE) and slot != CombatIds.SLOT_F:
		fighter.take_domain_drain(16.0, 8.0)
	return true

## 扣除技能资源并记录前摇退款快照。本地 try_skill 与房主权威镜像 _rpc_skill_event 共用，
## 保证房主端对客机施放的 mp/ult/CD 权威扣减，杜绝客机蓝/大招被 150ms 权威同步冲回（白嫖技能）。
static func apply_skill_resource_cost(fighter: FighterController, slot: String) -> void:
	var skills: Dictionary = fighter.char_info.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	var cost: float = float(sdata.get("cost", 0.0))
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	var ult_before: float = fighter.ult
	var prev_last_cast: String = fighter.last_cast_slot
	fighter.mp = maxf(0.0, fighter.mp - cost)
	if ult_req > 0.0:
		fighter.ult = 0.0
		fighter._ult_was_full = false
	else:
		fighter.ult = minf(fighter.max_ult, fighter.ult + float(sdata.get("ult", 10.0)))
	fighter.cooldowns[slot] = float(sdata.get("cd", 3.0))
	fighter.last_cast_slot = slot
	# 防吞技能：记录前摇尚未打出前的消耗快照；一旦前摇内被打断或未能实际释放，全额返还 CD/蓝量/大招。
	fighter._pending_cast_refund = {
		"slot": slot,
		"mp_cost": cost,
		"ult_before": ult_before,
		"prev_last_cast": prev_last_cast,
	}
#endregion

#region 联机同步和远端动作
static func is_lan_sim_owner(fighter: FighterController) -> bool:
	if not NetworkManager.is_lan_active():
		return true
	if fighter.is_ai:
		return NetworkManager.is_hosting
	return fighter.is_local_player

static func valid_net_sender(fighter: FighterController, sender: int) -> bool:
	if sender <= 0:
		return false
	if fighter.is_ai:
		return sender == 1
	if fighter.owner_peer_id > 0:
		return sender == fighter.owner_peer_id or sender == 1
	return true

static func tick_remote_action(fighter: FighterController, dt: float) -> void:
	if fighter.state_name == "attack":
		fighter.attack_elapsed += dt
		fighter.state_timer = maxf(0.0, fighter.attack_duration - fighter.attack_elapsed)
		var p: float = clampf(fighter.attack_elapsed / maxf(fighter.attack_duration, 0.01), 0.0, 1.0)
		if p >= 0.24 and not fighter.attack_active_started:
			FighterMelee.begin_attack_active(fighter)
		if p >= 0.34 and not fighter.attack_hit_done:
			fighter.attack_hit_done = true
			# 联机局内房主权威裁决客机近战判定，避免两端各算各的导致结局分裂。
			if NetworkManager.is_lan_active() and NetworkManager.is_hosting:
				fighter._resolve_melee_hit()
		fighter._play_attack_anim(p)
		if p >= 1.0:
			fighter.state_name = "idle"
			fighter.remote_action_only = false
	elif fighter.state_name == "cast":
		fighter.cast_elapsed += dt
		fighter.state_timer = maxf(0.0, fighter.cast_duration - fighter.cast_elapsed)
		if not fighter.cast_fired and fighter.cast_elapsed >= fighter.cast_release_at:
			if not FighterSkills.fire_cast(fighter):
				return
		if fighter.state_name == "cast":
			fighter._play_cast_anim()
		if fighter.state_name == "cast" and fighter.cast_elapsed >= fighter.cast_duration:
			fighter.state_name = "idle"
			fighter.cast_slot = ""
			fighter.remote_action_only = false
	elif fighter.state_name == "dodge":
		fighter.dodge_elapsed += dt
		fighter.state_timer = maxf(0.0, fighter.dodge_duration - fighter.dodge_elapsed)
		fighter._play_dodge_anim(clampf(fighter.dodge_elapsed / maxf(fighter.dodge_duration, 0.01), 0.0, 1.0))
		if fighter.dodge_elapsed >= fighter.dodge_duration:
			fighter.state_name = "idle"
			fighter._surge_pending = false
			fighter.remote_action_only = false
			fighter.dodge_recovery_timer = 0.22
	elif fighter.state_name == "hit" and fighter.hitstun_timer <= 0.0:
		fighter.state_name = "idle"
		fighter.state_timer = 0.0

static func broadcast_net_state(fighter: FighterController, dt: float) -> void:
	if not NetworkManager.is_lan_active() or not is_lan_sim_owner(fighter) or fighter.multiplayer.get_peers().is_empty():
		return
	fighter.net_sync_timer += dt
	if fighter.net_sync_timer >= 0.033:
		fighter.net_sync_timer = 0.0
		fighter.rpc("_rpc_sync_state", fighter.global_position, fighter.rotation.y, fighter.anim_cur, fighter.hp, fighter.mp, fighter.ult, fighter.is_dead, fighter.invuln_timer > 0.0)

static func handle_rpc_sync_state(fighter: FighterController, pos: Vector3, yaw: float, anim: String, rhp: float, rmp: float, rult: float, rdead: bool, rinvuln: bool) -> void:
	var sender: int = fighter.multiplayer.get_remote_sender_id()
	if not valid_net_sender(fighter, sender):
		return
	if not pos.is_finite() or not is_finite(yaw) or not is_finite(rhp) or not is_finite(rmp) or not is_finite(rult):
		return
	if not fighter.is_dead:
		fighter.net_target_pos = pos
		fighter.net_target_yaw = yaw
		if anim != "" and anim != fighter.anim_cur:
			fighter._play_anim(anim, 0.08, 1.0)
	# 房主是血量与生死的唯一真源：房主只采纳客机的位置/动画/闪避无敌窗口，绝不被客机旧血量覆写。
	if NetworkManager.is_hosting:
		if rinvuln and not fighter.is_dead:
			fighter.invuln_timer = maxf(fighter.invuln_timer, 0.08)
		return
	if sender == 1:
		if absf(rhp - fighter.hp) > 0.5:
			fighter.hp = clampf(rhp, 0.0, fighter.max_hp)
			fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
		fighter.mp = clampf(rmp, 0.0, fighter.max_mp)
		fighter.ult = clampf(rult, 0.0, fighter.max_ult)
		if rdead and not fighter.is_dead:
			fighter.hp = 0.0
			fighter.hp_changed.emit(0.0, fighter.max_hp)
			fighter._finish_ko(false)

static func handle_rpc_apply_auth_hit(fighter: FighterController, new_hp: float, new_mp: float, new_ult: float, dmg_shown: int, impulse: Vector3, heavy: bool, silence_dur: float, attacker_slot: int, is_now_dead: bool, shield_reduced: bool) -> void:
	if NetworkManager.is_hosting or not is_finite(new_hp) or not is_finite(new_mp) or not is_finite(new_ult):
		return
	fighter.hp = clampf(new_hp, 0.0, fighter.max_hp)
	fighter.mp = clampf(new_mp, 0.0, fighter.max_mp)
	fighter.ult = clampf(new_ult, 0.0, fighter.max_ult)
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	if silence_dur > 0.0:
		fighter.silence_timer = maxf(fighter.silence_timer, silence_dur)
		fighter.show_combat_status("封禁!", Color("#ff3455"))
		fighter.state_badge_changed.emit("封禁中！", Color(1.0, 0.16, 0.22))
	if shield_reduced:
		fighter._flash_body(0.11, Color(0.56, 0.95, 1.0), 1.55)
	else:
		fighter._flash_body(0.11 if heavy else 0.075, Color.WHITE, 4.0 if heavy else 2.5)
	var safe_imp: Vector3 = impulse if impulse.is_finite() else Vector3.ZERO
	fighter._spawn_directional_hit_sparks(safe_imp, heavy)
	if dmg_shown > 0 and is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_damage_text"):
		fighter.arena_ref.spawn_damage_text(fighter.global_position + Vector3(0, 2.05, 0), dmg_shown, heavy, silence_dur > 0.0)
	if attacker_slot >= 0 and is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("get_fighters"):
		for f: Variant in fighter.arena_ref.get_fighters():
			if f is FighterController and (f as FighterController).fighter_slot == attacker_slot:
				(f as FighterController).total_damage_dealt += float(maxi(dmg_shown, 0))
				break
	if not fighter.is_dead and fighter.shield_timer <= 0.0 and not is_now_dead:
		fighter.velocity = safe_imp
		fighter.hitstun_timer = 0.42 if heavy else 0.18
		fighter.hitstun_duration = fighter.hitstun_timer
		fighter.state_name = "hit"
		fighter.state_timer = fighter.hitstun_timer
		fighter.last_hit_kind = Feel.infer_hit_kind("", heavy, safe_imp.y,
				Vector2(safe_imp.x, safe_imp.z).length(), shield_reduced, fighter.is_on_floor(), is_now_dead, 999.0)
		fighter._play_anim("Hit_Heavy" if heavy else "Hit_Light", 0.035, 1.55, true)
	if is_now_dead and not fighter.is_dead:
		fighter._finish_ko(false)

static func handle_rpc_apply_auth_vitals(fighter: FighterController, new_hp: float, new_mp: float, new_ult: float, is_now_dead: bool, silence_t: float, overload_t: float, status_msg: String, status_col: Color) -> void:
	if NetworkManager.is_hosting or not is_finite(new_hp) or not is_finite(new_mp) or not is_finite(new_ult):
		return
	var hp_diff: float = absf(new_hp - fighter.hp)
	fighter.hp = clampf(new_hp, 0.0, fighter.max_hp)
	fighter.mp = clampf(new_mp, 0.0, fighter.max_mp)
	fighter.ult = clampf(new_ult, 0.0, fighter.max_ult)
	if hp_diff > 0.25 or is_now_dead:
		fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	fighter.silence_timer = maxf(0.0, silence_t)
	fighter.overload_timer = maxf(0.0, overload_t)
	if not status_msg.is_empty():
		fighter.show_combat_status(status_msg, status_col)
	if is_now_dead and not fighter.is_dead:
		fighter._finish_ko(false)

static func handle_rpc_anim_event(fighter: FighterController, ev: String, pos: Vector3, yaw: float, extra: Vector3) -> void:
	var sender: int = fighter.multiplayer.get_remote_sender_id()
	if not valid_net_sender(fighter, sender):
		return
	if not fighter._has_cast_context() or not pos.is_finite() or not is_finite(yaw):
		return
	if ev != "dodge" and not ev.begins_with("attack_"):
		return
	prepare_action(fighter)
	fighter.global_position = pos
	fighter.net_target_pos = pos
	fighter.rotation.y = yaw
	fighter.net_target_yaw = yaw
	fighter.remote_action_only = true
	if ev == "dodge":
		fighter.state_name = "dodge"
		fighter.dodge_duration = 0.32
		fighter.dodge_elapsed = 0.0
		fighter.state_timer = fighter.dodge_duration
		fighter._dodge_invulnerable = true
		fighter.invuln_timer = 0.36
		fighter.ghost_timer = 0.0
		fighter.ghost_count = 0
		fighter.dodge_dir = fighter._flat_dodge_direction(extra if extra.length_squared() > 0.01 else Vector3.ZERO)
		fighter.dodge_clip = FighterAnimDriver.dodge_clip_for_dir(fighter, fighter.dodge_dir)
		fighter._spawn_dodge_ghost()
		fighter._play_dodge_anim(0.0)
		AudioManager.play("dodge", -1.0)
	elif ev.begins_with("attack_"):
		fighter.attack_step = clampi(int(ev.split("_")[1]), 1, 4)
		fighter.attack_elapsed = 0.0
		fighter.attack_duration = fighter._attack_duration(fighter.attack_step)
		fighter.state_timer = fighter.attack_duration
		fighter.attack_hit_done = false
		fighter.attack_active_started = false
		fighter.state_name = "attack"
		fighter._play_attack_anim(0.0)

static func handle_rpc_skill_event(fighter: FighterController, slot: String, pos: Vector3, yaw: float, aim: Vector3, barrier_mode: int) -> void:
	var sender: int = fighter.multiplayer.get_remote_sender_id()
	if not valid_net_sender(fighter, sender):
		return
	slot = slot.to_upper()
	if not fighter._has_cast_context() or not fighter.cooldowns.has(slot) or not pos.is_finite() or not is_finite(yaw) or not aim.is_finite():
		return
	if barrier_mode == GameState.DomainBarrierMode.CLOSED or barrier_mode == GameState.DomainBarrierMode.OPEN:
		fighter.domain_barrier_mode = barrier_mode
		GameState.set_slot_domain_barrier(fighter.fighter_slot, barrier_mode, true)
	prepare_action(fighter)
	fighter.global_position = pos
	fighter.net_target_pos = pos
	fighter.rotation.y = yaw
	fighter.net_target_yaw = yaw
	fighter.remote_action_only = true
	if NetworkManager.is_hosting:
		# 房主权威：客机施放的技能在此镜像扣减 mp/ult/CD，避免客机资源被 150ms 权威同步冲回。
		apply_skill_resource_cost(fighter, slot)
	fighter._begin_cast(slot, aim)
#endregion
