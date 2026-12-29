extends Node
## 按正式角色与场地目录跑全量技能回归，另测每张图的七档 AI 掩体判定。
## 覆盖所有组合的 Q/E/R/F 施法、施法后物理帧推进、场地结构完整性与 p2 边界，以及 F 领域激活。

const STAGES := StageCatalog.STAGE_ORDER
const CHARS := GameState.CHAR_ORDER
const BASIC_WAIT_FRAMES := {"Q": 38, "E": 45, "R": 42}
const F_WAIT_FRAMES: int = 132
const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const Feedback = preload("res://scripts/arena/main/ArenaHitFeedback.gd")
const Visuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")
const STEP := 1.0 / 60.0

var _matrix_size: int = STAGES.size() * CHARS.size()
var _watchdog_msec: int = STAGES.size() * CHARS.size() * 12000
var _finished: bool = false
var _started_msec: int = 0
var _passed_combos: int = 0
var _passed_skills: int = 0
var _passed_ai_stages := 0
var _checks := 0
var _failures := 0
var _orphan_baseline: int = 0
var _probes: Array[WeakRef] = []
var _observed_kinds: Dictionary = {}

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("[AllCharsCombatQA] FAIL ", label)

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
				var flat_to_center := Vector3(-home1.x, 0.0, -home1.z)
				if flat_to_center.length_squared() < 0.01:
					flat_to_center = Vector3.FORWARD
				var home2: Vector3 = Vector3(home1.x, 0.0, home1.z) + flat_to_center.normalized() * 7.0
				home2.y = 0.15
				# 中央有高台时，沿出生点侧向找同距空地，避免把木桩传送进建筑。
				if not arena._is_training_point_clear(home2, arena.get_arena_radius()):
					home2 = arena.p2.global_position
					for angle in [PI * 0.5, -PI * 0.5, PI]:
						var candidate := home1 + flat_to_center.normalized().rotated(Vector3.UP, angle) * 7.0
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
	var lost_hp := await _advance_frames(arena, wait_frames)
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
	var lost_hp := 0.0
	for _i in range(frame_count):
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
	for body in arena.arena_builder.platform_bodies:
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
		var pos := f.global_position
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
		for _i in 36:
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

func _assert_hit_kinds(attacker: FighterController, victim: FighterController) -> void:
	var arena: ArenaMain = victim.arena_ref as ArenaMain
	var kinds := ["light_slash", "heavy_finisher", "projectile", "beam_tick", "shockwave", "guard_shield", "launch_air"]
	var hitstun := {}
	var anims := {}
	var pitch := {}
	for kind: String in kinds:
		_prepare_feedback(arena, attacker)
		victim.reset_for_new_round(victim.global_position, attacker.global_position)
		victim.shield_timer = 1.0 if kind == "guard_shield" else 0.0
		victim.hp = victim.max_hp
		victim.anim_cur = "Idle"
		var impulse := Vector3(0.0, 0.3, 3.0)
		if kind == "launch_air":
			impulse = Vector3(0.0, 6.0, 2.0)
		var applied: bool = victim.take_hit(30.0, impulse, kind in ["heavy_finisher", "shockwave", "launch_air"],
				attacker, 0.0, {"hit_kind": kind})
		_check(applied and victim.last_hit_kind == kind, kind + " accepted with correct reaction")
		arena._update_fx(0.0)
		_assert_dispatched(arena, attacker, victim, kind)
		hitstun[kind] = victim.hitstun_duration
		anims[kind] = victim.anim_cur
		pitch[kind] = victim.spring_pitch_vel
	var distinct: bool = hitstun["light_slash"] < hitstun["heavy_finisher"] and hitstun["heavy_finisher"] < hitstun["launch_air"]
	distinct = distinct and hitstun["shockwave"] > hitstun["heavy_finisher"]
	distinct = distinct and anims["light_slash"] == "Hit_Light" and anims["heavy_finisher"] == "Hit_Heavy"
	distinct = distinct and anims["beam_tick"] == "Idle"  # beam 不重播命中片，杜绝连跳鬼畜
	distinct = distinct and is_zero_approx(hitstun["guard_shield"])  # 格挡零硬直
	distinct = distinct and absf(pitch["shockwave"]) > absf(pitch["light_slash"])
	_check(distinct, "hit kinds produce distinguishable hitstun/anim/spring params")

	var profs := {}
	for kind in kinds:
		profs[kind] = CombatFeelConfig.get_hit_kind_profile(kind)
	var data_driven: bool = profs["light_slash"]["pitch"] != profs["heavy_finisher"]["pitch"] \
		and str(profs["beam_tick"]["anim"]) == "" and is_zero_approx(float(profs["guard_shield"]["hitstun"])) \
		and profs["launch_air"]["lift"] > profs["shockwave"]["lift"]
	_check(data_driven, "hit kind profiles are data-driven and mutually distinct")

	# 四方向受击：正面后仰 / 背后前扑 / 左甩右 / 右甩左。
	var front := _hit_spring_signs(victim, attacker, Vector3(0.0, 0.2, 1.0))
	var back := _hit_spring_signs(victim, attacker, Vector3(0.0, 0.2, -1.0))
	var left := _hit_spring_signs(victim, attacker, Vector3(1.0, 0.2, 0.0))
	var right := _hit_spring_signs(victim, attacker, Vector3(-1.0, 0.2, 0.0))
	_check(front["pitch"] > 0.0 and back["pitch"] < 0.0, "front hit leans backward / back hit leans forward")
	_check(left["roll"] < 0.0 and right["roll"] > 0.0, "left hit swings right / right hit swings left")
	# 叠加骨骼脉冲方向符号一致。
	var rig_front := _hit_rig_signs(victim, attacker, Vector3(0.0, 0.2, 1.0))
	var rig_back := _hit_rig_signs(victim, attacker, Vector3(0.0, 0.2, -1.0))
	_check(rig_front["pitch"] > 0.0 and rig_back["pitch"] < 0.0, "skeleton chest impulse flips sign front/back")

	# 未显式指定 hit_kind 的旧调用也能智能推断（弹幕 / 灼烧 / 冲击波）。
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(30.0, Vector3(0.0, 1.0, 4.0), false, attacker)
	var infer_proj := str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(12.0, Vector3(0.0, 0.2, 0.0), false, attacker)
	var infer_beam := str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(60.0, Vector3(0.0, 5.0, 0.0), true, attacker)
	var infer_shock := str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	_check(infer_proj == "projectile" and infer_beam == "beam_tick" and infer_shock == "shockwave",
		"legacy take_hit calls infer projectile/beam_tick/shockwave kinds")

func _prepare_feedback(arena: ArenaMain, attacker: FighterController) -> void:
	arena._clear_round_fx()
	arena._on_shake_changed(false)
	arena.screen_fx.clear_all()
	attacker.clear_local_hitstop()


func _count_motif(arena: ArenaMain, kind: String) -> int:
	var count: int = 0
	for layer: Dictionary in arena.fx_particles:
		if not layer.has("bound") or not ArenaMain._live(layer.node):
			continue
		var mesh: MeshInstance3D = layer.node as MeshInstance3D
		if mesh != null and mesh.mesh != null and mesh.mesh.resource_name == kind:
			count += 1
			_probes.append(weakref(mesh))
	return count


func _assert_dispatched(arena: ArenaMain, attacker: FighterController, victim: FighterController, kind: String) -> void:
	var p: Dictionary = Feedback.get_feedback_profile(kind)
	var drawn: int = _count_motif(arena, kind)
	_check(drawn == 1, kind + " spawned one matching impact layer")
	if drawn == 1:
		_observed_kinds[kind] = true
	_check(not victim.has_meta(Feedback.PENDING_HIT), kind + " resolved exactly once")
	var stops: bool = kind != "beam_tick"
	_check(attacker.is_local_hitstop_active() == stops and victim.is_local_hitstop_active() == (stops and not victim.is_dead)
			and is_zero_approx(arena.hitstop_timer), kind + " hitstop restricted to live participants")
	if stops:
		_check(is_equal_approx(attacker._local_hitstop_scale, float(p.local_time_scale)), kind + " local speed")
	_check(str(p.sfx) in AudioManager.SFX_LIST and is_finite(float(p.sfx_pitch))
			and float(p.sfx_pitch) > 0.0, kind + " valid audio cue and pitch")
	var chromatic: bool = "chromatic" in arena.screen_fx.get_active_effects()
	_check(chromatic == (kind == "heavy_finisher"), kind + " only heavy finisher requested black flash")
	if AudioManager.camera_shake_enabled:
		_check(is_equal_approx(arena._fov_peak, -float(p.fov_kick)), kind + " FOV strength")
		if kind == "shockwave":
			_check(arena._push.y < 0.0, "shockwave camera pulse points down")
		if kind == "launch_air":
			_check(arena._push.y > 0.0, "launch camera follows target upward")
	if kind == "beam_tick":
		_check(arena.fx_particles.size() == 1 and arena.shockwaves.is_empty() and arena._push.is_zero_approx()
				and is_instance_valid(victim._hit_light) and victim._hit_light.light_energy <= 0.43,
				"burn has one dim layer, no splash, stop or camera motion")
	if kind == "guard_shield":
		_check(victim._hit_light.light_color.b > victim._hit_light.light_color.r
				and is_zero_approx(victim.hitstun_timer), "guard keeps cyan body light and zero hitstun")


func _assert_projectile_feedback(arena: ArenaMain) -> void:
	var a: FighterController = arena.p1
	var b: FighterController = arena.p2
	var home: Vector3 = b.global_position
	var source: Vector3 = a.global_position
	_prepare_feedback(arena, a)
	b.reset_for_new_round(home, source)
	# 故意给普通球不同于默认值的 beam_tick，不能只检查 setup 字段。
	var bolt: Projectile = arena.spawn_projectile({"type": "orb", "owner": a, "arena": arena,
			"pos": home + Vector3.UP * 0.95, "dir": Vector3.RIGHT, "speed": 0.0,
			"damage": 9.0, "hit_kind": "beam_tick"})
	_check(ArenaMain._live(bolt) and bolt.hit_kind == "beam_tick", "explicit type crossed projectile factory")
	if ArenaMain._live(bolt):
		_probes.append(weakref(bolt))
		bolt._hit_fighters(arena.get_world_3d(), bolt.global_position)
		_check(bolt.is_queued_for_deletion() and b.hp == b.max_hp - 9.0 and b.last_hit_kind == "beam_tick"
				and b._skeleton_rig.get_last_hit_reaction().kind == "beam_tick",
				"real projectile contact applied explicit type to vitals and skeleton")
		arena._update_fx(0.0)
		_assert_dispatched(arena, a, b, "beam_tick")
		for i in 8:
			arena.trigger_local_hitstop(a, b, {"hit_kind": "beam_tick", "black_flash_crit": true,
					"local_hitstop": 0.1, "shake": 1.0})
		_check(arena.fx_particles.size() <= 2 and arena.shockwaves.is_empty() and not a.is_local_hitstop_active()
				and not b.is_local_hitstop_active() and arena.screen_fx.get_active_effects().is_empty(),
				"burst of beam ticks is bounded and cannot inherit a critical stop")
	for entry: Array in [["orb", "projectile"], ["vortex", "beam_tick"], ["giant_whale", "shockwave"],
			["fengjin", "shockwave"], ["gemini_super_star", "heavy_finisher"], ["gemini_star", "projectile"]]:
		var shot: Projectile = arena.spawn_projectile({"type": entry[0], "owner": a, "arena": arena,
				"pos": home + Vector3.UP, "dir": Vector3.DOWN, "hit_kind": "invalid"})
		_check(ArenaMain._live(shot) and shot.hit_kind == entry[1], str(entry[0]) + " fallback type")
		if ArenaMain._live(shot):
			shot.queue_free()
	_prepare_feedback(arena, a)
	b.reset_for_new_round(home, source)
	b.shield_timer = 1.0
	var heavy: Projectile = arena.spawn_projectile({"type": "orb", "owner": a, "arena": arena,
			"pos": home + Vector3.UP, "damage": 20.0, "hit_kind": "heavy_finisher"})
	if ArenaMain._live(heavy):
		heavy._on_hit(b)
		arena._update_fx(0.0)
		_check(b.hp == b.max_hp - 5.0 and b.last_hit_kind == "guard_shield"
				and _count_motif(arena, "heavy_finisher") == 0, "guard overrides explicit heavy and quarter damage survives")
		_assert_dispatched(arena, a, b, "guard_shield")
		heavy.queue_free()
	else:
		_check(false, "guard projectile fixture spawned")
	_prepare_feedback(arena, a)
	b.reset_for_new_round(home, source)
	a.reset_for_new_round(source, home)


func _assert_visual_reset(arena: ArenaMain) -> void:
	var f: FighterController = arena.p2
	var a: FighterController = arena.p1
	var ring: Visuals.StatusRing = f._fighter_ring as Visuals.StatusRing
	if not is_instance_valid(ring):
		_check(false, "status ring missing")
		return
	var mat: StandardMaterial3D = ring.material_override as StandardMaterial3D
	var other: StandardMaterial3D = a._fighter_ring.material_override as StandardMaterial3D
	var original: Color = mat.albedo_color
	var untouched: Color = other.albedo_color
	f.hp = f.max_hp * 0.26
	f.combo_count = 4
	f._update_visual_status(STEP)
	_check(not ring.warning and not is_instance_valid(ring.aura), "26% HP and 4 hits stay neutral")
	f.hp = f.max_hp * 0.25
	f.combo_count = 5
	f._update_visual_status(0.16)
	var first: float = ring.combo_glow
	var tint: Color = mat.albedo_color
	_check(ring.warning and is_instance_valid(ring.aura) and first > 0.0, "25% warning and 5-hit aura coexist")
	f.combo_count = 10
	f._update_visual_status(0.18)
	_check(ring.combo_glow > first and not mat.albedo_color.is_equal_approx(tint)
			and not mat.albedo_color.is_equal_approx(original), "10-hit glow intensifies while warning pulses")
	_check(other != mat and other.albedo_color.is_equal_approx(untouched), "fighter materials are private")
	f._dodge_invulnerable = true
	f.invuln_timer = 0.3
	f.dodge_dir = Vector3.RIGHT
	var hp_before: float = f.hp
	var hit: bool = f.take_hit(10.0, Vector3.LEFT, false, a)
	var wave: MeshInstance3D = ring.dodge_wave
	var has_echo: bool = f._ghosts.size() == Visuals.GHOST_LIMIT
	if has_echo:
		var echo: Visuals.DodgeEcho = f._ghosts[0] as Visuals.DodgeEcho
		has_echo = echo != null and echo.visible and echo.perfect and is_instance_valid(echo.edge)
	_check(not hit and f.hp == hp_before and has_echo and ArenaMain._live(wave),
			"perfect dodge blocks damage, emits layered echo and directional wave")
	f._spawn_dodge_ghost()
	_check(ring.dodge_wave == wave, "trail sampling does not repeat the opening wave")
	var local_probes: Array[WeakRef] = []
	for fx in [wave, ring.aura, f._hit_light] + f._ghosts:
		if is_instance_valid(fx):
			local_probes.append(weakref(fx))
	f.reset_for_new_round(f.global_position, a.global_position)
	_check(f._ghosts.is_empty() and f._ghost_next == 0 and f._perfect_trail == 0.0 and not ring.perfect
			and not ring.warning and ring.combo_glow == 0.0 and ring.aura == null and ring.dodge_wave == null
			and f._hit_light == null and mat.albedo_color.is_equal_approx(original) and ring.scale == Vector3.ONE,
			"reset clears every owned layer, restores ring and clears ghost cursor")
	f._begin_cast("Q", Vector3.FORWARD)
	if is_instance_valid(ring.charge):
		local_probes.append(weakref(ring.charge))
	f._abort_cast(false)
	_check(ring.charge == null, "interrupted windup retires charge immediately")
	await get_tree().process_frame
	await get_tree().process_frame
	var released: bool = local_probes.size() >= Visuals.GHOST_LIMIT + 4
	for probe: WeakRef in local_probes:
		released = released and probe.get_ref() == null
	_check(released, "reset and abort freed all probed nodes before arena teardown")


func _assert_ko_and_exit(arena: ArenaMain) -> void:
	var a: FighterController = arena.p1
	_prepare_feedback(arena, a)
	# 独立第三人不接训练回满，不触发整场慢动作，测试真实致死结算与离树两条路径。
	var extra: FighterController = FighterController.new()
	arena.add_child(extra)
	extra.setup_fighter("gemini", 2, false, true, arena)
	extra.team_id = 2
	extra.opponent = a
	arena.fighters.append(extra)
	_probes.append(weakref(extra))
	var ring: Visuals.StatusRing = extra._fighter_ring as Visuals.StatusRing
	extra.hp = 1.0
	extra.combo_count = 10
	extra._update_visual_status(0.3)
	extra._perfect_trail = 0.4
	extra._spawn_dodge_ghost()
	var bolt: Projectile = arena.spawn_projectile({"type": "orb", "owner": a, "arena": arena,
			"dir": Vector3.RIGHT, "damage": 20.0, "hit_kind": "projectile"})
	if ArenaMain._live(bolt):
		bolt._on_hit(extra)
		arena._update_fx(0.0)
		_assert_dispatched(arena, a, extra, "ko_blow")
		_check(extra.is_dead and ring.closed and not ring.warning and ring.aura == null and ring.dodge_wave == null
				and extra._ghosts.is_empty() and extra._hit_light == null and _count_motif(arena, "projectile") == 0,
				"lethal projectile supersedes ordinary impact and clears combat layers")
		bolt.queue_free()
	else:
		_check(false, "lethal projectile fixture spawned")
	extra.reset_for_new_round(Vector3.ZERO, a.global_position)
	extra.combo_count = 5
	extra.hp = extra.max_hp * 0.2
	extra._update_visual_status(0.2)
	extra._perfect_trail = 0.4
	extra._spawn_dodge_ghost()
	arena.fighters.erase(extra)
	arena.remove_child(extra)
	_check(ring.closed and not ring.warning and ring.aura == null and ring.dodge_wave == null
			and extra._ghosts.is_empty() and not extra.has_meta(Feedback.PENDING_HIT), "exit clears live transient state")
	extra.free()


func _hit_spring_signs(victim: FighterController, attacker: FighterController, dir: Vector3) -> Dictionary:
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.rotation.y = 0.0
	victim.take_hit(30.0, dir, false, attacker, 0.0, {"hit_kind": "light_slash"})
	return {"pitch": victim.spring_pitch_vel, "roll": victim.spring_roll_vel, "yaw": victim.spring_yaw_vel}

func _hit_rig_signs(victim: FighterController, attacker: FighterController, dir: Vector3) -> Dictionary:
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.rotation.y = 0.0
	victim.take_hit(30.0, dir, false, attacker, 0.0, {"hit_kind": "heavy_finisher"})
	var r: Dictionary = victim._skeleton_rig.get_last_hit_reaction()
	return {"pitch": float(r["pitch"]), "roll": float(r["roll"]), "yaw": float(r["yaw"])}

func _assert_combo_recovery(arena: ArenaMain, p1: FighterController, p2: FighterController) -> void:
	p1.reset_for_new_round(p1.global_position, p2.global_position)
	p1.hp = p1.max_hp
	p1.attack_step = 0
	var chain_ok := true
	for expected_step in range(1, 5):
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
	var ok := tiers >= 7
	for diff in range(tiers):
		ai.setup(arena.p2, diff)
		ai._op = arena.p1
		ai._update_geometry()
		var sight := ai._query_shot_sight(false)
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
	for _i in range(6):
		await get_tree().process_frame
	var audio_deadline := Time.get_ticks_msec() + 150
	while Time.get_ticks_msec() < audio_deadline:
		await get_tree().process_frame
	_stop_audio_now()
	GameState.mode = GameState.GameMode.VS_AI
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans <= _orphan_baseline, "no orphan node growth (%d -> %d)" % [_orphan_baseline, orphans])
	print("[FEEDBACK] kinds=%d/8 orphan_delta=%d" % [_observed_kinds.size(), orphans - _orphan_baseline])
	var all_ok := _passed_combos == _matrix_size and _passed_skills == _matrix_size * 4 and _passed_ai_stages == STAGES.size() and _failures == 0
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
	for p in AudioManager._players:
		if p != null:
			p.stop()
			p.stream = null
	AudioManager.current_bgm = ""
