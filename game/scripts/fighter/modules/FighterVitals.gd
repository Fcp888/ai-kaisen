extends RefCounted
## 更新资源和状态计时，处理拾取、减伤、闪避奖励和领域扣费。KO 由控制器统一收尾。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HitRules = preload("res://scripts/combat/HitReactionRules.gd")

static func _remaining(value: float, dt: float) -> float:
	return value - dt if value > dt and is_finite(value) else 0.0

static func _bounded(value: float, maximum: float) -> float:
	# 显式写正零，避免 NaN 或 -0.0 进入 HUD 和权威包。
	return minf(value, maximum) if value > 0.0 and is_finite(value) else 0.0

static func tick_timers(fighter: FighterController, dt: float) -> void:
	if fighter.is_dead:
		HitRules.clear_state(fighter, true)
		return
	if dt <= 0.0 or not is_finite(dt):
		return
	# 权威命中包可先把客机从 cast 切到 hit，不能再依赖 update_cast 收回预扣冷却。
	if not fighter._pending_cast_refund.is_empty() and not fighter.cast_fired and fighter.state_name != "cast":
		fighter._abort_cast(false)

	var training: bool = fighter.is_local_player and GameState.mode == GameState.GameMode.TRAINING
	var zero_cd: bool = training and GameState.training_zero_cd
	var cooldown_dt := dt
	if not zero_cd:
		if fighter.domain_debuff_id == CombatIds.CHAR_CLAUDE and fighter._is_domain_debuff_live(CombatIds.CHAR_CLAUDE):
			cooldown_dt *= 0.58
		if fighter.domain_buff_id == CombatIds.CHAR_GEMINI:
			cooldown_dt *= 1.60
	var e_ready := false
	var cooldowns := fighter.cooldowns
	for key in cooldowns:
		var cd: float = cooldowns[key]
		if cd == 0.0:
			continue
		var left := 0.0 if zero_cd else _remaining(cd, cooldown_dt)
		cooldowns[key] = left
		if key == CombatIds.SLOT_E and cd > 0.0 and left == 0.0:
			e_ready = true
	var old_mp := fighter.mp
	var old_ult := fighter.ult
	if training and GameState.training_infinite_mp:
		fighter.mp = fighter.max_mp
		fighter.ult = fighter.max_ult
	else:
		if old_mp != fighter.max_mp:
			var regen := 26.0 if fighter.domain_buff_id == CombatIds.CHAR_WHALE else 11.5
			fighter.mp = _bounded(old_mp + dt * regen, fighter.max_mp)
		if not (old_ult >= 0.0 and old_ult <= fighter.max_ult):
			fighter.ult = _bounded(old_ult, fighter.max_ult)
	if not (fighter.hp > 0.0 and fighter.hp <= fighter.max_hp):
		fighter.hp = _bounded(fighter.hp, fighter.max_hp)

	if fighter._domain_ready_guard != 0.0:
		fighter._domain_ready_guard = _remaining(fighter._domain_ready_guard, dt)
	var ult_full := fighter.ult >= fighter.max_ult
	var pending := not fighter._pending_cast_refund.is_empty()
	var ult_ready := ult_full and not pending and not fighter._ult_was_full and fighter._domain_ready_guard <= 0.0
	if (e_ready or ult_ready) and fighter.is_local_player and not fighter.is_ai and not zero_cd and fighter.hp > 0.0:
		var arena := fighter.arena_ref
		var ended: bool = arena is ArenaMain and (arena.match_state == "ko" or arena.match_state == "over")
		if not ended and fighter.state_name != "ko" and fighter.state_name != "victory":
			if e_ready:
				AudioManager.play_skill_ready(false)
			if ult_ready:
				fighter._domain_ready_guard = 2.0
				AudioManager.play_skill_ready(true)
	if not pending and fighter._ult_was_full != ult_full:
		fighter._ult_was_full = ult_full
	if fighter.mp != old_mp:
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	if fighter.ult != old_ult:
		fighter.ult_changed.emit(fighter.ult, fighter.max_ult)

	if fighter.invuln_timer != 0.0:
		fighter.invuln_timer = _remaining(fighter.invuln_timer, dt)
	if fighter._perfect_dodge_cd != 0.0:
		fighter._perfect_dodge_cd = _remaining(fighter._perfect_dodge_cd, dt)
	if fighter.hitstun_timer != 0.0:
		fighter.hitstun_timer = _remaining(fighter.hitstun_timer, dt)
	if fighter.silence_timer != 0.0:
		fighter.silence_timer = _remaining(fighter.silence_timer, dt)
	if fighter.status_popup_cooldown != 0.0:
		fighter.status_popup_cooldown = _remaining(fighter.status_popup_cooldown, dt)
	if fighter.overload_timer != 0.0:
		fighter.overload_timer = _remaining(fighter.overload_timer, dt)
	if fighter.shield_timer != 0.0:
		fighter.shield_timer = _remaining(fighter.shield_timer, dt)
	if fighter._shield_feedback_cd != 0.0:
		fighter._shield_feedback_cd = _remaining(fighter._shield_feedback_cd, dt)
	if fighter.deep_think_timer != 0.0:
		fighter.deep_think_timer = _remaining(fighter.deep_think_timer, dt)
	if fighter.brake_timer != 0.0:
		fighter.brake_timer = _remaining(fighter.brake_timer, dt)
	if fighter.takeoff_timer != 0.0:
		fighter.takeoff_timer = _remaining(fighter.takeoff_timer, dt)
	if fighter.landing_timer != 0.0:
		fighter.landing_timer = _remaining(fighter.landing_timer, dt)
	if fighter.start_dust_cooldown != 0.0:
		fighter.start_dust_cooldown = _remaining(fighter.start_dust_cooldown, dt)
	if fighter.dodge_recovery_timer != 0.0:
		fighter.dodge_recovery_timer = _remaining(fighter.dodge_recovery_timer, dt)
	if fighter._dodge_invulnerable and fighter.invuln_timer <= 0.0:
		fighter._dodge_invulnerable = false
	HitRules.tick_reaction(fighter, dt)

	if fighter.attack_step > 0:
		if fighter.hitstun_timer > 0.0 or fighter.state_name == "hit":
			FighterController.FighterMelee._close_swing(fighter, true)
		elif fighter.state_name != "attack":
			# 闪避、跳跃或远端事件可能直接切换状态，保留取消方已经开启的续段窗口。
			if fighter.attack_duration > 0.0:
				FighterController.FighterMelee._close_swing(fighter, false)
			fighter.attack_combo_window = _remaining(fighter.attack_combo_window, dt)
			if fighter.attack_combo_window <= 0.0:
				fighter.attack_step = 0
	if fighter.combo_decay > 0.0:
		fighter.combo_decay = _remaining(fighter.combo_decay, dt)
		if fighter.combo_decay <= 0.0:
			fighter.combo_count = 0
			fighter.combo_changed.emit(0)

static func update_domain_billing(fighter: FighterController, dt: float) -> void:
	var flat_speed: float = Vector2(fighter.velocity.x, fighter.velocity.z).length()
	if not fighter._is_domain_debuff_live(CombatIds.CHAR_WHALE) or flat_speed <= 0.8 or fighter.is_dead:
		fighter.domain_billing_acc = 0.0
		return
	var speed_factor: float = flat_speed / maxf(fighter.move_speed, 0.01)
	fighter.domain_billing_acc += dt * speed_factor
	while fighter.domain_billing_acc >= 0.35 and not fighter.is_dead:
		fighter.domain_billing_acc -= 0.35
		take_domain_drain(fighter, 6.0, 4.0)

static func collect_pickup(fighter: FighterController, kind: String, amount: float) -> void:
	if fighter.is_dead:
		return
	# 联机局内仅房主权威结算拾取并同步给全员。
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return
	var msg := ""
	var col := Color(0.28, 0.82, 1.0)
	match kind:
		"hp":
			fighter.hp = minf(fighter.max_hp, fighter.hp + amount)
			fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
			msg = "+%d 生命!" % int(amount)
			col = Color(0.28, 0.96, 0.56)
			fighter.state_badge_changed.emit("生命 +%d" % int(amount), col)
		"ult":
			fighter.ult = minf(fighter.max_ult, fighter.ult + amount)
			if not fighter._pending_cast_refund.is_empty():
				# 前摇拾取的能量独立于技能收益，打断不能吞掉拾取物。
				fighter._pending_cast_refund["ult_before"] = minf(fighter.max_ult,
						float(fighter._pending_cast_refund["ult_before"]) + amount)
			fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
			msg = "+%d%% 能量!" % int(amount)
			col = Color(1.0, 0.84, 0.28)
			fighter.state_badge_changed.emit("能量 +%d%%" % int(amount), col)
		_:
			fighter.mp = minf(fighter.max_mp, fighter.mp + amount)
			fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
			msg = "+%d 法力!" % int(amount)
			fighter.state_badge_changed.emit("法力 +%d" % int(amount), col)
	if is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_status_text"):
		fighter.arena_ref.spawn_status_text(fighter.global_position, msg, col)
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.multiplayer.get_peers().is_empty():
		fighter.rpc("_rpc_apply_auth_vitals", fighter.hp, fighter.mp, fighter.ult, fighter.is_dead, fighter.silence_timer, fighter.overload_timer, msg, col)

static func show_combat_status(fighter: FighterController, message: String, tint: Color,
		use_shared_cooldown: bool = true) -> void:
	if (fighter.status_popup_cooldown > 0.0 or not is_instance_valid(fighter.arena_ref)
			or not fighter.arena_ref.has_method("spawn_status_text")):
		return
	if use_shared_cooldown:
		fighter.status_popup_cooldown = 0.75
	fighter.arena_ref.spawn_status_text(fighter.global_position, message, tint)

# 闪避无敌比动作略长，领域无敌不触发奖励。
static func blocks_hit(fighter: FighterController, attacker: Node) -> bool:
	if fighter.invuln_timer <= 0.0:
		return false
	if fighter._dodge_invulnerable and not fighter.is_dead and fighter._perfect_dodge_cd <= 0.0:
		if attacker is FighterController and GameState.are_allies(fighter.team_id, attacker.team_id, GameState.match_format):
			return true
		on_perfect_dodge(fighter, attacker)
	return true

static func on_perfect_dodge(fighter: FighterController, _attacker: Node) -> void:
	fighter._perfect_dodge_cd = 1.0
	fighter._perfect_trail = 0.45
	fighter._spawn_dodge_ghost()
	fighter.mp = minf(fighter.max_mp, fighter.mp + 18.0)
	fighter.ult = minf(fighter.max_ult, fighter.ult + 10.0)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	fighter._flash_body(0.45, Color("#30efff"), 2.4)
	if is_instance_valid(fighter.arena_ref):
		var gold: Color = Color("#ffda65")
		if fighter.arena_ref.has_method("spawn_status_text"):
			fighter.arena_ref.spawn_status_text(fighter.global_position, "极限闪避!", gold)
		elif fighter.arena_ref.has_method("spawn_status_popup"):
			fighter.arena_ref.spawn_status_popup(fighter.global_position, "极限闪避!", gold)
		if fighter.arena_ref is Node3D:
			StageProps.spawn_ring(fighter.arena_ref as Node3D, fighter.global_position + Vector3(0, 0.14, 0),
				Color(0.24, 0.92, 1.0, 0.85), 0.45, 2.55, 0.24, Vector3.ZERO, 0.08, Color(1.0, 0.84, 0.36, 0.72))
		if fighter.arena_ref.has_method("on_fighter_perfect_dodge"):
			fighter.arena_ref.on_fighter_perfect_dodge(fighter)
	AudioManager.play_perfect_dodge()
	fighter._vibrate_mobile(20)

## 返回本次是否实际扣血。训练木桩可能在 hp_changed 回调中立即补满，不能事后比较血量。
static func take_hit(fighter: FighterController, amount: float, impulse: Vector3, heavy: bool,
		attacker: Node, silence_dur: float = 0.0, melee: Dictionary = {}) -> bool:
	if fighter.is_dead or fighter.is_queued_for_deletion() or not is_finite(amount) or amount < 0.0:
		return false
	# 联机局内所有伤害、受击状态与死亡均由房主权威结算后可靠广播，杜绝双端分裂结局与幽灵 AI。
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return false
	if attacker != null and attacker != fighter and attacker is FighterController:
		if GameState.are_allies(fighter.team_id, (attacker as FighterController).team_id, GameState.match_format):
			return false
	if blocks_hit(fighter, attacker):
		return false
	var damage_mul: float = 0.65 if fighter.domain_buff_id == CombatIds.CHAR_CLAUDE else 1.0
	if fighter.shield_timer > 0.0:
		damage_mul = minf(damage_mul, 0.25)
	var final_dmg: float = amount * damage_mul
	if (is_instance_valid(attacker) and is_instance_valid(fighter.arena_ref)
			and fighter.arena_ref.has_method("report_clash_damage")):
		fighter.arena_ref.report_clash_damage(attacker, final_dmg)
	var hp_before: float = fighter.hp
	fighter.hp = maxf(0.0, fighter.hp - final_dmg)
	var damage_dealt: float = maxf(0.0, hp_before - fighter.hp)
	if attacker is FighterController and attacker != fighter:
		attacker.total_damage_dealt += damage_dealt
	fighter.ult = minf(fighter.max_ult, fighter.ult + final_dmg * 0.09)
	if silence_dur > 0.0:
		fighter.silence_timer = maxf(fighter.silence_timer, silence_dur)
		show_combat_status(fighter, "封禁!", Color("#ff3455"))
		fighter.state_badge_changed.emit("封禁中！", Color(1.0, 0.16, 0.22))
	# 弹体只传递施法者和原始伤害，使用领域落星的同一常量区分普通星弹。
	elif (attacker is FighterController and attacker.char_id == CombatIds.CHAR_GEMINI
			and is_equal_approx(amount, ArenaMain.GEMINI_DOMAIN_STAR_DAMAGE)):
		show_combat_status(fighter, "星阵落击!", Color("#c28aff"))
	# 受击类型解析：显式 hit_kind（melee 元数据）优先，否则按 heavy/knockup/距离/护盾/致死智能推断。
	if not impulse.is_finite():
		impulse = Vector3.ZERO
	var flat_dir: Vector3 = fighter._unit_or(Vector3(impulse.x, 0.0, impulse.z), Vector3.ZERO)
	var local_hit: Vector3 = fighter.global_basis.transposed() * flat_dir
	var attacker_dist: float = 999.0
	if attacker is Node3D and attacker != fighter:
		attacker_dist = fighter.global_position.distance_to((attacker as Node3D).global_position)
	var lethal_hint: bool = fighter.hp <= 0.0
	var hit_kind: String = Feel.infer_hit_kind(str(melee.get("hit_kind", "")), heavy, impulse.y,
			Vector2(impulse.x, impulse.z).length(), fighter.shield_timer > 0.0, fighter.is_on_floor(),
			lethal_hint, attacker_dist)
	var prof: Dictionary = Feel.get_hit_kind_profile(hit_kind)
	var reaction: Dictionary = HitRules.resolve_reaction(hit_kind, heavy, amount, impulse,
			attacker, fighter, attacker_dist, fighter.shield_timer > 0.0, fighter.is_on_floor(), lethal_hint, melee)

	if fighter.shield_timer > 0.0 and final_dmg > 0.0:
		fighter._flash_body(0.11, Color(0.56, 0.95, 1.0), 1.55)
		if fighter._shield_feedback_cd <= 0.0:
			fighter._shield_feedback_cd = 0.45
			if is_instance_valid(fighter.arena_ref) and fighter.arena_ref is Node3D:
				StageProps.spawn_ring(fighter.arena_ref as Node3D, fighter.global_position + Vector3(0, 1.05, 0),
					Color(0.56, 0.95, 1.0, 0.9), 0.42, 1.18, 0.16)
			AudioManager.play("shield", -3.5, 0.08)
			if silence_dur <= 0.0:
				# 护盾提示不占用后续封禁等状态的冷却。
				show_combat_status(fighter, "护盾减伤", Color("#78F2FF"), false)
		# 格挡：稳住下盘的轻微后滑阻挡姿态，不失衡大仰。
		fighter.spring_pitch_vel = fighter.spring_pitch_vel * 0.5 + local_hit.z * float(prof["pitch"])
		fighter.spring_roll_vel = fighter.spring_roll_vel * 0.5 - local_hit.x * float(prof["roll"])
		if fighter._skeleton_rig != null:
			fighter._skeleton_rig.note_hit(hit_kind, local_hit, false)
		HitRules.record_reaction(fighter, reaction)
	else:
		var strength: float = float(melee.get("flash_strength", float(prof["flash_strength"])))
		var duration: float = float(melee.get("flash_duration", float(prof["flash_duration"])))
		fighter._flash_body(duration, Color.WHITE, 0.6 + strength * 4.0)
	if melee.is_empty():
		fighter._spawn_directional_hit_sparks(impulse, bool(prof["spark_heavy"]))
	if heavy:
		fighter._vibrate_mobile(18)
	if is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_damage_text"):
		fighter.arena_ref.spawn_damage_text(fighter.global_position + Vector3(0, 2.05, 0),
				int(round(final_dmg)), heavy, silence_dur > 0.0)
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)

	# 训练木桩可能在 hp_changed 回调中立即补满：致死判定必须在信号之后读取，保留原契约。
	var will_die: bool = fighter.hp <= 0.0
	if fighter.state_name == "cast" and not fighter.cast_fired and (fighter.shield_timer <= 0.0 or fighter.silence_timer > 0.0):
		fighter._abort_cast(fighter.hp > 0.0)
	var net_impulse: Vector3 = impulse
	if fighter.shield_timer <= 0.0:
		if is_instance_valid(fighter.parkour) and (fighter.parkour.is_climbing or fighter.parkour.is_mantling):
			fighter.parkour.cancel_traversal()
		if fighter.state_name == "attack":
			fighter.attack_step = 0
			fighter.attack_combo_window = 0.0
		fighter._surge_pending = false
		fighter.remote_action_only = false
		var shaped_impulse: Vector3 = HitRules.shape_impulse(impulse, flat_dir, reaction, attacker, fighter)
		net_impulse = shaped_impulse
		fighter.velocity = shaped_impulse
		fighter.hit_direction = flat_dir
		fighter.state_name = "hit"
		if bool(reaction["is_knockdown"]) and not will_die:
			HitRules.apply_knockdown(fighter, reaction, shaped_impulse)
		else:
			fighter.hitstun_timer = float(reaction["hitstun"])
			fighter.hitstun_duration = fighter.hitstun_timer
			fighter.state_timer = fighter.hitstun_timer
			HitRules.record_reaction(fighter, reaction)
		fighter.cast_slot = ""
		fighter.brake_timer = 0.0
		var recoil: float = float(melee.get("knockback_feedback", 1.5 if heavy else 1.0))
		# 方向性弹簧冲量：正面(z>0)后仰、背后(z<0)前扑、左侧(x>0)右甩、右侧(x<0)左偏。
		fighter.spring_pitch_vel = fighter.spring_pitch_vel * 0.25 + local_hit.z * float(prof["pitch"]) * recoil
		fighter.spring_roll_vel = fighter.spring_roll_vel * 0.25 - local_hit.x * float(prof["roll"]) * recoil
		fighter.spring_yaw_vel = fighter.spring_yaw_vel * 0.25 + local_hit.x * float(prof["yaw"]) * recoil
		fighter.spring_y_vel += float(prof["lift"])
		fighter.spring_stretch = minf(fighter.spring_stretch, float(prof["stretch"]))
		fighter.spring_stretch_vel = float(prof["stretch_vel"])
		HitRules.apply_pose_spring(fighter, reaction, local_hit)
		if float(prof["dust"]) > 0.0:
			fighter._spawn_dust(fighter.global_position + Vector3(0, 0.06, 0), fighter._character_accent(), float(prof["dust"]))
		var hit_anim: String = str(prof["anim"])
		if not hit_anim.is_empty():
			fighter._play_anim(hit_anim, 0.035, float(prof["anim_speed"]), true)
		if fighter._skeleton_rig != null:
			fighter._skeleton_rig.note_hit(hit_kind, local_hit, heavy)

	# 种类化打击视觉：冲击波径向尘浪、KO 爆发环、灼烧火星。
	if is_instance_valid(fighter.arena_ref) and fighter.shield_timer <= 0.0:
		match hit_kind:
			Feel.HIT_KIND_SHOCKWAVE:
				if fighter.arena_ref.has_method("spawn_dust_ring"):
					fighter.arena_ref.spawn_dust_ring(fighter.global_position + Vector3(0, 0.1, 0), fighter._character_accent(), 2.2)
			Feel.HIT_KIND_KO:
				if fighter.arena_ref.has_method("spawn_shockwave"):
					fighter.arena_ref.spawn_shockwave(fighter.global_position + Vector3(0, 1.05, 0), fighter._character_accent(), 3.8, 0.3)
			Feel.HIT_KIND_BEAM:
				if fighter.arena_ref.has_method("spawn_fx_burst"):
					fighter.arena_ref.spawn_fx_burst(fighter.global_position + Vector3(0, 1.2, 0), fighter._character_accent(), 3, 0.12, 0.2)
	# 冲击波 / 致命一击的屏幕重震。
	if float(prof["shake"]) > 0.0 and is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("add_screen_shake"):
		fighter.arena_ref.add_screen_shake(float(prof["shake"]))

	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.multiplayer.get_peers().is_empty():
		var atk_slot: int = (attacker as FighterController).fighter_slot if attacker is FighterController else -1
		fighter.rpc("_rpc_apply_auth_hit", fighter.hp, fighter.mp, fighter.ult, int(round(final_dmg)),
				net_impulse, heavy, silence_dur, atk_slot, will_die, fighter.shield_timer > 0.0 and final_dmg > 0.0)
	if will_die:
		HitRules.clear_state(fighter, true)
		fighter._finish_ko()
	return damage_dealt > 0.0

static func take_domain_drain(fighter: FighterController, hp_dmg: float, mp_loss: float) -> void:
	if fighter.is_dead or fighter.invuln_timer > 0.0:
		return
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return
	if hp_dmg > 0.0 or (mp_loss > 0.0 and fighter.mp > 0.0):
		show_combat_status(fighter, "-Token!", Color("#39efff"))
	var hp_before: float = fighter.hp
	fighter.hp = maxf(0.0, fighter.hp - maxf(0.0, hp_dmg))
	if fighter.hp < hp_before and is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("get_domain_owner"):
		var caster: FighterController = fighter.arena_ref.get_domain_owner() as FighterController
		if (caster != null and caster != fighter
				and not GameState.are_allies(fighter.team_id, caster.team_id, GameState.match_format)):
			caster.total_damage_dealt += hp_before - fighter.hp
	fighter.mp = maxf(0.0, fighter.mp - maxf(0.0, mp_loss))
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	if hp_dmg > 0.0 and is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_damage_text"):
		fighter.arena_ref.spawn_damage_text(fighter.global_position + Vector3(0, 1.90, 0), int(round(hp_dmg)), false, false)
	var will_die: bool = fighter.hp <= 0.0
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.multiplayer.get_peers().is_empty():
		fighter.rpc("_rpc_apply_auth_vitals", fighter.hp, fighter.mp, fighter.ult, will_die,
				fighter.silence_timer, fighter.overload_timer, "-Token!" if hp_dmg > 0.0 else "", Color("#39efff"))
	if will_die:
		HitRules.clear_state(fighter, true)
		fighter._finish_ko()

static func apply_overload(fighter: FighterController, dur: float) -> void:
	fighter.overload_timer = maxf(fighter.overload_timer, dur)
	fighter.state_badge_changed.emit("信息过载！", Color(0.45, 0.90, 1.0))
