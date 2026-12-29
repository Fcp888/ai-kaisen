extends RefCounted
## 按攻击进度推进蓄势、突进和命中。一次挥击可命中多名敌人，只结算一次连击和镜头反馈。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")

static func attack_duration(step: int) -> float:
	match step:
		1:
			return 0.42
		2:
			return 0.48
		3:
			return 0.56
		_:
			return 0.86

static func attack_lunge(step: int) -> float:
	match step:
		1:
			return 6.0
		2:
			return 8.4
		3:
			return 7.4
		_:
			return 9.0

static func update_attack(fighter: FighterController, dt: float) -> void:
	fighter.attack_elapsed += dt
	fighter.state_timer = maxf(0.0, fighter.attack_duration - fighter.attack_elapsed)
	var p: float = clampf(fighter.attack_elapsed / maxf(fighter.attack_duration, 0.01), 0.0, 1.0)
	var fwd: Vector3 = -fighter.global_transform.basis.z
	var flat: Vector3 = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)

	if p < 0.24:
		flat = flat.move_toward(-fwd * 0.85, 20.0 * dt)
	elif p < 0.52:
		if not fighter.attack_active_started:
			begin_attack_active(fighter)
		var active_p: float = smoothstep(0.24, 0.52, p)
		var lunge: float = attack_lunge(fighter.attack_step) * lerpf(1.0, 0.38, active_p)
		flat = fwd * lunge
		if fighter.attack_step == 3:
			flat += fighter.global_transform.basis.x * sin(active_p * PI) * 2.2
	else:
		flat = flat.move_toward(fwd * 0.65, 20.0 * dt)

	fighter.velocity.x = flat.x
	fighter.velocity.z = flat.z
	if not fighter.attack_hit_done and p >= 0.34:
		fighter.attack_hit_done = true
		if not fighter.remote_action_only:
			resolve_melee_hit(fighter)
			if fighter.state_name != "attack":
				return  # 散热核心反击或 KO 已接管动作，不能再播回攻击片段。

	fighter._play_attack_anim(p)
	if p >= 1.0:
		fighter.state_name = "idle"
		fighter.state_timer = 0.0
		fighter.attack_combo_window = 0.72
		fighter.remote_action_only = false
		fighter.spring_pitch_vel += 0.65

static func begin_attack_active(fighter: FighterController) -> void:
	fighter.attack_active_started = true
	fighter.spring_pitch_vel -= 2.0
	fighter.spring_stretch_vel += 1.9
	var fwd: Vector3 = -fighter.global_transform.basis.z
	if fighter.attack_step == 4 and not fighter.remote_action_only:
		fighter.velocity.y = maxf(fighter.velocity.y, 5.8)
		fighter.spring_y_vel += 1.8
	AudioManager.play("whoosh_heavy" if fighter.attack_step >= 3 else "whoosh_light", 0.0 if fighter.attack_step < 4 else 1.5)
	if fighter.arena_ref != null and fighter.arena_ref.has_method("spawn_slash_arc"):
		fighter.arena_ref.spawn_slash_arc(fighter.global_position + Vector3(0, 1.05, 0) + fwd * 1.15,
				fighter.rotation.y, fighter._character_accent(), fighter.attack_step >= 3)

static func resolve_melee_hit(fighter: FighterController) -> void:
	fighter._training_release_frame = Engine.get_physics_frames()
	var reach: float = 3.45 if fighter.attack_step == 4 else 2.85
	var fwd: Vector3 = -fighter.global_transform.basis.z
	var dmg: float = 42.0 if fighter.attack_step == 1 else (
			54.0 if fighter.attack_step == 2 else (68.0 if fighter.attack_step == 3 else 98.0))
	if fighter.deep_think_timer > 0.0:
		dmg *= 1.3
	if fighter.domain_buff_id == CombatIds.CHAR_WHALE:
		dmg *= 1.20
	var builder: Node = fighter.arena_ref.get("arena_builder") if is_instance_valid(fighter.arena_ref) else null
	if is_instance_valid(builder) and builder.has_method("query_hit_destructibles"):
		builder.query_hit_destructibles(fighter.global_position + fwd * 1.55 + Vector3(0, 1.0, 0), 1.85, dmg)
		if fighter.is_dead or fighter.is_queued_for_deletion() or fighter.hitstun_timer > 0.0:
			return
	var hit_any: bool = false
	var p: Dictionary = Feel.get_melee_profile(fighter.attack_step)
	# 第 4 段终结重击走 heavy_finisher，1~3 段平 A 走 light_slash，让受击反应按段差异化。
	p["hit_kind"] = Feel.HIT_KIND_HEAVY if fighter.attack_step == 4 else Feel.HIT_KIND_LIGHT
	var palette: Dictionary = Feel.get_accent_pair(fighter.char_id)
	var my_chest: Vector3 = fighter.global_position + Vector3(0, 1.05, 0)
	for cand in fighter._combat_targets():
		var foe: FighterController = cand as FighterController
		if not fighter._is_live_enemy(foe) or fighter.global_position.distance_squared_to(foe.global_position) > reach * reach:
			continue
		# 视线通过后再由 take_hit 统一判定闪避，隔墙挥空不给奖励。
		if not fighter._has_melee_los(my_chest, foe.global_position + Vector3(0, 1.05, 0), foe):
			continue
		var kb: Vector3 = fwd * (4.5 if fighter.attack_step < 3 else (
				7.5 if fighter.attack_step == 3 else 13.5)) + Vector3(0, 1.0 if fighter.attack_step < 4 else 5.2, 0)
		if not foe.take_hit(dmg, kb, fighter.attack_step >= 3, fighter, 0.0, p):
			continue
		if is_instance_valid(fighter.arena_ref) and is_instance_valid(foe):
			# 一次横扫只推一次镜头，每名被命中的对手都要顿帧。
			fighter.arena_ref.trigger_local_hitstop(fighter, foe, p)
			var hit_dir: Vector3 = Feel.safe_hit_dir(fighter.global_position, foe.global_position, fwd)
			fighter.arena_ref.spawn_combat_burst(foe.global_position + Vector3.UP * 1.05, hit_dir,
				palette.primary, palette.core, p.ring_scale, p.ring_count, p.spark_count, fighter.attack_step == 4)
			if not hit_any:
				fighter.arena_ref.trigger_camera_punch(hit_dir, p.shake, p.fov_kick)
		hit_any = true
	if hit_any:
		fighter.ult = minf(fighter.max_ult, fighter.ult + (7.5 if fighter.attack_step < 4 else 14.0))
		fighter.mp = minf(fighter.max_mp, fighter.mp + 6.0)
		fighter.combo_count += 1
		fighter.max_combo_reached = maxi(fighter.max_combo_reached, fighter.combo_count)
		fighter.combo_decay = 3.2
		fighter.combo_changed.emit(fighter.combo_count)
		fighter._play_sfx("hit_heavy" if fighter.attack_step >= 3 else "hit_light", p.sfx_pitch, p.sfx_db)
		# 本地玩家差异化震动：轻击 10ms，重击/第4段终结 24ms
		fighter._vibrate_mobile(24 if fighter.attack_step >= 3 else 10)
