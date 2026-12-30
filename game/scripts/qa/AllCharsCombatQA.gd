extends "res://scripts/qa/AllCharsQaHitChecks.gd"
## 按正式角色与场地目录跑全量技能回归，另测每张图的七档 AI 掩体判定。
## 覆盖所有组合的 Q/E/R/F 施法、施法后物理帧推进、场地结构完整性与 p2 边界，以及 F 领域激活。

const STAGES: Array[String] = StageCatalog.STAGE_ORDER
const CHARS: Array = GameState.CHAR_ORDER
const BASIC_WAIT_FRAMES: Dictionary = {"Q": 38, "E": 45, "R": 42}
const F_WAIT_FRAMES: int = 132

var _matrix_size: int = STAGES.size() * CHARS.size()
var _watchdog_msec: int = STAGES.size() * CHARS.size() * 12000
var _finished: bool = false
var _started_msec: int = 0
var _passed_combos: int = 0
var _passed_skills: int = 0
var _passed_ai_stages: int = 0
var _orphan_baseline: int = 0

func _ready() -> void:
	_started_msec = Time.get_ticks_msec()
	call_deferred("_run_matrix")

func _process(_delta: float) -> void:
	if _finished:
		return
	if Time.get_ticks_msec() - _started_msec >= _watchdog_msec:
		_finished = true
		printerr("[MATRIX] watchdog timeout after %d ms" % _watchdog_msec)
		_stop_audio_now()
		print("ALL_CHARS_COMBAT_QA=FAIL (total=%d/%d skills=%d)" % [_passed_combos, _matrix_size, _passed_skills])
		get_tree().quit(1)

func _run_matrix() -> void:
	NetworkManager.close_connection()
	await get_tree().process_frame
	_orphan_baseline = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var packed: PackedScene = load("res://scenes/Arena.tscn") as PackedScene
	if packed == null:
		await _finish_qa()
		return

	# 受击反馈专项：多类型 hit_kind 区分度 + 四方向符号 + 旧调用推断 + 连招恢复。
	await _hit_reaction_suite(packed)

	for stage_id: String in STAGES:
		for char_id: String in CHARS:
			var arena: ArenaMain = await _spawn_training_arena(packed, stage_id, char_id)
			var q_ok: bool = false
			var e_ok: bool = false
			var r_ok: bool = false
			var f_skill_ok: bool = false
			var f_domain_ok: bool = false

			if arena != null and is_instance_valid(arena) and arena.p1 != null and arena.p2 != null:
				await _advance_frames(arena, 3)
				if char_id == CHARS[0] and _check_ai_cover(arena):
					_passed_ai_stages += 1
				var home1: Vector3 = arena.p1.global_position
				var flat_to_center: Vector3 = Vector3(-home1.x, 0.0, -home1.z)
				if flat_to_center.length_squared() < 0.01:
					flat_to_center = Vector3.FORWARD
				var home2: Vector3 = Vector3(home1.x, 0.0, home1.z) + flat_to_center.normalized() * 7.0
				home2.y = 0.15
				# 中央有高台时，沿出生点侧向找同距空地，避免把木桩传送进建筑。
				if not arena._is_training_point_clear(home2, arena.get_arena_radius()):
					home2 = arena.p2.global_position
					for angle: float in [PI * 0.5, -PI * 0.5, PI]:
						var candidate: Vector3 = home1 + flat_to_center.normalized().rotated(Vector3.UP, angle) * 7.0
						if arena._is_training_point_clear(candidate, arena.get_arena_radius()):
							home2 = candidate
							break

				# 位移先测，防止上一发追踪弹残留，被误判成突进伤害。
				if _mobility_only(arena.p1, "E"):
					e_ok = await _exercise_basic_skill(arena, "E", home1, home1.lerp(home2, 0.55), stage_id)
					q_ok = await _exercise_basic_skill(arena, "Q", home1, home2, stage_id)
				else:
					q_ok = await _exercise_basic_skill(arena, "Q", home1, home2, stage_id)
					e_ok = await _exercise_basic_skill(arena, "E", home1, home2, stage_id)
				r_ok = await _exercise_basic_skill(arena, "R", home1, home2, stage_id)
				var f_res: Array = await _exercise_domain(arena, home1, home2, stage_id)
				f_skill_ok = bool(f_res[0])
				f_domain_ok = bool(f_res[1])

			var combo_ok: bool = q_ok and e_ok and r_ok and f_skill_ok and f_domain_ok
			if combo_ok:
				_passed_combos += 1
			_passed_skills += (1 if q_ok else 0) + (1 if e_ok else 0) + (1 if r_ok else 0) + (1 if f_skill_ok and f_domain_ok else 0)
			print("[MATRIX] stage=%s char=%s Q=%s E=%s R=%s F_domain=%s %s" % [
				stage_id, char_id,
				"OK" if q_ok else "FAIL",
				"OK" if e_ok else "FAIL",
				"OK" if r_ok else "FAIL",
				"true" if f_domain_ok else "false",
				"OK" if combo_ok else "FAIL",
			])
			await _cleanup_arena(arena)

	await _finish_qa()

func _spawn_training_arena(packed: PackedScene, stage_id: String, char_id: String) -> ArenaMain:
	NetworkManager.close_connection()
	GameState.sync_lan_peers({}, 1)
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.reset_training_options()
	GameState.training_infinite_mp = false
	GameState.selected_stage_id = stage_id
	GameState.local_char_id = char_id
	GameState.remote_char_id = CHARS[(CHARS.find(char_id) + 1) % CHARS.size()]

	var arena: ArenaMain = packed.instantiate() as ArenaMain
	if arena == null:
		return null
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	if arena.p1 != null and arena.p2 != null:
		arena.match_state = "fighting"
		arena.intro_timer = 0.0
	return arena

func _mobility_only(p: FighterController, slot: String) -> bool:
	return bool(p.char_info.skills[slot].get("mobility_only", false))

func _exercise_basic_skill(arena: ArenaMain, slot: String, home1: Vector3, home2: Vector3, stage_id: String) -> bool:
	var reasons: Array[String] = []
	var p1: FighterController = arena.p1 if arena != null and is_instance_valid(arena) else null
	var p2: FighterController = arena.p2 if arena != null and is_instance_valid(arena) else null
	if p1 == null or p2 == null:
		return false

	_reset_caster_for_skill(p1, p2, slot, home1, home2)
	var cinfo: Dictionary = GameState.get_char(p1.char_id)
	var skills: Dictionary = cinfo.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	if sdata.is_empty():
		return false
	var cost: float = float(sdata.get("cost", 0.0))
	var accepted: bool = p1.try_skill(slot)
	if not accepted:
		reasons.append("try_skill_false")
	var ring: Visuals.StatusRing = p1._fighter_ring as Visuals.StatusRing
	if not is_instance_valid(ring) or not is_instance_valid(ring.charge):
		reasons.append("no_cast_glow")
	if float(p1.cooldowns.get(slot, 0.0)) <= 0.0:
		reasons.append("cd_not_started")
	if absf(p1.mp - (200.0 - cost)) > 0.01:
		reasons.append("mp_cost_mismatch")

	var wait_frames: int = int(BASIC_WAIT_FRAMES.get(slot, 45))
	var lost_hp: float = await _advance_frames(arena, wait_frames)
	if is_instance_valid(ring) and is_instance_valid(ring.charge):
		reasons.append("cast_glow_not_released")
	if _mobility_only(p1, slot) and (lost_hp > 0.0 or p1.global_position.distance_to(home1) < 1.0):
		reasons.append("mobility_damage_or_no_travel")

	if not _arena_and_boundary_ok(arena, stage_id, false):
		reasons.append("arena_or_boundary_check")
	if arena != null and is_instance_valid(arena) and arena.p1 != null and arena.p1.state_name == "cast":
		reasons.append("cast_still_busy")
	if arena != null and is_instance_valid(arena) and arena.is_domain_active():
		reasons.append("unexpected_domain_active")

	if not reasons.is_empty():
		print("[MATRIX] detail stage=%s char=%s skill=%s reason=%s" % [stage_id, p1.char_id, slot, ",".join(reasons)])
		return false
	return true

func _exercise_domain(arena: ArenaMain, home1: Vector3, home2: Vector3, stage_id: String) -> Array:
	var reasons: Array[String] = []
	var p1: FighterController = arena.p1 if arena != null and is_instance_valid(arena) else null
	var p2: FighterController = arena.p2 if arena != null and is_instance_valid(arena) else null
	if p1 == null or p2 == null:
		return [false, false]

	_reset_caster_for_skill(p1, p2, "F", home1, home2)
	p1.ult = 100.0
	p1.mp = 200.0
	var accepted: bool = p1.try_skill("F")
	if not accepted:
		reasons.append("try_skill_F_false")
	if float(p1.cooldowns.get("F", 0.0)) <= 0.0:
		reasons.append("cd_F_not_started")
	if absf(p1.ult) > 0.01:
		reasons.append("ult_not_consumed")

	await _advance_frames(arena, F_WAIT_FRAMES)
	var domain_active: bool = arena != null and is_instance_valid(arena) and arena.is_domain_active()
	if not domain_active:
		reasons.append("is_domain_active_false")
	elif arena.get_domain_owner() != p1:
		reasons.append("domain_owner_mismatch")
	if not _arena_and_boundary_ok(arena, stage_id, true):
		reasons.append("arena_or_boundary_check")

	if not reasons.is_empty():
		var cid: String = p1.char_id if is_instance_valid(p1) else "unknown"
		print("[MATRIX] detail stage=%s char=%s skill=F reason=%s" % [stage_id, cid, ",".join(reasons)])
	return [reasons.is_empty() and domain_active, domain_active]

func _reset_caster_for_skill(p1: FighterController, p2: FighterController, slot: String, home1: Vector3, home2: Vector3) -> void:
	p1.global_position = home1
	p1.velocity = Vector3.ZERO
	p1.hp = p1.max_hp
	p1.mp = 200.0
	p1.ult = 100.0
	p1.cooldowns[slot] = 0.0
	p1.hitstun_timer = 0.0
	p1.silence_timer = 0.0
	p1.overload_timer = 0.0
	p1.invuln_timer = 5.0
	if p1.parkour != null:
		p1.parkour.is_climbing = false
		p1.parkour.is_mantling = false
	if p1.state_name not in ["idle", "run", "jump"]:
		p1.state_name = "idle"

	p2.global_position = home2
	p2.velocity = Vector3.ZERO
	p2.hp = p2.max_hp
	p2.is_dead = false
	p2.opponent = p1
	p1.opponent = p2
	p1.set_lock_on(true, false)

func _advance_frames(arena: ArenaMain, frame_count: int) -> float:
	var lost_hp: float = 0.0
	for _i: int in range(frame_count):
		await get_tree().physics_frame
		if arena == null or not is_instance_valid(arena):
			return INF
		var p1: FighterController = arena.p1
		var p2: FighterController = arena.p2
		# 隔离场地核心爆炸/残留弹体对本套施法的打断，同时让技能正常命中木桩走 take_hit 分支。
		if p1 != null and is_instance_valid(p1):
			p1.hp = p1.max_hp
			p1.invuln_timer = maxf(p1.invuln_timer, 2.0)
		if p2 != null and is_instance_valid(p2):
			lost_hp += maxf(0.0, p2.max_hp - p2.hp)
			p2.hp = p2.max_hp
			p2.hp_changed.emit(p2.hp, p2.max_hp)
	return lost_hp

func _arena_and_boundary_ok(arena: ArenaMain, stage_id: String, expect_domain: bool) -> bool:
	if arena == null or not is_instance_valid(arena) or not arena.is_inside_tree():
		return false
	if arena.arena_builder == null or not is_instance_valid(arena.arena_builder):
		return false
	if arena.arena_builder.current_stage_id != stage_id:
		return false
	var sroot: Node3D = arena.arena_builder.stage_root
	if sroot == null or not is_instance_valid(sroot) or not sroot.is_inside_tree():
		return false
	if arena.domain_overlay == null or not is_instance_valid(arena.domain_overlay) or arena.hud == null or arena.camera == null:
		return false

	var cfg: Dictionary = StageCatalog.get_stage(stage_id)
	var plats: Array = cfg.get("platforms", [])
	var pads: Array = cfg.get("jump_pads", [])
	if arena.arena_builder.platform_bodies.size() != plats.size():
		return false
	for body: StaticBody3D in arena.arena_builder.platform_bodies:
		if body == null or not is_instance_valid(body):
			return false
	if arena.arena_builder.get_updraft_pads().size() != pads.size():
		return false

	var p1: FighterController = arena.p1
	var p2: FighterController = arena.p2
	if p1 == null or p2 == null or not is_instance_valid(p1) or not is_instance_valid(p2):
		return false
	var radius_limit: float = float(arena.arena_builder.arena_radius)
	for f: FighterController in [p1, p2]:
		var pos: Vector3 = f.global_position
		if f.is_queued_for_deletion() or f.is_dead or not is_finite(f.hp) or f.hp <= 0.0 \
				or not pos.is_finite() or not f.velocity.is_finite() or not is_finite(f.mp) or not is_finite(f.ult) \
				or Vector2(pos.x, pos.z).length() > radius_limit or pos.y < -3.5 or pos.y > 45.0:
			return false
	if arena.is_domain_active() != expect_domain:
		return false
	return true

func _cleanup_arena(arena: ArenaMain) -> void:
	if arena != null and is_instance_valid(arena):
		_probes.append(weakref(arena))
		for f: FighterController in arena.fighters:
			if is_instance_valid(f):
				_probes.append(weakref(f))
				if is_instance_valid(f._fighter_ring):
					_probes.append(weakref(f._fighter_ring))
		for layer: Dictionary in arena.fx_particles:
			if layer.has("bound") and is_instance_valid(layer.node):
				_probes.append(weakref(layer.node))
		var old: Node = arena
		if old.get_parent() != null:
			old.get_parent().remove_child(old)
		old.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	var remaining: int = 0
	for probe: WeakRef in _probes:
		if probe.get_ref() != null:
			remaining += 1
	_check(remaining == 0, "arena teardown released %d probes, %d still live" % [_probes.size(), remaining])
	_probes.clear()

## 受击反馈专项回归：单场验证 hit_kind 区分度 + 四方向符号 + 旧调用推断，再逐角色验证连招/受击恢复。
func _hit_reaction_suite(packed: PackedScene) -> void:
	var arena: ArenaMain = await _spawn_training_arena(packed, STAGES[0], CHARS[0])
	if arena != null and is_instance_valid(arena) and arena.p1 != null and arena.p2 != null:
		await _advance_frames(arena, 3)
		for _i: int in 36:
			if arena.p2.is_on_floor():
				break
			await get_tree().physics_frame
		_check(arena.p2.is_on_floor(), "grounded heavy finisher fixture")
		_assert_hit_kinds(arena.p1, arena.p2)
		_assert_projectile_feedback(arena)
		await _assert_visual_reset(arena)
		_assert_ko_and_exit(arena)
	else:
		_check(false, "hit feedback fixture spawned")
	await _cleanup_arena(arena)
	_check(_observed_kinds.size() == 8, "all eight hit kinds produced their own mesh")
	for char_id: String in CHARS:
		arena = await _spawn_training_arena(packed, STAGES[0], char_id)
		if arena == null or not is_instance_valid(arena) or arena.p1 == null or arena.p2 == null:
			_check(false, "%s recovery fixture spawned" % char_id)
			await _cleanup_arena(arena)
			continue
		await _advance_frames(arena, 3)
		await _assert_combo_recovery(arena, arena.p1, arena.p2)
		await _cleanup_arena(arena)

func _assert_combo_recovery(arena: ArenaMain, p1: FighterController, p2: FighterController) -> void:
	p1.reset_for_new_round(p1.global_position, p2.global_position)
	p1.hp = p1.max_hp
	p1.attack_step = 0
	var chain_ok: bool = true
	for expected_step: int in range(1, 5):
		if not p1.try_attack():
			chain_ok = false
			break
		if p1.attack_step != expected_step:
			chain_ok = false
		# 推进到超过最长一段的 62% 取消窗口，让下一段可衔接。
		await _advance_frames(arena, 34)
	# 等第 4 段终结收招。
	await _advance_frames(arena, 30)
	chain_ok = chain_ok and p1.state_name in ["idle", "run", "jump"]
	p1.reset_for_new_round(p1.global_position, p2.global_position)
	p1.take_hit(30.0, Vector3(0.0, 0.3, 3.0), false, p2)
	var hit_ok: bool = p1.state_name == "hit" and p1.hitstun_timer > 0.0
	await _advance_frames(arena, 40)
	hit_ok = hit_ok and p1.state_name in ["idle", "run", "jump"] and p1.hitstun_timer <= 0.0
	hit_ok = hit_ok and is_finite(p1.spring_pitch) and is_finite(p1.spring_roll) \
		and is_finite(p1.velocity.x) and is_finite(p1.velocity.z)
	_check(chain_ok and hit_ok, "%s 4-step combo completes and post-hit recovers cleanly" % p1.char_id)

func _check_ai_cover(arena: ArenaMain) -> bool:
	if arena == null or not is_instance_valid(arena) or not is_instance_valid(arena.p1) or not is_instance_valid(arena.p2):
		return false
	var ai: FighterAI = arena.p2_ai
	if ai == null or not is_instance_valid(ai):
		return false
	var orig_diff: int = ai.difficulty
	var tiers: int = GameState.AI_DIFFICULTY_MAX + 1
	var ok: bool = tiers >= 7
	for diff: int in range(tiers):
		ai.setup(arena.p2, diff)
		ai._op = arena.p1
		ai._update_geometry()
		var sight: Dictionary = ai._query_shot_sight(false)
		if not sight.has("blocked"):
			ok = false
			break
	ai._obstacle_strafe_timer = 0.0
	ai._begin_obstacle_strafe({"blocked": true, "clear_side": 1})
	if ai._obstacle_strafe_timer <= 0.0 or absf(ai._obstacle_strafe_side) < 0.5:
		ok = false
	ai.setup(arena.p2, orig_diff)
	ai.reset_state()
	return ok

func _finish_qa() -> void:
	if _finished:
		return
	_finished = true
	NetworkManager.close_connection()
	_stop_audio_now()
	for _i: int in range(6):
		await get_tree().process_frame
	var audio_deadline: int = Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < audio_deadline:
		await get_tree().process_frame
	_stop_audio_now()
	GameState.mode = GameState.GameMode.VS_AI
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans <= _orphan_baseline, "no orphan node growth (%d -> %d)" % [_orphan_baseline, orphans])
	print("[FEEDBACK] kinds=%d/8 orphan_delta=%d" % [_observed_kinds.size(), orphans - _orphan_baseline])
	var all_ok: bool = _passed_combos == _matrix_size and _passed_skills == _matrix_size * 4 and _passed_ai_stages == STAGES.size() and _failures == 0
	print("ALL_CHARS_COMBAT_QA=%s (total=%d/%d skills=%d ai_stages=%d/%d checks=%d failures=%d)" % [
		"PASS" if all_ok else "FAIL", _passed_combos, _matrix_size, _passed_skills, _passed_ai_stages, STAGES.size(),
		_checks, _failures,
	])
	get_tree().quit(0 if all_ok else 1)

func _stop_audio_now() -> void:
	if AudioManager == null:
		return
	if AudioManager._fade != null and AudioManager._fade.is_valid():
		AudioManager._fade.kill()
	if AudioManager._duck != null and AudioManager._duck.is_valid():
		AudioManager._duck.kill()
	if AudioManager.bgm_player != null:
		AudioManager.bgm_player.stop()
		AudioManager.bgm_player.stream = null
	if AudioManager._outgoing != null:
		AudioManager._outgoing.stop()
		AudioManager._outgoing.stream = null
	for p: AudioStreamPlayer in AudioManager._players:
		if p != null:
			p.stop()
			p.stream = null
	AudioManager.current_bgm = ""
