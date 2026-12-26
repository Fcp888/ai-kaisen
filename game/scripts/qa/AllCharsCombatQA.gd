extends Node
## 4 角色 × 4 技能 × 3 场地全量无头回归烟雾测试。
## 覆盖所有组合的 Q/E/R/F 施法、施法后物理帧推进、场地结构完整性与 p2 边界，以及 F 领域激活。

const STAGES: Array[String] = ["star_temple", "sky_islands", "cyber_tower"]
const CHARS: Array[String] = ["whale", "claude", "chatgpt", "gemini"]
const BASIC_WAIT_FRAMES := {"Q": 38, "E": 45, "R": 42}
const F_WAIT_FRAMES: int = 132
const WATCHDOG_MSEC: int = 120000

var _finished: bool = false
var _started_msec: int = 0
var _passed_combos: int = 0
var _passed_skills: int = 0

func _ready() -> void:
	Engine.time_scale = 1.0
	_started_msec = Time.get_ticks_msec()
	call_deferred("_run_matrix")

func _process(_delta: float) -> void:
	if _finished:
		return
	if Time.get_ticks_msec() - _started_msec >= WATCHDOG_MSEC:
		_finished = true
		Engine.time_scale = 1.0
		printerr("[MATRIX] watchdog timeout after %d ms" % WATCHDOG_MSEC)
		_stop_audio_now()
		print("ALL_CHARS_COMBAT_QA=FAIL (total=%d/12 skills=%d)" % [_passed_combos, _passed_skills])
		get_tree().quit(1)

func _run_matrix() -> void:
	NetworkManager.close_connection()
	await get_tree().process_frame
	var packed: PackedScene = load("res://scenes/Arena.tscn") as PackedScene
	if packed == null:
		await _finish_qa()
		return

	for stage_id in STAGES:
		for char_id in CHARS:
			var arena: ArenaMain = await _spawn_training_arena(packed, stage_id, char_id)
			var q_ok: bool = false
			var e_ok: bool = false
			var r_ok: bool = false
			var f_skill_ok: bool = false
			var f_domain_ok: bool = false

			if arena != null and is_instance_valid(arena) and arena.p1 != null and arena.p2 != null:
				await _advance_frames(arena, 3)
				var home1: Vector3 = arena.p1.global_position
				var flat_to_center := Vector3(-home1.x, 0.0, -home1.z)
				if flat_to_center.length_squared() < 0.01:
					flat_to_center = Vector3.FORWARD
				var home2: Vector3 = Vector3(home1.x, 0.0, home1.z) + flat_to_center.normalized() * 7.0
				home2.y = 0.15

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
	Engine.time_scale = 1.0
	NetworkManager.close_connection()
	GameState.sync_lan_peers({}, 1)
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = stage_id
	GameState.local_char_id = char_id
	GameState.remote_char_id = "chatgpt" if char_id != "chatgpt" else "whale"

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
	if float(p1.cooldowns.get(slot, 0.0)) <= 0.0:
		reasons.append("cd_not_started")
	if absf(p1.mp - (200.0 - cost)) > 0.01:
		reasons.append("mp_cost_mismatch")

	var wait_frames: int = int(BASIC_WAIT_FRAMES.get(slot, 45))
	await _advance_frames(arena, wait_frames)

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

func _advance_frames(arena: ArenaMain, frame_count: int) -> void:
	for _i in range(frame_count):
		await get_tree().physics_frame
		if arena == null or not is_instance_valid(arena):
			return
		var p1: FighterController = arena.p1
		var p2: FighterController = arena.p2
		# 隔离场地核心爆炸/残留弹体对本套施法的打断，同时让技能正常命中木桩走 take_hit 分支。
		if p1 != null and is_instance_valid(p1):
			p1.hp = p1.max_hp
			p1.invuln_timer = maxf(p1.invuln_timer, 2.0)
		if p2 != null and is_instance_valid(p2):
			p2.hp = p2.max_hp
			p2.hp_changed.emit(p2.hp, p2.max_hp)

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
	if p2.is_queued_for_deletion() or p2.is_dead or p2.hp <= 0.0:
		return false
	var pos2: Vector3 = p2.global_position
	if not (is_finite(pos2.x) and is_finite(pos2.y) and is_finite(pos2.z)):
		return false
	var flat_r: float = Vector2(pos2.x, pos2.z).length()
	var radius_limit: float = float(arena.arena_builder.arena_radius)
	if flat_r > radius_limit or pos2.y < -3.5 or pos2.y > 45.0:
		return false
	if arena.is_domain_active() != expect_domain:
		return false
	return true

func _cleanup_arena(arena: ArenaMain) -> void:
	Engine.time_scale = 1.0
	if arena != null and is_instance_valid(arena):
		var old: Node = arena
		if old.get_parent() != null:
			old.get_parent().remove_child(old)
		old.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().physics_frame
	Engine.time_scale = 1.0

func _finish_qa() -> void:
	if _finished:
		return
	_finished = true
	Engine.time_scale = 1.0
	NetworkManager.close_connection()
	_stop_audio_now()
	for _i in range(6):
		await get_tree().process_frame
	await get_tree().create_timer(0.15).timeout
	_stop_audio_now()
	var all_ok: bool = _passed_combos == 12 and _passed_skills == 48
	print("ALL_CHARS_COMBAT_QA=%s (total=%d/12 skills=%d)" % [
		"PASS" if all_ok else "FAIL", _passed_combos, _passed_skills,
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
