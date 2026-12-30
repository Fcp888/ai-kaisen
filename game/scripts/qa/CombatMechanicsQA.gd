extends Node

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLibrary = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const FighterSkeletonRig = preload("res://scripts/fighter/FighterSkeletonRig.gd")
const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const ArenaTargeting = preload("res://scripts/arena/main/ArenaTargeting.gd")
const ArenaPopups = preload("res://scripts/arena/main/ArenaPopups.gd")
const ArenaMatchFlow = preload("res://scripts/arena/main/ArenaMatchFlow.gd")
const FighterVisualPose = preload("res://scripts/fighter/modules/FighterVisualPose.gd")
const CC0_CLIPS := [
	&"cc0_spell_enter", &"cc0_spell_shoot", &"cc0_sword", &"cc0_jump_start",
	&"cc0_jump_land", &"cc0_dodge_fwd", &"cc0_domain_raise", &"cc0_ninja_jump",
]
const STEP := 1.0 / 60.0
const OBSTACLE_SIGHT_PATH := "res://scripts/combat/ObstacleSight.gd"
var checks := 0
var failures := 0
var arena: ArenaMain
var player: FighterController
var dummy: FighterController
var _watchdog: Timer = null

func _ready() -> void:
	# 看门狗用挂在 self 下的子 Timer：随 QA 节点退出自动销毁，零 SceneTreeTimer 泄漏。
	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.ignore_time_scale = true
	_watchdog.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_watchdog)
	_watchdog.timeout.connect(_timeout)
	_watchdog.start(60.0)
	_run.call_deferred()

func _timeout() -> void:
	if _watchdog != null:
		_watchdog.stop()
	_check(false, "suite timed out")
	get_tree().quit(1)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("[CombatMechanicsQA] FAIL ", label)

func _run() -> void:
	_combat_feel()
	_dynamic_character_profile()
	_local_hitstop_config()
	await _skeleton_rig_safety()
	_combat_vfx_cache()
	_scores()
	NetworkManager.close_connection()
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = "star_temple"
	GameState.local_char_id = "whale"
	GameState.remote_char_id = "chatgpt"
	GameState.training_infinite_mp = false
	GameState.training_zero_cd = false
	GameState.training_dummy_mode = 0
	GameState.ai_difficulty = 1
	arena = preload("res://scenes/Arena.tscn").instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	arena.match_state = "fighting"
	arena.intro_timer = 0.0
	player = arena.p1
	dummy = arena.p2
	_check(arena.arena_builder != null and arena.arena_builder.current_stage_id == "star_temple", "stage")
	_check(player != null and dummy != null, "spawn both fighters")
	if player != null and dummy != null:
		await _local_hitstop_runtime()
		arena.hitstop_timer = 0.0
		_perfect_dodge(20.0, 15.0)
		_check(player.is_local_player and arena.hitstop_timer >= 0.05 and player.mp == 38.0 and player.ult == 25.0,
			"offline perfect dodge callback and exact rewards")
		_perfect_dodge(player.max_mp - 3.0, player.max_ult - 2.0)
		_shield_deflect()
		_counter_domain_under_tick()
		_round_reset()
		await _training()
		_dummy_modes(arena.p2_ai)
		_clash("orb", "orb", true, true)
		_heavy_clash_feedback()
		_clash("giant_whale", "giant_whale", false, false)
		_clash("orb", "orb", false, false, true)
		_cc0_animations()
		_cc0_root_fixed()
		_vfx_custom_char_safety()
		_domain_cutin_custom_char()
		_skill_interrupt_refund()
		await _air_cancel_and_charges()
		await _dodge_jump_bidirectional()
		_cast_and_round_edges()
		await _obstacle_occlusion_rules()
		_screen_fx_and_domain_ripple()
		await _ffa_targeting_and_mouse_camera()
		await _camera_prefs_and_panel()
		await _claude_portal_tint()
		await _wave4_core_regressions()
	_cutin_touch_and_teardown()
	_ai_tactics()
	arena.queue_free()
	await get_tree().process_frame
	AudioManager.stop_all_audio()
	# Allow the headless audio mixer to release stopped WAV playbacks.
	await _wait_real_ms(500)
	if _watchdog != null:
		_watchdog.stop()
	print("COMBAT_MECHANICS_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func _cc0_animations() -> void:
	var anim_player := player.anim_player
	_check(is_instance_valid(anim_player), "player AnimationPlayer")
	if not is_instance_valid(anim_player):
		return
	var installed := anim_player.has_animation_library(&"cc0")
	var added := Cc0Anims.install_on(anim_player)
	_check(added == (0 if installed else CC0_CLIPS.size()), "cc0 initial install count")
	_check(Cc0Anims.install_on(anim_player) == 0, "cc0 repeat install adds nothing")
	_check(anim_player.has_animation_library(&"cc0"), "cc0 library installed")
	if not anim_player.has_animation_library(&"cc0"):
		return
	var library := anim_player.get_animation_library(&"cc0")
	for key in CC0_CLIPS:
		_check(library.has_animation(key), "%s exists" % key)
		if not library.has_animation(key):
			continue
		var clip := library.get_animation(key)
		_check(clip.length > 0.2, "%s duration > 0.2s" % key)
		_check(clip.get_track_count() > 0, "%s has tracks" % key)

func _combat_feel() -> void:
	var first := CombatFeelConfig.get_melee_profile(1)
	var last := CombatFeelConfig.get_melee_profile(4)
	var previous := first
	for step in range(2, 5):
		var current := CombatFeelConfig.get_melee_profile(step)
		for field in ["hitstop", "shake", "spark_count", "ring_count"]:
			_check(previous.has(field) and current.has(field) and current[field] >= previous[field],
				"melee step %d nondecreasing %s" % [step, field])
		previous = current
	for field in ["hitstop", "shake", "spark_count", "ring_count"]:
		_check(last.get(field, 0) > first.get(field, 0), "melee finisher increases " + field)
	_check(CombatFeelConfig.get_melee_profile(0) == first, "melee clamp low")
	_check(CombatFeelConfig.get_melee_profile(99) == last, "melee clamp high")
	_check_copy(last, CombatFeelConfig.get_melee_profile(4),
		CombatFeelConfig.MELEE_PROFILES[4], "hitstop", "melee")

	for cid in ["whale", "claude", "chatgpt", "gemini"]:
		var skill := CombatFeelConfig.get_skill_profile(cid, "E")
		_check(skill == CombatFeelConfig.get_skill_profile(cid, "6"), cid + " E alias 6")
		_check(skill == CombatFeelConfig.get_skill_profile(cid, "KP_6"), cid + " E alias KP_6")
		_check(not String(skill.get("label", "")).strip_edges().is_empty()
			and skill.get("hit_hitstop", 0) > 0 and skill.get("cast_ring_count", 0) >= 1,
			cid + " E feedback")
		_check_copy(skill, CombatFeelConfig.get_skill_profile(cid, "E"),
			CombatFeelConfig.SKILL_PROFILES.get(cid + "_E", {}), "label", cid + " E")
		var colors := CombatFeelConfig.get_accent_pair(cid)
		_check(colors.get("primary") is Color and colors.get("core") is Color
			and colors.get("rim") is Color, cid + " accent colors")
		_check_copy(colors, CombatFeelConfig.get_accent_pair(cid),
			CombatFeelConfig.ACCENTS.get(cid, {}), "primary", cid + " accents")

	for kind in ["giant_whale", "fengjin", "gemini_super_star", "dragon"]:
		var impact := CombatFeelConfig.get_projectile_profile(kind)
		_check(impact.get("hitstop", 0) > 0 and impact.get("wave_size", 0) > 0
			and impact.get("spark_count", 0) > 0, kind + " impact feedback")
		_check_copy(impact, CombatFeelConfig.get_projectile_profile(kind),
			CombatFeelConfig.PROJECTILE_PROFILES.get(kind, {}), "hitstop", kind)
	var orb := CombatFeelConfig.get_projectile_profile("orb")
	_check(not orb.is_empty() and CombatFeelConfig.get_projectile_profile("unknown") == orb,
		"unknown projectile falls back to orb")

	var overlap := Vector3(2, 3, -4)
	for direction: Vector3 in [
		CombatFeelConfig.safe_hit_dir(Vector3.ZERO, Vector3.ZERO),
		CombatFeelConfig.safe_hit_dir(overlap, overlap, Vector3.ZERO),
		CombatFeelConfig.safe_hit_dir(overlap, overlap, Vector3(3, 0, 4)),
	]:
		_check(direction.is_finite() and direction.is_normalized(), "overlap unit hit direction")

func _check_copy(profile: Dictionary, other: Dictionary, source: Dictionary,
		field: String, label: String) -> void:
	var original := source.duplicate()
	var valid := profile == original and profile.has(field) and not profile.is_read_only()
	if valid:
		profile.erase(field)
		valid = not profile.has(field) and source == original and other == original
		profile[field] = original[field]
	_check(valid, label + " independent profile copy")

func _dynamic_character_profile() -> void:
	var cid := "demo_test_hero"
	var palette := {"primary": Color("#19b584"), "core": Color("#fff2ce"), "rim": Color("#a3ff42")}
	var overrides := {"label": "翠光斩", "hit_hitstop": 0.075, "cast_ring_count": 3}
	var expected: Dictionary = CombatFeelConfig.SKILL_PROFILES["default_ranged"].duplicate()
	expected.merge(overrides, true)
	expected["cast_color"] = palette["primary"]
	expected["core_color"] = palette["core"]
	CombatFeelConfig.register_character_profile(cid, palette, {"E": overrides})

	var colors := CombatFeelConfig.get_accent_pair(cid)
	_check(colors == palette, "dynamic character accents")
	_check(not colors.is_read_only() and colors.erase("primary")
		and CombatFeelConfig.get_accent_pair(cid) == palette, "dynamic accents independent copy")
	for slot in ["E", "6", "KP_6"]:
		var skill := CombatFeelConfig.get_skill_profile(cid, slot)
		_check(skill == expected, "dynamic E profile via " + slot)
		_check(not skill.is_read_only() and skill.erase("label")
			and CombatFeelConfig.get_skill_profile(cid, slot) == expected, "dynamic E independent copy via " + slot)

	CombatFeelConfig.unregister_character_profile(cid)
	_check(CombatFeelConfig.get_accent_pair(cid) == CombatFeelConfig.ACCENTS["default"],
		"unregister restores default accents")
	_check(CombatFeelConfig.get_skill_profile(cid, "E") == CombatFeelConfig.SKILL_PROFILES["default_ranged"],
		"unregister restores default skill")

func _combat_vfx_cache() -> void:
	VfxLibrary.clear_cache()
	VfxLibrary.preload_combat_core()
	var stats := VfxLibrary.get_cache_stats()
	_check(stats.get("cached_count", 0) > 0, "VFX preload caches scenes")
	_check(stats.get("core_cached", 0) > 0, "VFX preload caches combat core")
	VfxLibrary.clear_cache()
	stats = VfxLibrary.get_cache_stats()
	_check(stats.get("cached_count", -1) == 0, "VFX scene cache cleared")
	_check(stats.get("core_cached", -1) == 0, "VFX combat core cache cleared")

func _scores() -> void:
	GameState.set_best_of(3)
	_check(GameState.match_rounds_to_win == 2, "Bo3")
	GameState.set_best_of(1)
	_check(GameState.match_rounds_to_win == 1, "Bo1")
	GameState.round_wins_p1 = 1
	GameState.round_wins_p2 = 1
	GameState.current_round_num = 3
	GameState.reset_round_scores()
	_check(GameState.round_wins_p1 == 0 and GameState.round_wins_p2 == 0, "clear wins")
	_check(GameState.current_round_num == 1, "restart at round one")

func _perfect_dodge(mp: float, ult: float) -> void:
	player.reset_for_new_round(player.global_position, dummy.global_position)
	_check(player.try_dodge(Vector3.RIGHT) and player.invuln_timer > 0.0, "enter dodge")
	player.mp = mp
	player.ult = ult
	var hp := player.hp
	player.take_hit(30.0, Vector3.LEFT, false, dummy)
	_check(player.hp == hp, "dodge damage")
	_check(player.mp == minf(mp + 18.0, player.max_mp), "dodge MP from %s" % mp)
	_check(player.ult == minf(ult + 10.0, player.max_ult), "dodge ult from %s" % ult)
	var reward := Vector2(player.mp, player.ult)
	player.take_hit(30.0, Vector3.LEFT, false, dummy)
	_check(player.hp == hp and Vector2(player.mp, player.ult) == reward, "no double reward")

func _shield_deflect() -> void:
	player.reset_for_new_round(player.global_position, dummy.global_position)
	player.shield_timer = 1.0
	var hp := player.hp
	player.take_hit(40.0, Vector3.LEFT, false, dummy)
	_check(player.hp == hp - 10.0 and player._shield_feedback_cd > 0.0, "shield quarter damage and feedback")

func _counter_domain_under_tick() -> void:
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	arena.activate_domain(dummy, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	player.ult = player.max_ult
	player.mp = player.max_mp
	player.cooldowns["F"] = 0.0
	var cast_ok := player.try_skill("F")
	var hp_before := player.hp
	var mp_before := player.mp
	# 模拟敌方领域 0.45s 周期跳伤 + Claude 沉默脉冲 + 按量计费扣费在 0.24s 抬手期命中
	arena.apply_domain_tick(dummy, "chatgpt")
	player.take_hit(23.0, Vector3.UP, false, dummy, 0.45)
	player.take_domain_drain(11.0, 4.0)
	_check(cast_ok and player.state_name == "cast" and player.cast_slot == "F" and not player.cast_fired,
		"domain startup resists enemy domain tick without aborting cast")
	_check(player.hp == hp_before and player.mp == mp_before and player.silence_timer == 0.0 and player._perfect_dodge_cd == 0.0,
		"domain startup i-frames block damage/silence/drain without perfect-dodge bonus")
	for _i in range(20):
		player._physics_process(STEP)
	_check(arena.domain_overlay.clash_active and arena.domain_overlay.challenger_fighter == player,
		"counter-domain reliably enters clash after windup")
	_check(arena.domain_cutin.is_playing_cutin() and arena.domain_cutin._banner_mode_tag.text == "【阵法对顶 · 争夺主权】",
		"counter-domain triggers clash cutin animation and badge")
	player.state_name = "idle"
	player.ult = player.max_ult
	player.mp = player.max_mp
	player.cooldowns["F"] = 0.0
	var blocked := not player.try_skill("F")
	_check(blocked and player.ult == player.max_ult and player.cooldowns["F"] == 0.0,
		"cannot waste ult/CD casting domain while clash is already active")
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	# 开局 intro 期间屏蔽虚拟动作与移动输入，避免第 1 局偷跑
	arena.match_state = "intro"
	player.input_buffer.clear()
	player.trigger_virtual_action("attack")
	_check(player.input_buffer.is_empty(), "intro state blocks virtual action buffering")
	arena.match_state = "fighting"
	# 目标阵亡时 _resolve_living_enemy 返回 null 不鞭尸
	dummy.is_dead = true
	_check(player._resolve_living_enemy() == null, "dead opponent is skipped by skill target resolver")
	dummy.is_dead = false
	# 攀爬/翻越期间受击立即中断攀岩状态，避免受击定格半空或硬直后瞬移回台沿
	if player.parkour != null:
		player.parkour.is_mantling = true
		player.parkour.is_climbing = true
		player.invuln_timer = 0.0
		player.shield_timer = 0.0
		player.take_hit(15.0, Vector3.LEFT * 4.0, false, dummy)
		_check(not player.parkour.is_mantling and not player.parkour.is_climbing, "hit cancels active parkour climb/mantle")

func _round_reset() -> void:
	var spawn := player.global_position
	player.global_position += Vector3(2, 1, 0)
	player.velocity = Vector3.RIGHT
	player.hp = 1.0
	player.mp = 0.0
	player.silence_timer = 3.0
	for slot in player.cooldowns:
		player.cooldowns[slot] = 5.0
	player.total_damage_dealt = 123.5
	player.max_combo_reached = 7
	player.flash_timer = 0.12
	if player.parkour != null:
		player.parkour.is_climbing = true
		player.parkour.is_mantling = true
		player.parkour.stamina = 18.0
		player.parkour.grab_cooldown = 0.5
		player.parkour._wall_grace = 0.08
	player.reset_for_new_round(spawn, dummy.global_position)
	_check(player.hp == player.max_hp and player.mp == player.max_mp, "restore HP/MP")
	_check(player.ult == 0.0 and player.silence_timer == 0.0, "clear ult and silence")
	_check(player.state_name == "idle" and player.invuln_timer == 0.0 and player._shield_feedback_cd == 0.0, "clear dodge and shield feedback")
	_check(player.parkour != null and not player.parkour.is_climbing and not player.parkour.is_mantling
		and player.parkour.grab_cooldown == 0.0 and player.parkour._wall_grace == 0.0, "clear parkour traversal")
	_check(player.parkour != null and is_equal_approx(player.parkour.stamina, ParkourController.MAX_STAMINA)
		and player.flash_timer == 0.0, "restore parkour stamina and clear hit flash")
	_check(player.global_position.is_equal_approx(spawn) and player.velocity.is_zero_approx(), "respawn")
	_check(player.total_damage_dealt == 123.5 and player.max_combo_reached == 7, "preserve totals")
	for slot in ["Q", "E", "R", "F"]:
		_check(player.cooldowns.get(slot) == 0.0, "reset " + slot)

func _training() -> void:
	for flags in range(4):
		GameState.training_infinite_mp = (flags & 1) != 0
		GameState.training_zero_cd = (flags & 2) != 0
		player.mp = 0.0
		player.ult = 0.0
		for slot in player.cooldowns:
			player.cooldowns[slot] = 5.0
		for frame in range(3):
			await get_tree().physics_frame
		_check((player.mp == player.max_mp) == GameState.training_infinite_mp, "MP flags=%d" % flags)
		_check((player.ult == player.max_ult) == GameState.training_infinite_mp, "ult flags=%d" % flags)
		for slot in player.cooldowns:
			_check((player.cooldowns[slot] == 0.0) == GameState.training_zero_cd, "%s flags=%d" % [slot, flags])
	GameState.training_infinite_mp = false
	GameState.training_zero_cd = false

func _dummy_modes(ai: FighterAI) -> void:
	_check(ai != null and ai.fighter == dummy, "training AI")
	if ai == null:
		return
	# Step synchronously so both defensive modes see the same melee windup.
	player.reset_for_new_round(Vector3.LEFT, Vector3.RIGHT)
	dummy.reset_for_new_round(Vector3.RIGHT, Vector3.LEFT)
	_check(player.try_attack(), "melee threat")
	GameState.training_dummy_mode = 0
	ai.reset_timers()
	for frame in range(60):
		ai._physics_process(STEP)
		if dummy.state_name != "idle":
			break
	_check(ai._round_running and dummy.state_name == "idle", "standing dummy")
	GameState.training_dummy_mode = 1
	ai._physics_process(STEP)
	_check(dummy.state_name == "dodge" and dummy.invuln_timer > 0.0, "auto dodge")
	player.reset_for_new_round(Vector3.LEFT * 5, Vector3.RIGHT)
	dummy.reset_for_new_round(Vector3.RIGHT * 5, Vector3.LEFT)
	GameState.training_dummy_mode = 2
	ai._physics_process(STEP)
	var before := ai.think_timer
	ai._physics_process(STEP)
	_check(ai._round_running and ai.think_timer < before, "sparring decision timer")
	_check(Vector2(dummy.velocity.x, dummy.velocity.z).length() > 0.0, "sparring movement")
	var old_team := player.team_id
	var old_pos := player.global_position
	var old_hp := player.hp
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	player.team_id = dummy.team_id
	player.global_position = dummy.global_position
	_check(ai._pick_best_enemy() == null, "team AI excludes self and ally")
	_check(absf(ai._spread_from_ally(ai._dir).dot(ai._side)) > 0.2, "overlapping allies spread sideways")
	ai.combo_left = 2
	ai._opening_counter_timer = 1.0
	dummy.wish_dir = Vector3.RIGHT
	ai._physics_process(STEP)
	_check(dummy.opponent == null and ai._op == null and ai.combo_left == 0
		and ai._opening_counter_timer == 0.0 and dummy.wish_dir == Vector3.ZERO, "no enemy clears AI intent")
	GameState.match_format = GameState.MatchFormat.FFA_4P
	_check(ai._pick_best_enemy() == player, "FFA ignores team ids")
	player.hp = 0.0
	dummy.opponent = player
	ai._physics_process(STEP)
	_check(dummy.opponent == null, "FFA rejects zero HP before death flag")
	player.hp = old_hp
	player.team_id = old_team
	player.global_position = old_pos
	dummy.opponent = player
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	ai.reset_timers()
	_check(not ai._round_running and ai.scan_timer == 0.0, "reset AI timers")

func _cutin_touch_and_teardown() -> void:
	var dc := DomainCutin.new()
	add_child(dc)
	dc.visible = true
	dc._active = true
	dc._active_char = "whale"
	dc._elapsed = 0.25
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	dc._input(touch)
	var skipped := not dc.is_playing_cutin() and not dc.visible and dc._active_char.is_empty()
	dc._play_banner_cutin("whale")
	var tween := dc._banner_tween
	var started := tween != null and tween.is_running()
	remove_child(dc)
	_check(skipped and started and not tween.is_running() and dc._banner_tween == null
		and not get_viewport().size_changed.is_connected(dc._on_viewport_size_changed),
		"touch skips cutin and tree exit releases banner tween and resize listener")
	tween = null
	dc.free()

func _heavy_clash_feedback() -> void:
	var previous_popup := Projectile._last_clash_popup_ms
	var previous_shake := arena.shake_amount
	var shake_enabled := AudioManager.camera_shake_enabled
	Projectile._last_clash_popup_ms = -10000
	AudioManager.camera_shake_enabled = true
	arena.shake_amount = 0.0
	var start_ms := Time.get_ticks_msec()
	_clash("giant_whale", "orb", false, true)
	_check(Projectile._last_clash_popup_ms >= start_ms and arena.shake_amount >= 0.14,
		"heavy clash records popup time and shakes camera")
	Projectile._last_clash_popup_ms = previous_popup
	arena.shake_amount = previous_shake
	AudioManager.camera_shake_enabled = shake_enabled

func _bolt(kind: String, fighter: FighterController) -> Projectile:
	var bolt := Projectile.new()
	arena.add_child(bolt)
	bolt.setup({"type": kind, "owner": fighter, "arena": arena, "speed": 0.0})
	bolt.global_position = Vector3.UP * 8
	return bolt

func _clash(first: String, second: String, lose_first: bool, lose_second: bool, same_owner := false) -> void:
	var a := _bolt(first, player)
	var b := _bolt(second, player if same_owner else dummy)
	a._process(STEP)
	var label := "%s vs %s same_owner=%s" % [first, second, same_owner]
	_check(a.is_queued_for_deletion() == lose_first, label + " first")
	_check(b.is_queued_for_deletion() == lose_second, label + " second")
	a.free()
	b.free()

# ---- Extra Round 2：局部顿帧配置 / 骨架无头安全 / CC0 root 固定 ----

func _local_hitstop_config() -> void:
	var max_stop: float = CombatFeelConfig.MAX_LOCAL_HITSTOP
	var min_scale: float = CombatFeelConfig.MIN_LOCAL_TIME_SCALE
	# 全部正式 profile 的局部顿帧返回值合法、无 NaN/负值，且落在硬限幅内。
	var melee_ok := true
	for step in range(1, 5):
		var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(step))
		var stop: float = float(prof.get("local_hitstop", -1.0))
		var scale: float = float(prof.get("local_time_scale", -1.0))
		if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) \
			or scale < min_scale or scale > 1.0 or not (prof.get("black_flash_crit") is bool):
			melee_ok = false
	_check(melee_ok, "melee local hitstop finite, non-negative and clamped")
	var skill_ok := true
	for cid: String in ["whale", "chatgpt", "claude", "gemini"]:
		for slot: String in ["Q", "E", "R"]:
			var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_skill_profile(cid, slot))
			var stop: float = float(prof.get("local_hitstop", -1.0))
			var scale: float = float(prof.get("local_time_scale", -1.0))
			if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) or scale < min_scale or scale > 1.0:
				skill_ok = false
	for generic: String in ["default_ranged", "domain_burst"]:
		var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_skill_profile("whale", generic))
		var stop: float = float(prof.get("local_hitstop", -1.0))
		var scale: float = float(prof.get("local_time_scale", -1.0))
		if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) or scale < min_scale or scale > 1.0:
			skill_ok = false
	_check(skill_ok, "skill local hitstop finite, non-negative and clamped")
	var proj_ok := true
	for kind: String in CombatFeelConfig.PROJECTILE_PROFILES.keys():
		var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_projectile_profile(kind))
		var stop: float = float(prof.get("local_hitstop", -1.0))
		var scale: float = float(prof.get("local_time_scale", -1.0))
		if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) or scale < min_scale or scale > 1.0:
			proj_ok = false
	_check(proj_ok, "projectile local hitstop finite, non-negative and clamped")
	# 非法输入安全回退，绝不产生 NaN/负值/超界。
	var safe: Dictionary = CombatFeelConfig.get_local_hitstop_profile({})
	_check(is_zero_approx(float(safe["local_hitstop"])) and is_equal_approx(float(safe["local_time_scale"]), 1.0)
		and safe["black_flash_crit"] == false, "empty profile falls back to no hitstop")
	for bad: Dictionary in [
		{"local_hitstop": NAN, "local_time_scale": 0.2},
		{"local_hitstop": -0.05, "local_time_scale": 0.2},
		{"local_hitstop": 0.0, "local_time_scale": 0.2},
		{"local_hitstop": 0.05, "local_time_scale": NAN},
		{"local_hitstop": 0.05, "local_time_scale": -0.3},
	]:
		var r: Dictionary = CombatFeelConfig.get_local_hitstop_profile(bad)
		var stop: float = float(r["local_hitstop"])
		var scale: float = float(r["local_time_scale"])
		_check(is_finite(stop) and stop >= 0.0 and stop <= max_stop and is_finite(scale) and scale >= min_scale and scale <= 1.0,
			"invalid local hitstop input sanitized")
	# 旧字段兼容与硬限幅。
	_check(is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"hitstop": 0.05})["local_hitstop"]), 0.05),
		"legacy hitstop field honored")
	_check(is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"hit_hitstop": 0.06})["local_hitstop"]), 0.06),
		"legacy hit_hitstop field honored")
	var capped: Dictionary = CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 5.0, "local_time_scale": 9.0})
	_check(is_equal_approx(float(capped["local_hitstop"]), max_stop) and is_equal_approx(float(capped["local_time_scale"]), 1.0),
		"over-range clamped to hard limits")
	_check(is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 0.05, "local_time_scale": 0.0})["local_time_scale"]), min_scale),
		"time scale floored to MIN_LOCAL_TIME_SCALE")
	_check(CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 0.05, "black_flash_crit": "yes"})["black_flash_crit"] == false,
		"non-bool crit rejected")
	# 查询返回独立副本，外部修改不污染配置。
	var copy: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(2))
	copy["local_hitstop"] = 99.0
	_check(float(CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(2))["local_hitstop"]) <= max_stop,
		"local hitstop query returns independent copy")
	# 动态注册携带合法局部顿帧字段；越界注册被拒绝并保留默认。
	# register_character_profile 返回 void：直接调用后经 get_accent_pair / get_skill_profile 验证生效。
	# accent 必填 primary/core/rim 三色（与 ACCENTS 键一致）。
	CombatFeelConfig.register_character_profile("qa_hitstop_hero",
		{"primary": Color("#88CCFF"), "core": Color.WHITE, "rim": Color("#A3FF42")},
		{"E": {"local_hitstop": 0.09, "local_time_scale": 0.12, "black_flash_crit": true}})
	var hero: Dictionary = CombatFeelConfig.get_skill_profile("qa_hitstop_hero", "E")
	var hero_accent: Dictionary = CombatFeelConfig.get_accent_pair("qa_hitstop_hero")
	_check(hero_accent.get("primary") == Color("#88CCFF") and is_equal_approx(float(hero["local_hitstop"]), 0.09)
		and is_equal_approx(float(hero["local_time_scale"]), 0.12) and hero["black_flash_crit"] == true,
		"registered character keeps valid local hitstop fields")
	CombatFeelConfig.register_character_profile("qa_hitstop_bad",
		{"primary": Color("#88CCFF"), "core": Color.WHITE, "rim": Color("#A3FF42")},
		{"E": {"local_hitstop": 0.5}})
	_check(CombatFeelConfig.get_accent_pair("qa_hitstop_bad") == CombatFeelConfig.ACCENTS["default"]
		and CombatFeelConfig.get_skill_profile("qa_hitstop_bad", "E") == CombatFeelConfig.get_skill_profile("default", "E"),
		"over-range local hitstop registration rejected")
	CombatFeelConfig.unregister_character_profile("qa_hitstop_hero")
	CombatFeelConfig.unregister_character_profile("qa_hitstop_bad")

func _wait_real_ms(ms: int) -> void:
	var deadline := Time.get_ticks_usec() + ms * 1000
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	# process_frame 先于节点的 _process，确保跨过截止时间的这一帧也已执行。
	await get_tree().process_frame

func _local_hitstop_runtime() -> void:
	var ready_for_test := is_instance_valid(player.anim_player) and is_instance_valid(dummy.anim_player) and is_instance_valid(arena.screen_fx)
	_check(ready_for_test, "local hitstop has both animation players and the screen FX layer")
	if not ready_for_test:
		return
	var old_mode := GameState.mode
	var old_scale := Engine.time_scale
	var old_player_pos := player.global_position
	var old_dummy_pos := dummy.global_position
	# 只暂停物理决策，保留真正的动画采样和 _process 恢复路径。
	var resume_physics: Array[Node] = []
	for node in [player, dummy, arena.p2_ai]:
		if is_instance_valid(node) and node.is_physics_processing():
			node.set_physics_process(false)
			resume_physics.append(node)
	GameState.mode = GameState.GameMode.VS_AI
	var a := Vector3.UP * 8.0
	var b := a + Vector3.RIGHT * 0.5
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	await get_tree().physics_frame
	# 护盾减伤但不换受击片段，便于严格核对双方不同的原速。
	player.anim_player.speed_scale = 1.25
	dummy.anim_player.speed_scale = 0.75
	dummy.shield_timer = 0.5
	player.attack_step = 1
	var light := CombatFeelConfig.get_melee_profile(1)
	var rate := float(light.local_time_scale)
	player._resolve_melee_hit()
	_check(dummy.hp < dummy.max_hp and player.is_local_hitstop_active() and dummy.is_local_hitstop_active(),
		"offline melee applies local hitstop to both fighters")
	_check(rate < 1.0 and is_equal_approx(player.anim_player.speed_scale, 1.25 * rate)
		and is_equal_approx(dummy.anim_player.speed_scale, 0.75 * rate) and arena.hitstop_timer == 0.0,
		"light melee scales both original animation speeds without a global stop")
	Engine.time_scale = 0.1
	await _wait_real_ms(ceili(float(light.local_hitstop) * 2000.0))
	_check(not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.25 and dummy.anim_player.speed_scale == 0.75 and is_equal_approx(Engine.time_scale, 0.1),
		"real time restores both exact base speeds during global slow motion")
	Engine.time_scale = 1.0
	_check_hitstop_merge()
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	await get_tree().physics_frame
	dummy._surge_pending = true
	dummy._check_surge_contact()
	_check(not dummy._surge_pending and player.hp == player.max_hp and player.is_local_hitstop_active()
		and dummy.is_local_hitstop_active() and arena.hitstop_timer > 0.0 and arena.hitstop_timer <= 0.035,
		"dragon surge contact has no damage and caps the offline heavy stop at 35ms")
	# 按场景顺序推进 3 个 60Hz 帧，跨过全局微顿的开始和结束。
	_check(arena.screen_fx.process_priority < arena.process_priority, "screen pulses consume delta before the arena changes time scale")
	for _i in range(3):
		var frame_delta := STEP * Engine.time_scale
		arena.screen_fx._process(frame_delta)
		arena._process(frame_delta)
	_check(arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0 and "chromatic" in arena.screen_fx.get_active_effects(),
		"offline micro stop releases without cutting the chromatic pulse short")
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	arena.screen_fx.clear_all()
	_check_multiplayer_hitstop()
	player.reset_for_new_round(old_player_pos, old_dummy_pos)
	dummy.reset_for_new_round(old_dummy_pos, old_player_pos)
	_check(not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.0 and dummy.anim_player.speed_scale == 1.0
		and player.flash_timer == 0.0 and dummy.flash_timer == 0.0, "round reset clears local hitstop and flash immediately")
	GameState.mode = old_mode
	Engine.time_scale = old_scale
	var bolt := _bolt("giant_whale", player)
	dummy.invuln_timer = 0.5
	bolt._on_hit(dummy)
	_check(not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and arena.screen_fx.get_active_effects().is_empty(), "invulnerable target does not trigger projectile feedback")
	dummy.invuln_timer = 0.0
	dummy.hp = 1.0
	bolt._on_hit(dummy)
	_check(dummy.hp == dummy.max_hp and player.is_local_hitstop_active() and dummy.is_local_hitstop_active()
		and arena.hitstop_timer == 0.0, "signature projectile registers even when the training dummy immediately heals")
	bolt.free()
	arena.screen_fx.clear_all()
	player.reset_for_new_round(old_player_pos, old_dummy_pos)
	dummy.reset_for_new_round(old_dummy_pos, old_player_pos)
	for node in resume_physics:
		node.set_physics_process(true)

func _check_hitstop_merge() -> void:
	player.apply_local_hitstop(NAN)
	dummy.apply_local_hitstop(0.05, NAN)
	_check(not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.25 and dummy.anim_player.speed_scale == 0.75,
		"non-finite direct requests do not poison the clock or animation speeds")
	arena.trigger_local_hitstop(player, dummy, CombatFeelConfig.get_projectile_profile("vortex"))
	_check(not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active(), "zero-duration damage leaves both speeds alone")
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.09, "local_time_scale": 0.4})
	var deadline: int = player._local_hitstop_until_usec
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.02, "local_time_scale": 0.125})
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.03, "local_time_scale": 0.5})
	_check(player._local_hitstop_until_usec == deadline and is_equal_approx(player.anim_player.speed_scale, 1.25 * 0.125)
		and is_equal_approx(dummy.anim_player.speed_scale, 0.75 * 0.125), "overlapping hits keep the latest deadline and lowest rate without stacking")
	player._play_anim("Run", 0.0, 2.0, true)
	_check(player.anim_player.speed_scale == 0.125, "new clip keeps local hitstop")
	player._play_anim("Run", 0.0, 1.5)
	_check(player.anim_player.speed_scale == 0.75 * 0.125, "same clip tempo change applies hitstop once")
	player.clear_local_hitstop()
	dummy.clear_local_hitstop()
	_check(player.anim_player.speed_scale == 0.75 and dummy.anim_player.speed_scale == 0.75, "clear restores the current clip base")

func _check_multiplayer_hitstop() -> void:
	var old_mode := GameState.mode
	var old_format := GameState.match_format
	var scale_before := Engine.time_scale
	var isolated := true
	for mode in [GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]:
		GameState.mode = mode
		arena.trigger_hitstop(0.055)
		isolated = isolated and not arena._allows_global_slowmo() and arena.hitstop_timer == 0.0
	GameState.mode = old_mode
	for fmt in [GameState.MatchFormat.TEAM_2V2, GameState.MatchFormat.FFA_4P]:
		GameState.match_format = fmt
		arena.trigger_hitstop(0.055)
		isolated = isolated and not arena._allows_global_slowmo() and arena.hitstop_timer == 0.0
	GameState.match_format = old_format
	_check(isolated and Engine.time_scale == scale_before, "LAN and 4P modes reject slow motion even with a partial roster")
	var spectator := FighterController.new()
	arena.add_child(spectator)
	spectator.anim_player = AnimationPlayer.new()
	spectator.add_child(spectator.anim_player)
	arena.fighters.append(spectator)
	arena.trigger_local_hitstop(player, dummy, CombatFeelConfig.get_melee_profile(4))
	_check(player.is_local_hitstop_active() and dummy.is_local_hitstop_active() and not spectator.is_local_hitstop_active()
		and spectator.anim_player.speed_scale == 1.0 and arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0,
		"multiplayer critical only slows attacker and victim")
	arena.trigger_hitstop(0.055)
	_check(arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0, "legacy global hitstop also respects multiplayer")
	var fx := arena.screen_fx
	_check("chromatic" in fx.get_active_effects() and player.flash_timer > 0.0 and dummy.flash_timer > 0.0,
		"black flash triggers both body lights and chromatic pulse")
	fx._process(0.12)
	_check("chromatic" in fx.get_active_effects(), "critical pulse is still active at 120ms")
	fx._process(0.03)
	_check(fx.get_active_effects().is_empty() and not fx.visible, "critical pulse decays naturally by 150ms")
	# 把旁观者放入同一次横扫的攻击范围，验证第二个目标也有顿帧，连击只算一次。
	player.clear_local_hitstop()
	dummy.clear_local_hitstop()
	spectator.global_position = player.global_position + Vector3.RIGHT * 1.5
	player.attack_step = 1
	player._resolve_melee_hit()
	_check(dummy.hp < dummy.max_hp and spectator.hp < spectator.max_hp and player.combo_count == 1
		and player.is_local_hitstop_active() and dummy.is_local_hitstop_active() and spectator.is_local_hitstop_active()
		and arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0, "one melee swing slows every victim and awards one combo")
	arena.fighters.erase(spectator)
	spectator.apply_local_hitstop(0.04, 0.5)
	var start := Time.get_ticks_usec()
	spectator.apply_local_hitstop(5.0, 0.0)
	var cap := roundi(CombatFeelConfig.MAX_LOCAL_HITSTOP * 1_000_000.0)
	_check(spectator._local_hitstop_until_usec >= start + cap and spectator._local_hitstop_until_usec <= Time.get_ticks_usec() + cap
		and is_equal_approx(spectator.anim_player.speed_scale, CombatFeelConfig.MIN_LOCAL_TIME_SCALE), "direct hitstop clamps duration and rate")
	spectator._finish_ko()
	spectator.apply_local_hitstop(0.1)
	_check(not spectator.is_local_hitstop_active() and spectator.anim_player.speed_scale == 1.0, "KO clears hitstop and rejects reapplication")
	spectator.reset_for_new_round(Vector3.ZERO, Vector3.RIGHT)
	spectator.apply_local_hitstop(0.1)
	arena.remove_child(spectator)
	_check(not spectator.is_local_hitstop_active() and spectator.anim_player.speed_scale == 1.0, "exit tree immediately restores animation speed")
	spectator.free()

func _skeleton_rig_safety() -> void:
	var rig := FighterSkeletonRig.new()
	var model := Node3D.new()
	model.name = "QARigModel"
	add_child(model)
	# 未绑定即 tick(null)/reset/dispose 安全（_skeleton 为空时提前返回，不解引用 fighter）。
	rig.tick(null, STEP)
	rig.reset_for_round()
	rig.dispose()
	# 空节点（无 Skeleton3D）与 null bind 均不产生子节点；headless 直接短路。
	rig.bind(model)
	rig.bind(null)
	rig.tick(null, STEP)
	rig.reset_for_round()
	_check(not bool(rig.get("_built")) and model.get_child_count() == 0, "empty/headless bind creates no skeleton nodes")
	# 反复 bind/dispose 不累积孤儿节点。
	for _i in range(3):
		rig.bind(model)
		rig.tick(null, STEP)
		rig.dispose()
	rig.reset_for_round()
	await get_tree().process_frame
	await get_tree().process_frame
	var skel: Variant = rig.get("_skeleton")
	_check(model.get_child_count() == 0 and (skel == null or not is_instance_valid(skel)), "rig dispose leaves no orphan nodes")
	_check(not bool(rig.get("_built")) and rig.get("_screen") == null and rig.get("_gaze_target") == null,
		"rig state fully reset after dispose")
	model.free()

func _cc0_root_fixed() -> void:
	var anim_player: AnimationPlayer = player.anim_player
	if not is_instance_valid(anim_player) or not anim_player.has_animation_library(&"cc0"):
		_check(false, "cc0 library installed for root-fixity check")
		return
	var library: AnimationLibrary = anim_player.get_animation_library(&"cc0")
	for key in CC0_CLIPS:
		if not library.has_animation(key):
			_check(false, "%s present for root-fixity" % key)
			continue
		var clip: Animation = library.get_animation(key)
		var root_track := -1
		for i in range(clip.get_track_count()):
			if clip.track_get_type(i) == Animation.TYPE_POSITION_3D and clip.track_get_path(i).get_subname(0) == &"root":
				root_track = i
		_check(root_track >= 0, "%s has root position track" % key)
		if root_track < 0:
			continue
		_check(clip.track_get_key_count(root_track) == 1, "%s root track single key (fixed origin)" % key)
		var base: Vector3 = clip.track_get_key_value(root_track, 0)
		var fixed: bool = base.is_finite()
		for f: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var sample: Vector3 = clip.position_track_interpolate(root_track, clip.length * f)
			if not sample.is_finite() or not sample.is_equal_approx(base):
				fixed = false
		_check(fixed, "%s root stays fixed across clip (no lateral drift)" % key)

func _vfx_custom_char_safety() -> void:
	# 未知自定义角色：spawn_hit_spark 安全返回钢色火花，不报错。
	var fx: Node3D = VfxLibrary.spawn_hit_spark(arena, Vector3.UP * 2.0, false, "kimi_custom")
	_check(fx == null or is_instance_valid(fx), "unknown custom char hit spark returns safely")
	if fx != null:
		_check(fx.scene_file_path.ends_with("hit_spark_steel.tscn"), "unknown char defaults to steel spark")
		fx.queue_free()
	# heavy 优先金火花（与角色数据无关）。
	var heavy_fx: Node3D = VfxLibrary.spawn_hit_spark(arena, Vector3.UP * 2.0, true, "kimi_custom")
	if heavy_fx != null:
		_check(heavy_fx.scene_file_path.ends_with("hit_spark.tscn"), "heavy hit uses gold spark")
		heavy_fx.queue_free()
	# 反写死：内置角色由 GameState.spark_style 驱动，新角色通过 CombatFeelConfig 注册 spark_style=gold 即获金火花，无需改 VfxLibrary。
	var claude_fx: Node3D = VfxLibrary.spawn_hit_spark(arena, Vector3.UP * 2.0, false, "claude")
	var builtin_gold: bool = claude_fx != null and claude_fx.scene_file_path.ends_with("hit_spark.tscn")
	if claude_fx != null:
		claude_fx.queue_free()
	CombatFeelConfig.register_character_profile(
		"kimi_custom",
		{"primary": Color("#F0C848"), "core": Color("#FFF4C2"), "rim": Color("#C27A18")},
		{"E": {"spark_style": "gold"}}
	)
	var gold_fx: Node3D = VfxLibrary.spawn_hit_spark(arena, Vector3.UP * 2.0, false, "kimi_custom")
	var data_driven: bool = builtin_gold and gold_fx != null and gold_fx.scene_file_path.ends_with("hit_spark.tscn")
	if gold_fx != null:
		gold_fx.queue_free()
	CombatFeelConfig.unregister_character_profile("kimi_custom")
	_check(data_driven, "spark style is data-driven from GameState/CombatFeelConfig (anti-hardcode)")

func _domain_cutin_custom_char() -> void:
	# 模拟第 5 个未知角色：验证 DomainCutin 篆印/配色/文案走优雅兜底，不崩溃不空白。
	var dc := DomainCutin.new()
	add_child(dc)
	dc._play_banner_cutin("kimi_custom")
	var ok: bool = dc._banner_active and not dc._banner_title.text.is_empty() \
		and not dc._banner_sub.text.is_empty() and not dc._banner_rule.text.is_empty() \
		and dc._seal != null and dc._banner_bar != null and is_finite(dc._banner_bar.pri.r)
	dc.stop_cutin()
	remove_child(dc)
	dc.free()
	_check(ok, "DomainCutin renders unknown custom char with safe fallback theme")

# ---- Round 6：/goal 新功能回归（技能打断返还 / 空中取消配额 / 障碍遮挡 / 屏效与结界涟漪）----

## 前摇未打出即被打断：CD/蓝量/大招/last_cast_slot 全额返还；正常释放后受击绝不退 CD。
func _skill_interrupt_refund() -> void:
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	player.reset_for_new_round(player.global_position, dummy.global_position)
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	player.ult = 40.0
	player.invuln_timer = 0.0
	player.shield_timer = 0.0
	var mp_before: float = player.mp
	var ult_before: float = player.ult
	var last_before: String = player.last_cast_slot
	var cast_ok: bool = player.try_skill("Q")
	_check(cast_ok and player.state_name == "cast" and not player.cast_fired, "Q enters unfired windup")
	_check(float(player.cooldowns["Q"]) > 0.0 and player.mp < mp_before, "windup consumes CD and MP")
	player.take_hit(18.0, Vector3.LEFT * 3.0, false, dummy)
	_check(is_equal_approx(float(player.cooldowns["Q"]), 0.0), "interrupt refunds Q cooldown to zero")
	_check(is_equal_approx(player.mp, mp_before), "interrupt refunds MP in full")
	_check(is_equal_approx(player.ult, ult_before), "interrupt restores pre-cast ult (no free gain)")
	_check(player.last_cast_slot == last_before, "interrupt restores last_cast_slot")
	# 反向防 Bug：前摇正常释放（cast_fired）后再受击，CD 保持不被错误清空，杜绝无限刷新。
	player.reset_for_new_round(player.global_position, dummy.global_position)
	player.mp = player.max_mp
	player.ult = 40.0
	player.invuln_timer = 0.0
	player.shield_timer = 0.0
	var fire_ok: bool = player.try_skill("Q")
	for _i in range(12):
		player._update_cast(STEP)
	_check(fire_ok and player.cast_fired, "Q fires after windup steps")
	var cd_fired: float = float(player.cooldowns["Q"])
	player.take_hit(18.0, Vector3.LEFT * 3.0, false, dummy)
	_check(cd_fired > 0.0 and is_equal_approx(float(player.cooldowns["Q"]), cd_fired),
		"released cast keeps CD on hit (no infinite refresh)")
	player.reset_for_new_round(player.global_position, dummy.global_position)

## 连跳/空闪配额、air_charges_changed 信号、闪避/施法后摇取消窗口、攀岩攻技一致性。
func _air_cancel_and_charges() -> void:
	_check(FighterController.MAX_JUMPS == 2 and FighterController.MAX_AIR_DASHES == 1,
		"air quota constants are 2 jumps / 1 air dash")
	GameState.training_dummy_mode = 0
	var sig: Dictionary = {"count": 0, "last": []}
	var cb := func(j: int, mj: int, d: int, md: int) -> void:
		sig["count"] = int(sig["count"]) + 1
		sig["last"] = [j, mj, d, md]
	player.air_charges_changed.connect(cb)
	var spawn := Vector3(-4.0, 0.05, 0.0)
	var face := Vector3(4.0, 0.05, 0.0)
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	for _i in range(3):
		await get_tree().physics_frame
	_check(player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"grounded start with full air charges")
	# 地面跳 -> 空中二段跳 -> 空中 Shift：配额逐级扣减并广播信号。
	player._perform_jump()
	_check(player.jumps_left == 1, "ground jump consumes one charge")
	player._physics_process(STEP)
	_check(not player.is_on_floor(), "airborne after jump step")
	player._coyote_timer = 0.0
	player._perform_jump()
	_check(player.jumps_left == 0, "double jump consumes last charge")
	_check(player.try_dodge(Vector3.RIGHT), "air dash allowed with quota")
	_check(player.air_dashes_left == 0, "air dash consumes quota")
	player.state_name = "jump"
	_check(not player.try_dodge(Vector3.RIGHT), "second air dash rejected at zero quota")
	_check(int(sig["count"]) >= 3 and (sig["last"] as Array) == [0, 2, 0, 1],
		"air_charges_changed broadcasts current quota")
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 1.0
	var prior_dir := player.dodge_dir
	_check(not player.try_skill("Q") and not player.try_dodge(Vector3.LEFT) and player.parkour.is_climbing
		and player.state_name == "climb" and player.dodge_dir == prior_dir, "rejected skill/dash cannot detach a climber or steal facing")
	player.parkour.cancel_traversal()
	player.cooldowns["Q"] = 0.0
	# 落地回满 2/1。
	player.global_position = spawn
	player.velocity = Vector3.ZERO
	player.state_name = "jump"
	for _i in range(10):
		player._physics_process(STEP)
	_check(player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"landing refills air charges to 2/1")
	# 闪避取消窗口：技能仍需 0.12s 前摇；跳跃从第 1 帧（dodge_elapsed == 0）起即可随时取消，不再有 0.14s 锁。
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	player.try_dodge(Vector3.RIGHT)
	player.dodge_elapsed = 0.05
	_check(not player._can_cancel_into("skill") and player._can_cancel_into("jump"),
		"dodge allows jump cancel from frame zero while skill stays locked")
	player.dodge_elapsed = 0.15
	_check(player.try_skill("Q"), "skill cancels dodge after 0.15s")
	player.state_name = "dodge"
	player.dodge_elapsed = 0.05
	player.state_timer = 0.27
	_check(player._can_jump(), "jump cancels dodge from frame zero")
	# 施法释放后摇（cast_release_at + 0.16）可取消接闪避/攻击/跳/技能。
	player.state_name = "idle"
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	player.try_skill("Q")
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	_check(player._can_cancel_into("dodge") and player._can_cancel_into("attack") and player._can_jump(),
		"cast recovery cancelable into dodge/attack/jump")
	_check(player.try_dodge(Vector3.RIGHT), "dodge out of cast recovery")
	player.state_name = "cast"
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	_check(player.try_attack(), "attack out of cast recovery")
	player.state_name = "cast"
	player.cast_fired = true
	player.cast_elapsed = player.cast_release_at + 0.16
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(player.try_skill("Q"), "skill out of cast recovery")
	# 攀岩攻技 100% 一致：攻击与技能都先脱离墙面再成功出招。
	player.reset_for_new_round(spawn, face)
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(player.try_attack(), "attack exits climb")
	_check(not player.parkour.is_climbing and player.state_name == "attack", "attack detaches wall")
	player.state_name = "climb"
	player.parkour.is_climbing = true
	player.cooldowns["Q"] = 0.0
	player.mp = player.max_mp
	_check(player.try_skill("Q"), "skill exits climb")
	_check(not player.parkour.is_climbing and player.state_name == "cast", "skill detaches wall identically")
	player.air_charges_changed.disconnect(cb)
	player.reset_for_new_round(spawn, face)

## 闪避 ↔ 跳跃双向即时衔接回归：
## 地面闪避第 1 帧/中段按跳立即取消进跳跃（清理无敌与收势、继承封顶惯性、保留二段跳）；
## 起跳第 1 帧/上升期/下落期/二段跳后按闪避立即触发空中闪避（抑制坠落速度）；
## 完整连段「地面起跳 → 空中闪避 → 闪避中立即二段跳」流畅成功；
## 触屏虚拟按键 trigger_virtual_action 与键盘同权；落地后双配额回满。
func _dodge_jump_bidirectional() -> void:
	var spawn := Vector3(-4.0, 0.05, 0.0)
	var face := Vector3(4.0, 0.05, 0.0)
	arena.match_state = "fighting"

	# —— 地面闪避 → 跳：第 1 帧（dodge_elapsed == 0）与中段按跳均立即取消进入跳跃 ——
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	for _i in range(3):
		await get_tree().physics_frame
	player.try_dodge(Vector3.RIGHT)
	_check(player.state_name == "dodge" and player.dodge_elapsed == 0.0 and player._dodge_invulnerable,
		"ground dodge entered with invulnerability at frame zero")
	_check(player._can_cancel_into("jump") and player._can_jump(), "jump cancel available at dodge frame zero")
	player._perform_jump()
	_check(player.state_name == "jump" and player.jumps_left == 1 and player.velocity.y > 9.5,
		"frame-zero dodge cancels into a full ground jump keeping the double jump")
	_check(not player._dodge_invulnerable and player.invuln_timer == 0.0 and player.dodge_elapsed == 0.0
		and player.dodge_recovery_timer == 0.0, "dodge invuln/elapsed/recovery fully cleared on jump cancel")

	# 中段闪避跳：继承水平冲刺惯性（方向一致、速度封顶 2 倍移速）。
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player.try_dodge(Vector3.RIGHT)
	player._update_dodge(STEP * 6.0)
	var dash_flat := Vector2(player.velocity.x, player.velocity.z)
	player._perform_jump()
	var jump_flat := Vector2(player.velocity.x, player.velocity.z)
	_check(player.state_name == "jump" and player.jumps_left == 1 and dash_flat.length() > 1.0
		and jump_flat.dot(dash_flat) > 0.0 and jump_flat.length() <= player.move_speed * 2.0 + 0.001,
		"mid-dodge jump keeps dash inertia with capped speed")

	# —— 跳跃 → 闪避：起跳第 1 帧 / 上升期 / 下落期 / 二段跳后全部即时触发空中闪避 ——
	# 起跳第 1 帧（takeoff_timer > 0 且仍在上冲）。
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player._perform_jump()
	_check(player.takeoff_timer > 0.0 and player.velocity.y > 0.0, "takeoff window open at jump frame zero")
	var dodge_t0 := player.try_dodge(Vector3.RIGHT)
	_check(dodge_t0 and player.state_name == "dodge", "dodge triggers inside the takeoff window")

	# 上升期（takeoff 已结束、速度仍向上）。
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player._perform_jump()
	for _i in range(12):
		player._physics_process(STEP)
	_check(not player.is_on_floor() and player.takeoff_timer == 0.0 and player.velocity.y > 0.0,
		"rising phase past takeoff")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_rise := player.try_dodge(Vector3.RIGHT)
	_check(dodge_rise and player.state_name == "dodge" and player.air_dashes_left == 0,
		"air dodge fires during rise and consumes the air quota")

	# 下落期：空中闪避立即抑制坠落速度。
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player._perform_jump()
	for _i in range(40):
		player._physics_process(STEP)
	_check(not player.is_on_floor() and player.velocity.y < 0.0, "falling phase reached")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_fall := player.try_dodge(Vector3.RIGHT)
	_check(dodge_fall and player.state_name == "dodge", "air dodge fires during fall")
	player._physics_process(STEP)
	_check(player.velocity.y >= -1.26 and player.velocity.y <= -1.14,
		"air dodge suppresses falling speed on the trigger frame")

	# 二段跳后按闪避。
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player._perform_jump()
	player._coyote_timer = 0.0
	player._physics_process(STEP)
	player._physics_process(STEP)
	player._perform_jump()
	_check(player.jumps_left == 0 and player.velocity.y > 9.0, "double jump executed mid-air")
	player.air_dashes_left = FighterController.MAX_AIR_DASHES
	var dodge_dj := player.try_dodge(Vector3.RIGHT)
	_check(dodge_dj and player.state_name == "dodge" and player.air_dashes_left == 0,
		"air dodge fires right after the double jump")

	# —— 完整连段：地面起跳 → 空中闪避 → 闪避中立即二段跳 ——
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player._perform_jump()
	player._coyote_timer = 0.0
	player._physics_process(STEP)
	player._physics_process(STEP)
	_check(not player.is_on_floor() and player.jumps_left == 1, "chain: airborne with one jump left")
	player.try_dodge(Vector3.RIGHT)
	player._update_dodge(STEP)
	var chain_dash := Vector2(player.velocity.x, player.velocity.z)
	_check(player.state_name == "dodge" and player.air_dashes_left == 0 and chain_dash.length() > 1.0,
		"chain: air dodge active with clear horizontal displacement")
	var chain_can := player._can_jump()
	player._perform_jump()
	var chain_flat := Vector2(player.velocity.x, player.velocity.z)
	_check(chain_can and player.state_name == "jump" and player.jumps_left == 0 and player.velocity.y > 9.0
		and chain_flat.dot(chain_dash) > 0.0 and not player._dodge_invulnerable,
		"chain: jump cancels the air dodge immediately, consumes the last jump, keeps dash momentum")

	# —— 触屏虚拟按键 trigger_virtual_action：与键盘同权的双向即时衔接 ——
	player.reset_for_new_round(spawn, face)
	dummy.reset_for_new_round(face, spawn)
	player.input_buffer.clear()
	for _i in range(3):
		await get_tree().physics_frame
	player.trigger_virtual_action("jump")
	await get_tree().physics_frame
	_check(player.jumps_left == 1 and player.velocity.y > 9.0, "virtual jump executes at once")
	for _i in range(8):
		await get_tree().physics_frame
	player.trigger_virtual_action("dodge")
	await get_tree().physics_frame
	_check(player.state_name == "dodge" and player.air_dashes_left == 0,
		"virtual air dodge fires mid-jump without delay")
	player.trigger_virtual_action("jump")
	await get_tree().physics_frame
	_check(player.state_name == "jump" and player.jumps_left == 0 and player.velocity.y > 9.0,
		"virtual jump cancels the air dodge into a double jump")
	# 落地后双配额回满。
	player.global_position = Vector3(spawn.x, 0.05, spawn.z)
	player.velocity = Vector3.ZERO
	player.state_name = "jump"
	for _i in range(10):
		await get_tree().physics_frame
	_check(player.is_on_floor() and player.jumps_left == 2 and player.air_dashes_left == 1,
		"landing refills both air quotas after the virtual chain")

	# —— 蹬墙宽限期内空中闪避中按跳：跳必须入缓冲（旧逻辑被 parkour.is_busy() 吞键）——
	player.reset_for_new_round(spawn, face)
	for _i in range(3):
		await get_tree().physics_frame
	player.global_position = spawn + Vector3(0, 2.0, 0)
	player.velocity = Vector3.ZERO
	player._physics_process(STEP)
	_check(not player.is_on_floor(), "airborne fixture for wall-grace swallow case")
	player.try_dodge(Vector3.RIGHT)
	player.parkour._wall_grace = ParkourController.WALL_JUMP_GRACE
	player.input_buffer.clear()
	player.trigger_virtual_action("jump")
	var grace_buffered := false
	for entry in player.input_buffer:
		if str(entry["action"]) == "jump":
			grace_buffered = true
	_check(player.parkour.is_busy() and grace_buffered,
		"jump is buffered during dodge even when parkour is busy in the wall-jump grace window")
	player.parkour.cancel_traversal()
	player.reset_for_new_round(spawn, face)

func _cast_and_round_edges() -> void:
	var a := player.global_position
	var b := dummy.global_position
	player.state_name = "mantle"
	player.parkour.is_mantling = true
	player.parkour.is_edge_assist = true
	player.last_cast_slot = "R"
	player.ult = 30.0
	player.shield_timer = 0.5
	_check(player.try_skill("E") and not player.parkour.is_busy() and not player.try_attack() and not player.try_dodge(Vector3.RIGHT)
		and not player._can_jump() and not player.try_skill("Q"), "mantle detaches immediately and windup cannot self-cancel")
	player.collect_pickup("ult", 6.0)
	player.take_hit(12.0, Vector3.LEFT, true, dummy, 0.3)
	arena.trigger_local_hitstop(dummy, player, CombatFeelConfig.get_melee_profile(4))
	_check(player.silence_timer > 0.0 and player.hitstun_timer == 0.0 and player.cast_slot.is_empty() and not player.cast_fired
		and player.cooldowns.E == 0.0 and player.mp == player.max_mp and player.ult == 36.0 and player.last_cast_slot == "R",
		"shielded silence interrupts windup and preserves an independent ult pickup")
	_check(player.hp == player.max_hp - 3.0 and player._hit_light.light_color.b > player._hit_light.light_color.r,
		"critical flash preserves shield tint and quarter damage")
	player.reset_for_new_round(a, b)
	player.state_name = "jump"
	var began := player.try_skill("R")
	player.hitstun_timer = STEP * 0.5
	player._physics_process(STEP)
	_check(began and player.state_name != "cast" and player.cooldowns.R == 0.0 and player.mp == player.max_mp
		and player._pending_cast_refund.is_empty(), "sub-frame hitstun still refunds airborne R")

	player.reset_for_new_round(a, b)
	player.ult = player.max_ult
	player.last_cast_slot = "Q"
	var count := player.domains_cast_count
	began = player.try_skill("F")
	arena.domain_overlay.activate(player, a, 3.0, player.char_id)
	player._update_cast(player.cast_release_at)
	_check(began and player.domains_cast_count == count and player.ult == player.max_ult and player.cooldowns.F == 0.0
		and player.last_cast_slot == "Q" and not player.cast_fired and player.invuln_timer == 0.0 and player._training_release_frame == -1,
		"domain ownership changed during windup refunds F without ghost invulnerability or active frame")
	arena.domain_overlay.cancel_all()
	player.reset_for_new_round(a, b)
	player.deep_think_timer = 1.0
	began = player.try_skill("Q")
	player.arena_ref = null
	player._update_cast(player.cast_release_at)
	player.arena_ref = arena
	_check(began and player.cooldowns.Q == 0.0 and not player.cast_fired and player.cast_slot.is_empty()
		and player.deep_think_timer == 1.0 and player._training_release_frame == -1, "lost spawn context rolls back without spending charged buff")

	player.reset_for_new_round(a, b)
	began = player.try_attack()
	player._update_attack(player.attack_duration * 0.35)
	var canceled := player.try_skill("E")
	player._tick_timers(0.8)
	_check(began and canceled and player.attack_step == 0, "canceling active melee cannot bank the next combo step forever")
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	dummy.air_dashes_left = 0
	began = dummy.try_skill("E")
	dummy._update_cast(dummy.cast_release_at)
	_check(began and dummy.cast_fired and dummy._surge_pending and dummy.state_name == "dodge"
		and dummy.air_dashes_left == 0 and player.hp == player.max_hp, "mobility E starts with no air dash and deals zero damage")
	dummy._update_dodge(0.13)
	var e_cd := float(dummy.cooldowns.E)
	_check(dummy.try_skill("Q") and not dummy._surge_pending and e_cd > 0.0 and dummy.cooldowns.E == e_cd,
		"canceling surge clears contact and keeps the released E cooldown")
	dummy.apply_local_hitstop(0.08, 0.1)
	dummy.play_victory()
	_check(dummy.cooldowns.Q == 0.0 and dummy.last_cast_slot == "E" and not dummy.is_local_hitstop_active()
		and dummy.anim_player.speed_scale == 1.0, "victory cancels pending Q and restores animation speed immediately")
	dummy.reset_for_new_round(b, a)
	dummy._rpc_skill_event("E", b, 0.0, Vector3.LEFT)
	dummy._tick_remote_action(dummy.cast_release_at)
	dummy._tick_remote_action(dummy.dodge_duration)
	_check(dummy.state_name == "idle" and not dummy._surge_pending and not dummy.remote_action_only, "remote surge retires with its dodge")
	dummy.reset_for_new_round(b, a)

	# 用未接入计分信号的替身触发同步致死，避免结束整个 QA 对局。
	var probe := FighterController.new()
	add_child(probe)
	probe.arena_ref = arena
	probe.char_id = player.char_id
	probe.char_info = player.char_info
	probe.team_id = dummy.team_id
	probe.global_position = a
	probe.hp = 1.0
	probe.last_cast_slot = "E"
	probe.domain_debuff_id = player.char_id
	var old_damage := player.total_damage_dealt
	arena.domain_overlay.activate(player, a, 3.0, player.char_id)
	probe._buffer_action("skill_q", Vector3.ZERO)
	_check(probe._consume_input_buffer() and probe.is_dead and probe.input_buffer.is_empty() and probe._pending_cast_refund.is_empty()
		and probe.cooldowns.Q == 0.0 and probe.mp == probe.max_mp - 8.0 and probe.last_cast_slot == "E",
		"lethal cast tax clears the input queue and refunds only the unspent skill")
	arena.domain_overlay.cancel_all()
	player.total_damage_dealt = old_damage
	probe.free()

## 大型建筑全挡 / 1~2 身位擦边放行 / 小型掩体严格阻挡（实跑真实物理射线 + 实跑弹道撞墙/放行）。
func _obstacle_occlusion_rules() -> void:
	if not ResourceLoader.exists(OBSTACLE_SIGHT_PATH):
		_check(false, "ObstacleSight.gd must exist")
		return
	var os_script: GDScript = load(OBSTACLE_SIGHT_PATH) as GDScript
	if os_script == null:
		_check(false, "ObstacleSight script loads")
		return
	var large_box := StaticBody3D.new()
	large_box.collision_layer = 1
	var lcs := CollisionShape3D.new()
	var lshape := BoxShape3D.new()
	lshape.size = Vector3(8.0, 4.0, 6.0)
	lcs.shape = lshape
	large_box.add_child(lcs)
	arena.add_child(large_box)
	large_box.global_position = Vector3(0.0, 2.0, 0.0)
	var small_cyl := StaticBody3D.new()
	small_cyl.collision_layer = 1
	var scs := CollisionShape3D.new()
	var sshape := CylinderShape3D.new()
	sshape.radius = 1.0
	sshape.height = 3.5
	scs.shape = sshape
	small_cyl.add_child(scs)
	arena.add_child(small_cyl)
	small_cyl.global_position = Vector3(20.0, 1.75, 0.0)
	# 复用下面两次物理同步。高空夹具与舞台自身的台体、柱子完全分离。
	var high := _qa_box(Vector3(0, 15, 0), Vector3(25.44, 5, 6))
	var thin := _qa_box(Vector3(15, 15, 2.7), Vector3(0.3, 6, 3.6))
	await get_tree().physics_frame
	await get_tree().physics_frame
	_check(bool(os_script.call("is_large_structure", large_box))
		and not bool(os_script.call("is_small_cover", large_box)), "large box classified as structure")
	_check(bool(os_script.call("is_small_cover", small_cyl))
		and not bool(os_script.call("is_large_structure", small_cyl)), "small cylinder classified as cover")
	var w3d: World3D = arena.get_world_3d()
	# 1) 大型建筑彻底挡住目标：中心与 ±1~2 身位全被遮蔽 → 必须阻挡，近战也不通。
	var full: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(-6.0, 1.2, 0.0), Vector3(6.0, 1.2, 0.0))
	var melee_blocked: bool = not bool(os_script.call("has_melee_los", w3d, Vector3(-6.0, 1.2, 0.0), Vector3(6.0, 1.2, 0.0)))
	_check(bool(full.get("blocked", false)) and not bool(full.get("edge_grace", true)) and melee_blocked,
		"large structure fully blocks center shot and melee LOS")
	# 2) 大型建筑仅遮挡 1~2 身位（z=2.6 < 半宽 3.0，但偏移 +0.9m 到 z=3.5 畅通）：放行并返回该建筑宽限 RID。
	var edge: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(-6.0, 1.2, 2.6), Vector3(6.0, 1.2, 2.6))
	var grace_rids: Variant = edge.get("grace_rids", [])
	_check(not bool(edge.get("blocked", true)) and bool(edge.get("edge_grace", false))
		and (grace_rids is Array and (grace_rids as Array).has(large_box.get_rid())),
		"1-2 body edge graze on large structure passes with grace RID")
	# 3) 小型掩体（圆柱 Ø2.0m）：哪怕旁边 1.1m 就是空地，也绝不放行，必须严挡！
	var small: Dictionary = os_script.call("evaluate_shot", w3d, Vector3(17.0, 1.2, 0.0), Vector3(23.0, 1.2, 0.0))
	_check(bool(small.get("blocked", false)) and not bool(small.get("edge_grace", true))
		and bool(small.get("small_cover", false)), "small cover strictly blocks despite easy sidestep")
	# 4) 实弹撞墙 vs 擦边宽限对比：无宽限弹道撞大型建筑即消亡；带 grace_rids 弹道顺利穿边通过！
	var p_wall := arena.spawn_projectile({
		"type": "orb", "owner": player, "arena": arena, "pos": Vector3(-5.0, 1.5, 0.0), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 0.5, "life": 2.0, "color": Color.CYAN,
	})
	var p_grace := arena.spawn_projectile({
		"type": "orb", "owner": player, "arena": arena, "pos": Vector3(-5.0, 1.5, 2.6), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 0.5, "life": 2.0, "color": Color.CYAN,
		"grace_rids": [large_box.get_rid()],
	})
	var p_small := arena.spawn_projectile({
		"type": "giant_whale", "owner": player, "arena": arena, "pos": Vector3(17.5, 1.5, 0.0), "dir": Vector3.RIGHT,
		"speed": 30.0, "damage": 20.0, "radius": 1.0, "life": 2.0, "pierce": true, "color": Color.CYAN,
	})
	for _i in range(12):
		if is_instance_valid(p_wall) and not p_wall.is_queued_for_deletion():
			p_wall._process(0.03)
		if is_instance_valid(p_grace) and not p_grace.is_queued_for_deletion():
			p_grace._process(0.03)
		if is_instance_valid(p_small) and not p_small.is_queued_for_deletion():
			p_small._process(0.03)
	var wall_stopped: bool = (not is_instance_valid(p_wall)) or p_wall.is_queued_for_deletion()
	var grace_passed: bool = is_instance_valid(p_grace) and not p_grace.is_queued_for_deletion() and p_grace.global_position.x > 4.0
	var small_stopped: bool = (not is_instance_valid(p_small)) or p_small.is_queued_for_deletion()
	_check(wall_stopped, "projectile stops on fully occluding large building")
	_check(grace_passed, "edge-graced projectile passes grazed large building cleanly")
	_check(small_stopped, "even piercing signature projectile stops on small cover")
	# 5) 瞬发 R 技能（whale R）隔大型建筑 / 小掩体绝不隔墙吸伤；AI 隔小掩体拒绝对墙盲射 Q 并触发侧移绕掩体。
	var old_p_pos := player.global_position
	var old_d_pos := dummy.global_position
	player.reset_for_new_round(Vector3(-6.0, 0.05, 0.0), Vector3(6.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(6.0, 0.05, 0.0), Vector3(-6.0, 0.05, 0.0))
	player.opponent = dummy
	dummy.opponent = player
	dummy.invuln_timer = 0.0
	var hp_behind_wall := dummy.hp
	player._execute_skill("R", Vector3.RIGHT)
	_check(is_equal_approx(dummy.hp, hp_behind_wall), "whale R instant AoE blocked by large building")
	player.reset_for_new_round(Vector3(17.0, 0.05, 0.0), Vector3(23.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(23.0, 0.05, 0.0), Vector3(17.0, 0.05, 0.0))
	dummy.invuln_timer = 0.0
	var hp_behind_cover := dummy.hp
	player._execute_skill("R", Vector3.RIGHT)
	_check(is_equal_approx(dummy.hp, hp_behind_cover), "whale R instant AoE blocked by small cover")
	if is_instance_valid(arena.p2_ai):
		var ai: FighterAI = arena.p2_ai
		var old_diff := ai.difficulty
		ai.difficulty = 1
		ai.reset_timers()
		ai._op = player
		ai._update_geometry()
		dummy.cooldowns["Q"] = 0.0
		dummy.mp = dummy.max_mp
		var ai_shot_ok: bool = ai._cast("Q", Vector3.LEFT)
		_check(not ai_shot_ok and is_equal_approx(float(dummy.cooldowns["Q"]), 0.0) and ai._obstacle_strafe_timer > 0.0,
			"FighterAI refuses blind Q through small cover and triggers obstacle strafe")
		ai.difficulty = old_diff
		ai.reset_timers()
	_roof_and_sweep_edges(high, thin)
	_camera_edges()
	player.reset_for_new_round(old_p_pos, old_d_pos)
	dummy.reset_for_new_round(old_d_pos, old_p_pos)
	high.free()
	thin.free()
	arena._update_camera(0.0, true)
	for p in [p_wall, p_grace, p_small]:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			p.queue_free()
	await get_tree().process_frame
	arena.remove_child(large_box)
	large_box.free()
	arena.remove_child(small_cyl)
	small_cyl.free()

func _qa_box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	arena.add_child(body)
	body.global_position = center
	return body

func _roof_and_sweep_edges(high: StaticBody3D, thin: StaticBody3D) -> void:
	var world := arena.get_world_3d()
	var near_edge := ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 1.3), Vector3(14, 15, 1.3))
	var deep := ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 1.1), Vector3(14, 15, 1.1))
	_check(ObstacleSight.is_large_structure(high) and near_edge.edge_grace and near_edge.grace_rids.has(high.get_rid())
		and deep.blocked and not deep.edge_grace, "GIANT wall accepts a 1.7m graze but rejects 1.9m penetration")
	var stacked := ObstacleSight.evaluate_shot(world, Vector3(-14, 15, 2.7), Vector3(16, 15, 2.7))
	_check(stacked.blocked and stacked.small_cover and stacked.grace_rids.is_empty()
		and not ObstacleSight.has_melee_los(world, Vector3(-14, 15, 2.7), Vector3(16, 15, 2.7)),
		"a second small cover on the true line defeats large-edge grace for shots and melee")
	_check(not ObstacleSight.has_melee_los(world, Vector3(0, 18, 2.7), Vector3(1, 15, 2.7))
		and not ObstacleSight.has_melee_los(world, Vector3(15, 18.1, 2.7), Vector3(15, 17.9, 2.7)),
		"steep roof and shallow small-cover top are both solid")
	var chest := Vector3(14.7, 15, 2.7)
	_check(ObstacleSight.clamp_spawn(world, chest, Vector3(16, 15, 2.7), []).is_equal_approx(chest),
		"sub-margin muzzle clamp never pushes a projectile through the wall")
	var roof_shot := arena.spawn_projectile({"owner": player, "arena": arena, "pos": Vector3(0, 17.55, 0),
		"dir": Vector3(1, -0.1, 0), "speed": 20.0, "grace_rids": []})
	roof_shot._process(0.05)
	_check(roof_shot.is_queued_for_deletion(), "shallow per-frame sweep still stops at a high roof")
	roof_shot.free()

	var a := Vector3(14.2, 14.05, 2.7)
	var b := Vector3(15.8, 14.05, 2.7)
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	player.attack_step = 4
	player._resolve_melee_hit()
	_check(dummy.hp == dummy.max_hp and player.combo_count == 0 and player.ult == 0.0, "thin cover prevents melee damage and combo credit")
	var bolt := arena.spawn_projectile({"owner": player, "arena": arena, "pos": a + Vector3.UP * 0.95,
		"dir": Vector3.RIGHT, "speed": 20.0, "radius": 1.2, "pierce": true, "grace_rids": [thin.get_rid()]})
	bolt._process(0.01)
	_check(not bolt.is_queued_for_deletion() and bolt.hit_targets.is_empty() and dummy.hp == dummy.max_hp,
		"piercing radius cannot hit a hidden chest before the projectile center reaches cover")
	bolt._process(0.04)
	_check(bolt.is_queued_for_deletion() and dummy.hp == dummy.max_hp, "stale grace RID cannot exempt small cover")
	bolt.free()
	var before := arena.rain_timers.size()
	var spawned := arena.spawn_gemini_supernova(player, Vector3.RIGHT, 7, 1.0)
	var safe := spawned and arena.rain_timers.size() == before + 7
	for i in range(before, arena.rain_timers.size()):
		var star: Dictionary = arena.rain_timers[i]
		var start: Vector3 = star.pos
		safe = safe and start.is_finite() and start.x < 14.85 and start.x >= a.x
		safe = safe and float(star.delay) >= (i - before) * 0.02
	arena.rain_timers.resize(before)
	_check(safe, "all seven supernova muzzles remain on the caster side and stagger by index")

func _camera_edges() -> void:
	var old_shake := AudioManager.camera_shake_enabled
	var old_radius := arena.arena_builder.arena_radius
	var old_lock := player.lock_on
	var old_winner := arena._winner
	AudioManager.camera_shake_enabled = false
	var corner := arena._clear_camera_path(Vector3(14, 15, 4.56), Vector3(16, 15, 4.56))
	_check(corner.x < 14.85 and corner.x >= 14.0, "camera near plane clears a corner missed by its center ray")
	player.set_lock_on(false)
	arena._update_camera(0.0, true)
	arena.free_cam_yaw = PI * 0.5
	arena._update_camera(0.0, true)
	_check(arena.camera.global_position.x < 14.85 and arena.camera.global_transform.is_finite(), "free camera stays on the player side of cover")
	arena._winner = player
	arena.cam_current_pos = Vector3(16, 15, 2.7)
	arena._orbit_winner(STEP)
	_check(arena.camera.global_position.x < 14.85 and arena.camera.global_position.is_equal_approx(arena.cam_current_pos),
		"winner orbit writes its wall correction back to the follow position")
	arena._winner = old_winner
	arena.arena_builder.arena_radius = GameState.ARENA_RADIUS_GIANT
	var center := Vector3.UP * 24.0
	player.reset_for_new_round(center, center + Vector3.FORWARD)
	dummy.reset_for_new_round(center + Vector3.FORWARD * 44.0, center)
	player.set_lock_on(true)
	arena._update_camera(0.0, true)
	var smooth := arena._giant_cam_pull > 0.0 and arena._giant_cam_lift > 0.0
	dummy.global_position = center + Vector3.BACK * 44.0
	for i in range(42):
		var last := arena.camera.global_position
		arena._update_camera(STEP)
		var pos := arena.camera.global_position
		var span := Vector2(pos.x, pos.z).length()
		smooth = smooth and span > 4.0 and span <= GameState.ARENA_RADIUS_GIANT + 1.8 and last.distance_to(pos) < 3.0
	_check(smooth and arena.camera.global_position.z < 0.0, "opposite GIANT lock switch orbits the player without crossing the pivot")
	dummy.global_position = center + Vector3.UP * 4.0
	arena.cam_current_look = Vector3(NAN, 0, 0)
	arena._update_camera(STEP)
	_check(arena.camera.global_transform.is_finite() and arena.lock_reticle.global_transform.is_finite(),
		"vertical lock recovers a nonfinite look cache without a singular basis")
	AudioManager.camera_shake_enabled = true
	arena._on_shake_changed(false)
	arena.trigger_camera_punch(Vector3.RIGHT, 0.6, 2.6)
	arena.trigger_camera_punch(Vector3.LEFT, 0.05, 0.25)
	arena.trigger_fov_punch(NAN)
	arena.add_screen_shake(NAN)
	_check(arena._push.x > 0.0 and arena._fov_peak == -2.6 and is_finite(arena.shake_amount),
		"weak follow-up cannot erase a heavy punch and invalid feedback cannot poison the camera")
	arena._on_shake_changed(false)
	AudioManager.camera_shake_enabled = old_shake
	arena.arena_builder.arena_radius = old_radius
	player.set_lock_on(old_lock)

## 第三批全屏冲击波/径向模糊/色散/故障抖动自然衰减归零；结界涟漪在开放/封闭/无头下安全。
func _screen_fx_and_domain_ripple() -> void:
	_check(arena.screen_fx != null, "arena owns ScreenFxLayer")
	if arena.screen_fx == null:
		return
	var fx = arena.screen_fx
	fx.clear_all()
	fx.trigger_shockwave(Vector2(0.5, 0.5))
	fx.trigger_radial_blur(Vector2(0.5, 0.5))
	fx.trigger_chromatic()
	fx.trigger_glitch()
	_check(fx.get_active_effects().size() == 4, "all four screen pulses active")
	for _i in range(5):
		fx._process(0.25)
	_check(fx.get_active_effects().is_empty() and not fx.visible, "screen pulses decay to zero and hide")
	fx.trigger_shockwave()
	fx.clear_all()
	_check(fx.get_active_effects().is_empty() and not fx.visible, "clear_all empties and hides")
	# 未激活时调用涟漪安全空操作；开放/封闭领域下调用均不报错（无头渲染守卫内部短路）。
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	arena.domain_overlay.trigger_barrier_ripple(Vector3(10.0, 1.2, 0.0))
	var old_barrier: int = int(GameState.domain_barrier_mode)
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	arena.activate_domain(player, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	var closed_ok: bool = arena.domain_overlay.is_active and arena.domain_overlay.is_closed_barrier
	arena.domain_overlay.trigger_barrier_ripple(Vector3(10.0, 1.2, 0.0))
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	arena.activate_domain(player, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	var open_ok: bool = arena.domain_overlay.is_active and not arena.domain_overlay.is_closed_barrier
	arena.domain_overlay.trigger_barrier_ripple(Vector3(10.0, 1.2, 0.0))
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	GameState.domain_barrier_mode = old_barrier
	_check(closed_ok and open_ok, "barrier ripple safe in closed and open domains")
	# 领域斩入暗场时隐藏背景 banner_label，结束后恢复，避免旧横幅透字；战绩评级走 MatchHistory 单源。
	arena.hud.show_banner("领域测试横幅", Color.WHITE, 1.0)
	arena.hud.set_cutin_dim(true)
	var hidden_in_cutin: bool = not arena.hud.banner_label.visible
	arena.hud.set_cutin_dim(false)
	var restored_after_cutin: bool = arena.hud.banner_label.visible
	arena.hud.banner_label.text = ""
	arena.hud.banner_timer = 0.0
	_check(hidden_in_cutin and restored_after_cutin, "HUD hides banner_label during DomainCutin and restores after")
	var hist_script = preload("res://scripts/autoload/MatchHistory.gd")
	_check(hist_script.compute_result_rank("胜", true, 1.0, 12, 900.0, 2) == "S+"
		and hist_script.compute_result_rank("负", true, 1.0, 12, 900.0, 2) == "A"
		and hist_script.compute_result_rank("负", true, 0.0, 0, 50.0, 0) == "B",
		"MatchHistory single-source result rank matches S+/A/B thresholds")

## 4P 混战切人（双击 Tab / 滚轮 / G）+ 鼠标自由镜头 + 镜头内软锁与技能自动锁定验收。
func _ffa_targeting_and_mouse_camera() -> void:
	var old_format := GameState.match_format
	var old_mode := GameState.mode
	var old_stage := GameState.selected_stage_id
	var old_slots: Array[String] = GameState.slot_chars.duplicate()
	GameState.match_format = GameState.MatchFormat.FFA_4P
	GameState.mode = GameState.GameMode.VS_AI
	GameState.selected_stage_id = "star_temple"
	GameState.slot_chars = ["whale", "claude", "chatgpt", "gemini"]
	var ffa: ArenaMain = ArenaMain.new()
	get_tree().root.add_child(ffa)
	await get_tree().process_frame
	_check_intro_choreography(ffa)
	ffa.match_state = "fighting"
	for f in ffa.fighters:
		f.set_physics_process(false)
	for ai in ffa.ai_controllers:
		ai.set_physics_process(false)

	var me: FighterController = ffa.get_local_fighter()
	var e1: FighterController = ffa.fighters[1]
	var e2: FighterController = ffa.fighters[2]
	var e3: FighterController = ffa.fighters[3]
	me.global_position = Vector3(0, 0.2, 0)
	e1.global_position = Vector3(0, 0.2, -12)   # 正北 (-Z)
	e2.global_position = Vector3(12, 0.2, 0)    # 正东 (+X)
	e3.global_position = Vector3(-12, 0.2, 0)   # 正西 (-X)
	me.opponent = e1
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)

	# 1. 4P 混战快速双击 Tab：不能锁回同一人，必须切到其他存活对手。
	ffa.handle_local_lock_toggle(me)
	_check(not me.lock_on, "4P FFA first Tab unlocks camera")
	ffa.handle_local_lock_toggle(me)
	_check(me.lock_on and me.opponent != e1, "4P FFA rapid double-Tab switches to a different enemy")

	# 2. cycle_local_target 连续 3 次正向切换遍历全部 3 名对手，反向切换回到上一名。
	var visited := {}
	var start_opp := me.opponent
	visited[start_opp.get_instance_id()] = true
	for _i in range(2):
		ffa.cycle_local_target(1)
		visited[me.opponent.get_instance_id()] = true
	_check(visited.size() == 3, "4P FFA cycle_local_target visits all 3 enemies without getting stuck")
	var before_rev := me.opponent
	ffa.cycle_local_target(-1)
	_check(me.opponent != before_rev, "4P FFA reverse cycle switches target cleanly")

	# 3. 自由镜头 + 鼠标转向镜头后，技能与普攻自动软锁镜头中的对手（e2 位于正东 +X）。
	me.opponent = e1
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)
	me.set_lock_on(false, false)
	ffa._update_camera(0.0, true)
	# 自由视角原本朝正北 (-Z，_camera_yaw=0)，鼠标右移让镜头转到朝正东 (+X，_camera_yaw=-PI/2)。
	var yaw_step: float = (PI * 0.5) / ffa.MOUSE_YAW_SENS
	ffa.apply_mouse_camera_delta(Vector2(yaw_step, -60.0))
	for _i in range(18):
		ffa._update_camera(STEP)
	var soft_e2 := ffa.get_soft_lock_target(me)
	_check(soft_e2 == e2, "mouse panning free camera onto e2 soft-locks e2")
	_check(ffa.lock_reticle.visible and not ffa._reticle_diamond.visible,
		"free camera soft-lock shows cyan inner reticle without hard-lock diamond")
	var aim_e2 := me.get_aim_direction()
	var dir_to_e2 := (e2.global_position - me.global_position).normalized()
	_check(Vector2(aim_e2.x, aim_e2.z).normalized().dot(Vector2(dir_to_e2.x, dir_to_e2.z).normalized()) > 0.96,
		"free camera get_aim_direction auto-aims at in-camera soft-lock target e2")
	me.mp = me.max_mp
	me.cooldowns["Q"] = 0.0
	var cast_ok := me.try_skill("Q")
	var facing_e2: Vector3 = -me.global_transform.basis.z
	_check(cast_ok and Vector2(facing_e2.x, facing_e2.z).normalized().dot(Vector2(dir_to_e2.x, dir_to_e2.z).normalized()) > 0.95,
		"free camera try_skill auto-faces and locks onto in-camera enemy e2")
	me._refund_unfired_cast(false)
	me.state_name = "idle"
	me.state_timer = 0.0

	# 4. 自由视角转向正西 (-X) 看向 e3 后再按 Tab 锁定，直接锁定镜头中的 e3。
	ffa._last_unlock_ms = -100000
	ffa.free_cam_yaw = PI * 0.5
	ffa.cam_user_yaw = 0.0
	ffa._update_camera(0.0, true)
	_check(ffa.get_soft_lock_target(me) == e3, "panning camera to e3 switches soft-lock to e3")
	ffa.handle_local_lock_toggle(me)
	_check(me.lock_on and me.opponent == e3, "re-locking Tab locks onto enemy currently in camera view (e3)")

	# 5. 自由视角转向正南 (+Z，无敌人方向) 时无软锁，且技能沿镜头前向瞄准。
	me.set_lock_on(false, false)
	ffa.free_cam_yaw = PI
	ffa.cam_user_yaw = 0.0
	ffa._update_camera(0.0, true)
	_check(ffa.get_soft_lock_target(me) == null and not ffa.lock_reticle.visible,
		"looking into empty direction clears soft-lock and hides reticle")
	var free_aim := me.get_aim_direction()
	var cam_aim := ffa.get_camera_aim_direction(me.global_position)
	_check(free_aim.dot(cam_aim) > 0.98, "empty-view free camera aim follows camera forward direction")

	# 6. 硬锁状态下鼠标微调偏航与俯仰生效且受限，静置后平滑回中。
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)
	ffa.apply_mouse_camera_delta(Vector2(180.0, -50.0))
	var yaw_offset := ffa.cam_user_yaw
	_check(absf(yaw_offset) > 0.1 and absf(yaw_offset) <= ffa.LOCK_CAM_YAW_LIMIT + 0.001,
		"hard-lock mode allows bounded mouse yaw micro-orbit")
	for _i in range(180):
		ffa._update_camera(STEP)
	_check(absf(ffa.cam_user_yaw) < absf(yaw_offset) * 0.25,
		"hard-lock mouse yaw offset eases back to center after stillness")

	_check_target_cycle(ffa)
	_check_pose_profiles(ffa)
	await _check_popup_lifecycle(ffa)
	_check_round_outcomes(ffa)
	ffa.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	GameState.match_format = old_format
	GameState.mode = old_mode
	GameState.selected_stage_id = old_stage
	GameState.slot_chars = old_slots

## 开场演出：4 角色姿态有限、不施法、不扣蓝、不吃输入；收势回待机；跨过倒计时进 fighting 且 4P 不慢放。
func _check_intro_choreography(ffa: ArenaMain) -> void:
	var old_scale := Engine.time_scale
	Engine.time_scale = 1.0
	ffa.match_state = "intro"
	ffa.intro_timer = ArenaMatchFlow.INTRO_SECONDS
	ffa._show_round_intro(1)
	var mp_before: Dictionary = {}
	for f in ffa.fighters:
		if ArenaMain._live(f):
			f.input_buffer.clear()
			mp_before[f.get_instance_id()] = f.mp
	# 推进数帧演出，让 intro_pose 真正落到 model_root。
	for _i in range(3):
		ArenaMatchFlow.update_clock(ffa, STEP)
	var finite_ok := true
	var no_action_ok := true
	for f in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		finite_ok = finite_ok and is_instance_valid(f.model_root) and f.model_root.transform.is_finite()
		no_action_ok = no_action_ok and f.state_name == "idle" and f.cast_slot.is_empty() \
			and not f.cast_fired and is_equal_approx(f.mp, float(mp_before.get(f.get_instance_id(), f.mp)))
	var me := ffa.get_local_fighter()
	if ArenaMain._live(me):
		me.input_buffer.clear()
		me.trigger_virtual_action("attack")
		no_action_ok = no_action_ok and me.input_buffer.is_empty()
	_check(finite_ok, "intro flourish drives finite pose on all four fighters")
	_check(no_action_ok, "intro flourish never casts or deducts MP or eats input")
	# 跨过倒计时末帧进入 fighting。
	while ffa.match_state == "intro" and ffa.intro_timer > 0.0:
		ArenaMatchFlow.update_clock(ffa, STEP)
	_check(ffa.match_state == "fighting", "intro countdown crosses into fighting state")
	_check(is_equal_approx(Engine.time_scale, 1.0), "4P intro keeps global time scale at 1.0")
	var settle_ok := true
	for f in ffa.fighters:
		if ArenaMain._live(f) and not f.is_dead:
			settle_ok = settle_ok and f.state_name == "idle" and is_instance_valid(f.model_root) \
				and f.model_root.transform.is_finite()
	_check(settle_ok, "intro settles every fighter back to idle with a finite pose")
	Engine.time_scale = old_scale

## 4P 环状切敌补充回归：环遍历 / 交叉跑位 / 准星脉冲归零 / 同方位排序确定性 / 远敌软锁优先 /
## 大幅转镜换硬锁 / 血量归零即换人 / 2v2 排除友军。
func _check_target_cycle(ffa: ArenaMain) -> void:
	var me := ffa.get_local_fighter()
	if not ArenaMain._live(me):
		return
	var enemies := ffa._sorted_living_enemies(me)
	_check(enemies.size() == 3, "4P FFA exposes all three living enemies")
	if enemies.size() < 3:
		return
	var saved: Dictionary = {}
	for f in ffa.fighters:
		if ArenaMain._live(f):
			saved[f.get_instance_id()] = {
				"pos": f.global_position, "rot": f.rotation.y, "hp": f.hp, "dead": f.is_dead,
				"team": f.team_id, "opp": f.opponent,
			}
	var old_lock := me.lock_on
	var old_opp := me.opponent
	var old_yaw := ffa.cam_user_yaw
	var old_idle := ffa._cam_mouse_idle_time
	var old_cam_pos := ffa.camera.global_position
	var old_cam_xform := ffa.camera.global_transform

	var a := enemies[0]
	var b := enemies[1]
	var c := enemies[2]

	# 1. 环状切敌遍历全部 3 名对手（含交叉跑位不卡同一人）。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -6)
	b.global_position = Vector3(6, 0.2, 0)
	c.global_position = Vector3(-6, 0.2, 0)
	ffa.remove_meta(ArenaTargeting.CYCLE_ORDER)
	me.opponent = a
	var visited := { a.get_instance_id(): true }
	for _i in range(3):
		ffa.cycle_local_target(1)
		visited[me.opponent.get_instance_id()] = true
	_check(visited.size() == 3, "Tab cycle traverses all three enemies without sticking")
	var before_cross := me.opponent
	var tmp := b.global_position
	b.global_position = c.global_position
	c.global_position = tmp
	ffa.cycle_local_target(1)
	_check(me.opponent != before_cross, "crossed enemy positions still switch to a different target")

	# 2. 准星脉冲：切换打时间戳并放大，结束归零并清除时间戳。
	ffa._notify_target_switched(me.opponent)
	_check(ffa.has_meta(ArenaTargeting.SWITCH_AT), "target switch stamps the reticle pulse timestamp")
	_check(ffa._reticle_diamond.scale.x > 1.0 and ffa._reticle_ring.scale.x > 1.0,
		"target switch expands the reticle pulse")
	ArenaTargeting._pulse(ffa, ArenaTargeting.PULSE_MS)
	_check(not ffa.has_meta(ArenaTargeting.SWITCH_AT), "reticle pulse clears its timestamp when finished")
	_check(ffa._reticle_diamond.scale.is_equal_approx(Vector3.ONE)
		and ffa._reticle_ring.scale.is_equal_approx(Vector3.ONE),
		"reticle pulse returns both meshes to unit scale")

	# 3. 同方位排序确定性：同角度近者在前，重复排序结果一致。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -5)
	b.global_position = Vector3(0, 0.2, -9)
	c.global_position = Vector3(8, 0.2, 0)
	var s1 := ffa._sorted_living_enemies(me)
	var s2 := ffa._sorted_living_enemies(me)
	var deterministic := s1.size() == s2.size()
	for i in mini(s1.size(), s2.size()):
		deterministic = deterministic and s1[i] == s2[i]
	var near_first := s1.find(a) < s1.find(b)
	_check(deterministic and near_first, "same-azimuth enemies sort deterministically with the nearer first")

	# 4. 镜头中心远敌软锁优先（近敌虽在锥内但更偏轴）。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -12)
	b.global_position = Vector3(5, 0.2, -8)
	c.global_position = Vector3(0, 0.2, 20)
	ffa.camera.global_position = Vector3(0, 4, 10)
	ffa.camera.look_at(Vector3(0, 1, -10), Vector3.UP)
	var center_pick := ffa.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST)
	_check(center_pick == a, "soft lock prefers the far enemy centered in camera over the near off-axis enemy")

	# 5. 大幅转镜换硬锁：硬锁下大幅偏航把准星带离当前目标时，重锁到镜头中心的敌人。
	me.set_lock_on(true, false)
	me.opponent = b
	a.global_position = Vector3(12, 0.2, 0)
	b.global_position = Vector3(0, 0.2, -12)
	c.global_position = Vector3(-12, 0.2, 0)
	ffa.cam_user_yaw = 0.6
	ffa._cam_mouse_idle_time = 0.0
	ffa.camera.global_position = Vector3(0, 4, 0)
	ffa.camera.look_at(Vector3(30, 0, 0), Vector3.UP)
	ArenaTargeting.refresh_opponent(ffa)
	_check(me.opponent == a, "large camera turn hard-relocks onto the enemy centered in view")

	# 6. 血量归零立刻切走。
	me.set_lock_on(true, false)
	me.opponent = b
	b.hp = 0.0
	b.is_dead = true
	ArenaTargeting.refresh_opponent(ffa)
	_check(me.opponent != b, "zero-HP opponent is dropped and retargeted immediately")

	# 7. 2v2 排除友军。
	var old_fmt := GameState.match_format
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	me.team_id = 0
	a.team_id = 0
	b.team_id = 1
	c.team_id = 1
	b.is_dead = false
	b.hp = b.max_hp
	var foes := ffa._living_enemies(me)
	var all_enemy := foes.size() == 2
	for e in foes:
		all_enemy = all_enemy and not GameState.are_allies(me.team_id, e.team_id, GameState.match_format)
	_check(all_enemy, "2v2 target cycle excludes allied fighters")
	GameState.match_format = old_fmt

	# 还原场景与角色状态。
	me.lock_on = old_lock
	me.opponent = old_opp
	ffa.cam_user_yaw = old_yaw
	ffa._cam_mouse_idle_time = old_idle
	ffa.camera.global_position = old_cam_pos
	ffa.camera.global_transform = old_cam_xform
	for f in ffa.fighters:
		if ArenaMain._live(f) and saved.has(f.get_instance_id()):
			var st: Dictionary = saved[f.get_instance_id()]
			f.global_position = st.pos
			f.rotation.y = st.rot
			f.hp = st.hp
			f.is_dead = st.dead
			f.team_id = st.team
			f.opponent = st.opp

## 4 角色风格档案差异 / 待机奔跑前倾与转向侧倾 / 着地压缩 / 胜利站姿均有限无 NaN，并安全复原角色状态。
func _check_pose_profiles(ffa: ArenaMain) -> void:
	var chars := [CombatIds.CHAR_CHATGPT, CombatIds.CHAR_CLAUDE, CombatIds.CHAR_GEMINI, CombatIds.CHAR_WHALE]
	var seen := {}
	var data_finite := true
	for cid in chars:
		var s: Dictionary = FighterVisualPose.style_for(cid)
		seen["%s|%s|%s|%s" % [s.poise, s.stride, s.win, s.guard]] = true
		for field: String in ["poise", "stride", "hang", "guard", "win"]:
			var v: Vector3 = s[field]
			data_finite = data_finite and v.is_finite()
		data_finite = data_finite and is_finite(float(s.idle_rate)) and is_finite(float(s.win_rate))
	_check(seen.size() == 4, "four character pose profiles are distinct")
	_check(data_finite, "pose profile constants are finite")
	_check(FighterVisualPose.style_for("deepseek") == FighterVisualPose.style_for(CombatIds.CHAR_WHALE),
		"deepseek aliases the whale pose profile")
	_check(FighterVisualPose.style_for("kimi_unknown") == FighterVisualPose.style_for(CombatIds.CHAR_CHATGPT),
		"unknown char falls back to the chatgpt pose profile")

	# 运行时：把每个角色依次驱动过待机 / 奔跑前倾+转向侧倾 / 着地压缩 / 胜利站姿，全程有限无 NaN。
	var saved: Array[Dictionary] = []
	var runtime_ok := true
	for f in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		saved.append({
			"f": f, "pos": f.global_position, "rot": f.rotation.y, "state": f.state_name,
			"hp": f.hp, "dead": f.is_dead, "vel": f.velocity,
			"landing": f.landing_timer, "impact": f.landing_impact, "anim": f.anim_cur,
		})
		f.is_dead = false
		f.hp = f.max_hp
		f.brake_timer = 0.0
		f._coast_left = 0.0
		# 待机。
		f.state_name = "idle"
		f.velocity = Vector3.ZERO
		f.prev_flat_vel = Vector3.ZERO
		f.prev_yaw = f.rotation.y
		FighterVisualPose.measure_motion(f, STEP)
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and is_instance_valid(f.model_root) and f.model_root.transform.is_finite()
		# 奔跑前倾 + 转向侧倾。
		f.state_name = "run"
		f.velocity = -f.global_transform.basis.z * f.move_speed
		f.prev_flat_vel = Vector3.ZERO
		f.prev_yaw = f.rotation.y
		FighterVisualPose.measure_motion(f, STEP)
		f.yaw_velocity = 1.2
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
		# 着地压缩缓冲。
		f.state_name = "idle"
		f.landing_timer = FighterController.LANDING_TIME
		f.landing_impact = 1.0
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
		# 胜利站姿。
		f.state_name = "victory"
		FighterVisualPose.victory_pose(f)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
	_check(runtime_ok, "procedural pose (idle/run/bank/landing/victory) stays finite for every fighter")
	var springs_ok := true
	for f in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		springs_ok = springs_ok and is_finite(f.spring_pitch) and is_finite(f.spring_roll) \
			and is_finite(f.spring_yaw) and is_finite(f.spring_y) and is_finite(f.spring_stretch) \
			and is_finite(f._breath_phase)
	_check(springs_ok, "pose spring state stays finite and NaN-free")

	# 安全复原角色状态，避免污染后续浮字与回合检查。
	for e in saved:
		var f: FighterController = e.f
		if not is_instance_valid(f):
			continue
		f._reset_visual_pose()
		f.global_position = e.pos
		f.rotation.y = e.rot
		f.state_name = e.state
		f.hp = e.hp
		f.is_dead = e.dead
		f.velocity = e.vel
		f.landing_timer = e.landing
		f.landing_impact = e.impact
		f.anim_cur = e.anim

## ArenaPopups 浮字生命周期：同目标防重叠、语义分层、清场零残留（不使用 create_timer）。
func _check_popup_lifecycle(ffa: ArenaMain) -> void:
	var me := ffa.get_local_fighter()
	if not ArenaMain._live(me):
		return
	me.flash_timer = 0.0
	ffa._clear_popups()

	# 同目标连击多条浮字 + 轻重语义：不叠在同一坐标。
	var origin := me.global_position + Vector3(0, 2.05, 0)
	ffa.spawn_damage_text(origin, 12, false, false)
	ffa.spawn_damage_text(origin, 34, false, false)
	ffa.spawn_damage_text(origin, 88, true, false)
	var me_id := me.get_instance_id()
	var same_target: Array = []
	for d in ffa.dmg_labels:
		if int(d.get("target_id", 0)) == me_id:
			same_target.append(d)
	var coords := {}
	for d in same_target:
		coords["%0.3f,%0.3f" % [float(d.lateral), float(d.lift)]] = true
	_check(same_target.size() == 3 and coords.size() == same_target.size(),
		"same-target combo popups spread to distinct coordinates")

	# 不同语义类型（轻/重/挑飞/格挡/闪避/治疗/领域）层级区分。
	var status_pos := Vector3(0, 8, 0)
	ffa.spawn_status_text(status_pos, "挑空!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "格挡!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "完美闪避!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "治疗 +50", Color.WHITE)
	ffa.spawn_status_text(status_pos, "阵法对顶!", Color.WHITE)
	var kinds := {}
	var prios := {}
	for d in ffa.dmg_labels:
		kinds[str(d.get("kind", ""))] = true
		prios[int(d.get("priority", 0))] = true
	var semantic_ok := true
	for k in ["light", "heavy", "launch", "guard", "perfect", "heal", "clash"]:
		semantic_ok = semantic_ok and kinds.has(k)
	_check(semantic_ok, "popup layering distinguishes light/heavy/launch/guard/dodge/heal/domain kinds")
	_check(prios.size() >= 6, "popup kinds map to distinct render-priority layers")

	# 清场后零残留（不含 create_timer，只用 process_frame 等 queue_free 完成）。
	ffa._clear_popups()
	await get_tree().process_frame
	await get_tree().process_frame
	var leftover := 0
	for child in ffa.get_children():
		if child is Label3D:
			leftover += 1
	_check(ffa.dmg_labels.is_empty() and leftover == 0 and ffa._popup_slot_idx == 0
		and not ffa.has_meta(ArenaPopups.POOL) and not ffa.has_meta(ArenaPopups.CLASH_SHOWN),
		"popup clear leaves zero residue")

## ArenaMatchFlow 回合收口：退场 / KO / 平局 / KO_Death 不被迟到动画覆盖 / LAN 非房主忽略本地裁决，
## 以及 4P/LAN 下 time_scale 恒为 1.0；并还原 GameState.mode / match_format 等全局状态。
func _check_round_outcomes(ffa: ArenaMain) -> void:
	var old_mode := GameState.mode
	var old_format := GameState.match_format
	var old_wins_p1 := GameState.round_wins_p1
	var old_wins_p2 := GameState.round_wins_p2
	var old_round_num := GameState.current_round_num
	var old_scale := Engine.time_scale
	var old_match_state := ffa.match_state
	var old_winner := ffa._winner
	var old_ko_loser := ffa._ko_loser
	Engine.time_scale = 1.0

	var fighters := ffa.fighters
	if fighters.size() < 4:
		Engine.time_scale = old_scale
		return
	var me := ffa.get_local_fighter()

	# 退场：只倒一人，对局继续，不进入 KO。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	ffa._winner = null
	fighters[1].is_dead = true
	fighters[1].hp = 0.0
	ffa._on_fighter_defeated(fighters[1])
	_check(ffa.match_state == "fighting" and ffa._winner == null,
		"single 4P elimination keeps the match running (退场 not KO)")

	# KO：只剩一人存活，判定胜者并进入 ko，4P 不慢放。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	for i in range(1, fighters.size()):
		fighters[i].is_dead = true
		fighters[i].hp = 0.0
	ffa._on_fighter_defeated(fighters[1])
	_check(ffa.match_state == "ko" and ffa._winner == me, "4P KO sets the last survivor as winner")
	_check(is_equal_approx(Engine.time_scale, 1.0), "4P KO never slows global time scale")

	# 平局：全员倒地，进入 over 且无胜者。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	for f in fighters:
		f.is_dead = true
		f.hp = 0.0
	ffa._on_fighter_defeated(fighters[0])
	_check(ffa.match_state == "over" and ffa._winner == null, "all-down 4P draw closes into over with no winner")

	# KO_Death 不被迟到动画覆盖。
	var probe := fighters[2]
	probe.is_dead = false
	probe.hp = probe.max_hp
	probe.state_name = "idle"
	probe.anim_cur = ""
	probe._finish_ko(false)
	var ko_clip := probe.anim_cur
	probe._play_anim("Idle", 0.1, 1.0)
	probe._play_anim("Run", 0.1, 1.0)
	probe._play_anim("Victory", 0.1, 1.0)
	_check(probe.state_name == "ko" and probe.is_dead and probe.anim_cur == ko_clip,
		"KO_Death resists late Idle/Run/Victory animation override")

	# 权威联机护栏：LAN 非房主忽略本地裁决。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	ffa._winner = null
	fighters[1].is_dead = true
	fighters[1].hp = 0.0
	GameState.mode = GameState.GameMode.LAN_CLIENT
	ffa._on_fighter_defeated(fighters[1])
	_check(ffa.match_state == "fighting" and ffa._winner == null,
		"LAN non-host ignores the local defeat verdict")

	# 还原全局与场景状态，避免污染后续测试。
	GameState.match_format = old_format
	GameState.mode = old_mode
	GameState.round_wins_p1 = old_wins_p1
	GameState.round_wins_p2 = old_wins_p2
	GameState.current_round_num = old_round_num
	Engine.time_scale = old_scale
	ffa.match_state = old_match_state
	ffa._winner = old_winner
	ffa._ko_loser = old_ko_loser
	_set_ffa_all_alive(ffa)

func _set_ffa_all_alive(ffa: ArenaMain) -> void:
	for f in ffa.fighters:
		if ArenaMain._live(f):
			f.is_dead = false
			f.hp = f.max_hp
			f.state_name = "idle"

## 个性化镜头：GameState 单一数据源 / 持久化 / ArenaMain 五参数实时消费 / 面板交互与零泄漏销毁。
## 全程备份并还原 user://settings.cfg 与内存默认值，不污染本机配置与后续测试。
func _camera_prefs_and_panel() -> void:
	var cfg_abs := ProjectSettings.globalize_path(GameState.SETTINGS_PATH)
	var had_cfg := FileAccess.file_exists(GameState.SETTINGS_PATH)
	var cfg_backup := FileAccess.get_file_as_bytes(GameState.SETTINGS_PATH) if had_cfg else PackedByteArray()
	var old_lock := player.lock_on

	GameState.reset_camera_prefs()
	_check(GameState.camera_view_mode == GameState.CameraViewMode.THIRD_PERSON and GameState.camera_height_level == 1
		and GameState.camera_distance_level == 1 and is_equal_approx(GameState.camera_sensitivity, 1.0)
		and not GameState.camera_invert_y, "camera prefs default to third-person / mid height / mid distance / 1.0 sens")
	_check(GameState.get_camera_view_label() == "第三人称（标准）" and GameState.get_camera_height_label() == "中视角"
		and GameState.get_camera_distance_label() == "中", "camera default labels")

	var events: Array[int] = []
	var cb := func() -> void: events.append(1)
	GameState.camera_prefs_changed.connect(cb)
	GameState.set_camera_prefs(GameState.CameraViewMode.OVER_SHOULDER, 2, 0, 1.5, true)
	_check(GameState.camera_view_mode == GameState.CameraViewMode.OVER_SHOULDER and GameState.camera_height_level == 2
		and GameState.camera_distance_level == 0 and is_equal_approx(GameState.camera_sensitivity, 1.5)
		and GameState.camera_invert_y and events.size() == 1, "set_camera_prefs applies and emits once")
	_check(GameState.get_camera_view_label() == "越肩近景" and GameState.get_camera_height_label() == "高视角"
		and GameState.get_camera_distance_label() == "近", "camera non-default labels")
	var saved := ConfigFile.new()
	_check(saved.load(GameState.SETTINGS_PATH) == OK
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_view_mode", -1)) == GameState.CameraViewMode.OVER_SHOULDER
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_height_level", -1)) == 2
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_distance_level", -1)) == 0
		and is_equal_approx(float(saved.get_value(GameState.SETTINGS_SECTION, "camera_sensitivity", 0.0)), 1.5)
		and bool(saved.get_value(GameState.SETTINGS_SECTION, "camera_invert_y", false)) == true,
		"camera prefs persisted to user://settings.cfg")
	GameState.set_camera_prefs(9, -3, 7, 99.0, true)
	_check(GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON and GameState.camera_height_level == 0
		and GameState.camera_distance_level == 2 and is_equal_approx(GameState.camera_sensitivity, GameState.CAMERA_SENS_MAX),
		"camera prefs clamp out-of-range values")
	GameState.set_camera_prefs(0, 1, 1, NAN, false)
	_check(is_equal_approx(GameState.camera_sensitivity, 1.0), "non-finite sensitivity falls back to 1.0")
	GameState.reset_camera_prefs()
	_check(GameState.camera_view_mode == 0 and GameState.camera_height_level == 1 and GameState.camera_distance_level == 1
		and is_equal_approx(GameState.camera_sensitivity, 1.0) and not GameState.camera_invert_y,
		"reset_camera_prefs restores defaults")
	GameState.camera_prefs_changed.disconnect(cb)

	# ArenaMain 实时消费：默认机位不变 / 越肩拉近 / 第一人称隐藏头模并切回恢复 / 高度 / 距离。
	player.reset_for_new_round(Vector3(-4.0, 0.05, 0.0), Vector3(4.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(4.0, 0.05, 0.0), Vector3(-4.0, 0.05, 0.0))
	player.set_lock_on(true, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	GameState.reset_camera_prefs()
	arena._update_camera(0.0, true)
	var base_pos := arena.camera.global_position
	var base_dist := base_pos.distance_to(player.global_position)
	_check(player.model_root.visible, "default third-person keeps local model visible")
	arena._update_camera(0.0, true)
	_check(arena.camera.global_position.is_equal_approx(base_pos), "default camera params identical after re-update")

	GameState.set_camera_prefs(GameState.CameraViewMode.OVER_SHOULDER, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var os_pos := arena.camera.global_position
	_check(not os_pos.is_equal_approx(base_pos) and os_pos.distance_to(player.global_position) < base_dist,
		"over-shoulder pulls camera closer than default third-person")

	GameState.set_camera_prefs(GameState.CameraViewMode.FIRST_PERSON, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var eye := player.global_position + Vector3.UP * 1.56
	_check(not player.model_root.visible and arena.camera.global_position.distance_to(eye) < 0.6,
		"first-person sits at eye height and hides local model")
	GameState.set_camera_prefs(GameState.CameraViewMode.THIRD_PERSON, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	_check(player.model_root.visible and arena.camera.global_position.distance_to(eye) > 1.0,
		"switching back to third-person restores local model visibility")

	GameState.set_camera_prefs(0, 0, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var low_y := arena.camera.global_position.y
	GameState.set_camera_prefs(0, 2, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var high_y := arena.camera.global_position.y
	_check(high_y > low_y + 1.0, "high camera level sits above low level")
	GameState.set_camera_prefs(0, 1, 0, 1.0, false)
	arena._update_camera(0.0, true)
	var near_dist := arena.camera.global_position.distance_to(player.global_position)
	GameState.set_camera_prefs(0, 1, 2, 1.0, false)
	arena._update_camera(0.0, true)
	var far_dist := arena.camera.global_position.distance_to(player.global_position)
	_check(far_dist > near_dist + 0.5, "far camera distance sits beyond near distance")

	# 灵敏度与 Y 轴反转：鼠标与触控两条输入路径均实时消费。
	GameState.reset_camera_prefs()
	player.set_lock_on(false, false)
	arena.free_cam_yaw = 0.0
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	arena._update_camera(0.0, true)
	arena.apply_mouse_camera_delta(Vector2(100.0, 0.0))
	var yaw_s1 := arena.cam_user_yaw
	arena.cam_user_yaw = 0.0
	GameState.set_camera_prefs(0, 1, 1, 2.0, false)
	arena.apply_mouse_camera_delta(Vector2(100.0, 0.0))
	var yaw_s2 := arena.cam_user_yaw
	_check(absf(yaw_s1) > 0.1 and is_equal_approx(yaw_s2, yaw_s1 * 2.0), "mouse yaw scales with camera sensitivity")
	GameState.set_camera_prefs(0, 1, 1, 1.0, false)
	arena.cam_user_pitch = 0.0
	arena.apply_mouse_camera_delta(Vector2(0.0, 100.0))
	var pitch_normal := arena.cam_user_pitch
	arena.cam_user_pitch = 0.0
	GameState.set_camera_prefs(0, 1, 1, 1.0, true)
	arena.apply_mouse_camera_delta(Vector2(0.0, 100.0))
	var pitch_inverted := arena.cam_user_pitch
	_check(pitch_normal < 0.0 and pitch_inverted > 0.0 and is_equal_approx(pitch_normal, -pitch_inverted),
		"invert Y flips vertical pitch input sign")
	GameState.set_camera_prefs(0, 1, 1, 1.0, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = 0.0
	arena._on_touch_camera_dragged(Vector2(100.0, 50.0))
	var touch_yaw := arena.cam_user_yaw
	var touch_pitch := arena.cam_user_pitch
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = 0.0
	GameState.set_camera_prefs(0, 1, 1, 1.5, true)
	arena._on_touch_camera_dragged(Vector2(100.0, 50.0))
	_check(is_equal_approx(arena.cam_user_yaw, touch_yaw * 1.5) and is_equal_approx(arena.cam_user_pitch, -touch_pitch * 1.5),
		"touch camera drag honors sensitivity and invert Y")
	GameState.reset_camera_prefs()
	player.set_lock_on(old_lock, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	arena._update_camera(0.0, true)

	# CameraSettingsPanel：打开 / 关闭 / 按钮循环 / 滑块 / 恢复默认 / Esc / 销毁零泄漏。
	var panel := CameraSettingsPanel.new()
	add_child(panel)
	await get_tree().process_frame
	_check(not panel.visible and panel.layer == 32, "camera panel starts hidden on layer 32")
	var closed_sig := {"n": 0}
	var closed_cb := func() -> void: closed_sig["n"] = int(closed_sig["n"]) + 1
	panel.closed.connect(closed_cb)
	panel.open_panel()
	await get_tree().process_frame
	var card := panel.find_child("CameraSettingsCard", true, false) as Control
	_check(panel.visible and card != null and card.size.y <= 520.0,
		"camera panel card height <= 520 (h=%.0f)" % (card.size.y if card != null else -1.0))
	var vbtn := panel.find_child("CameraViewButton", true, false) as Button
	var hbtn := panel.find_child("CameraHeightButton", true, false) as Button
	var dbtn := panel.find_child("CameraDistButton", true, false) as Button
	var slider := panel.find_child("CameraSensSlider", true, false) as HSlider
	var invert := panel.find_child("CameraInvertYToggle", true, false) as CheckButton
	_check(vbtn != null and hbtn != null and dbtn != null and slider != null and invert != null,
		"camera panel exposes all five controls")
	if vbtn != null and hbtn != null and dbtn != null and slider != null and invert != null:
		GameState.reset_camera_prefs()
		panel._sync_controls()
		vbtn.pressed.emit()
		_check(GameState.camera_view_mode == GameState.CameraViewMode.OVER_SHOULDER and vbtn.text == "越肩近景",
			"view button cycles to over-shoulder")
		vbtn.pressed.emit()
		_check(GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON and dbtn.disabled,
			"view button cycles to first-person and disables distance")
		vbtn.pressed.emit()
		_check(GameState.camera_view_mode == GameState.CameraViewMode.THIRD_PERSON and not dbtn.disabled,
			"view button wraps to third-person and re-enables distance")
		hbtn.pressed.emit()
		_check(GameState.camera_height_level == 2 and hbtn.text == "高视角", "height button cycles mid -> high")
		dbtn.pressed.emit()
		_check(GameState.camera_distance_level == 2 and dbtn.text == "远", "distance button cycles mid -> far")
		slider.value = 1.5
		_check(is_equal_approx(GameState.camera_sensitivity, 1.5) and panel.sens_readout.text.contains("150%"),
			"sensitivity slider applies 1.5x and updates readout")
		invert.button_pressed = true
		_check(GameState.camera_invert_y and invert.text == "反转 Y 轴", "invert toggle enables Y inversion")
		panel.restore_defaults()
		_check(GameState.camera_view_mode == 0 and GameState.camera_height_level == 1 and GameState.camera_distance_level == 1
			and is_equal_approx(GameState.camera_sensitivity, 1.0) and not GameState.camera_invert_y,
			"panel restore_defaults resets all camera prefs")
		var saved2 := ConfigFile.new()
		_check(saved2.load(GameState.SETTINGS_PATH) == OK
			and int(saved2.get_value(GameState.SETTINGS_SECTION, "camera_view_mode", -1)) == 0
			and is_equal_approx(float(saved2.get_value(GameState.SETTINGS_SECTION, "camera_sensitivity", 0.0)), 1.0),
			"panel restore_defaults persists defaults")
		panel.close_panel()
		_check(not panel.visible and int(closed_sig["n"]) == 1, "close_panel hides and emits closed once")
		panel.open_panel()
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		panel._input(esc)
		_check(not panel.visible and int(closed_sig["n"]) == 2, "Esc closes camera panel")
	panel.closed.disconnect(closed_cb)
	remove_child(panel)
	_check(not GameState.camera_prefs_changed.is_connected(panel._sync_controls)
		and not get_viewport().size_changed.is_connected(panel._apply_safe_area),
		"camera panel exit disconnects prefs and resize listeners")
	panel.free()
	await get_tree().process_frame

	# 还原内存默认值与原始配置文件字节。
	GameState.reset_camera_prefs()
	if had_cfg:
		var wf := FileAccess.open(GameState.SETTINGS_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(cfg_backup)
			wf.close()
	elif FileAccess.file_exists(GameState.SETTINGS_PATH):
		DirAccess.remove_absolute(cfg_abs)

## 克劳德领域传送门橙红配色：实例私有材质 / 渐变 / 灯光，且不污染下一次默认紫色传送门。
func _claude_portal_tint() -> void:
	var palette := {
		"void_core": Color(0.94, 0.36, 0.16, 1.0),
		"void_mid": Color(0.45, 0.11, 0.05, 1.0),
		"void_edge": Color(0.06, 0.01, 0.01, 1.0),
		"swirl_core": Color(1.0, 0.88, 0.64, 1.0),
		"swirl_mid": Color(0.96, 0.44, 0.20, 1.0),
		"swirl_edge": Color(0.80, 0.16, 0.10, 1.0),
		"rim_core": Color(1.0, 0.90, 0.68, 1.0),
		"rim_mid": Color(0.95, 0.48, 0.24, 1.0),
		"rim_edge": Color(0.82, 0.18, 0.12, 1.0),
		"mote_color": Color(1.0, 0.56, 0.26, 1.0),
		"light_color": Color(0.96, 0.44, 0.22, 1.0),
	}
	var fx := VfxLibrary.spawn_arcane_portal(arena, Vector3.UP * 2.0, 0.0, 1.0, 1.6, false, palette)
	_check(fx != null, "claude tinted portal spawns")
	if fx == null:
		return
	var tint_ok := true
	for layer: Dictionary in [
		{"path": ^"Void", "core": palette["void_core"], "mid": palette["void_mid"], "edge": palette["void_edge"]},
		{"path": ^"Swirl", "core": palette["swirl_core"], "mid": palette["swirl_mid"], "edge": palette["swirl_edge"]},
		{"path": ^"Rim", "core": palette["rim_core"], "mid": palette["rim_mid"], "edge": palette["rim_edge"]},
	]:
		var mesh := fx.get_node_or_null(layer["path"]) as MeshInstance3D
		if mesh == null or not (mesh.material_override is ShaderMaterial):
			tint_ok = false
			continue
		var mat := mesh.material_override as ShaderMaterial
		var core: Color = mat.get_shader_parameter(&"color_core")
		var mid: Color = mat.get_shader_parameter(&"color_mid")
		var edge: Color = mat.get_shader_parameter(&"color_edge")
		tint_ok = tint_ok and core.is_equal_approx(layer["core"]) and mid.is_equal_approx(layer["mid"]) \
			and edge.is_equal_approx(layer["edge"]) and core.r > core.b
	_check(tint_ok, "claude portal Void/Swirl/Rim materials are orange-red")
	var light := fx.get_node_or_null(^"Light") as OmniLight3D
	_check(light != null and light.light_color.is_equal_approx(palette["light_color"]), "claude portal light is orange-red")
	var motes := fx.get_node_or_null(^"Motes") as GPUParticles3D
	var mote_ok := false
	if motes != null and motes.process_material is ParticleProcessMaterial:
		var pm := motes.process_material as ParticleProcessMaterial
		var ramp := pm.color_ramp as GradientTexture1D
		if ramp != null and ramp.gradient != null:
			var cols := ramp.gradient.colors
			mote_ok = cols.size() == 4 and cols[1].is_equal_approx(palette["mote_color"]) \
				and is_zero_approx(cols[0].a) and is_zero_approx(cols[3].a) \
				and is_equal_approx(cols[1].a, 1.0) and is_equal_approx(cols[2].a, 1.0)
	_check(mote_ok, "claude portal motes ramp is orange with 0->1->1->0 alpha")
	# 共享资源零污染：下一次默认传送门仍是原版紫色。
	var fx2 := VfxLibrary.spawn_arcane_portal(arena, Vector3.UP * 2.0, 0.0, 1.0, 1.6, false)
	var default_ok := false
	if fx2 != null:
		var void2 := fx2.get_node_or_null(^"Void") as MeshInstance3D
		var mat2: ShaderMaterial = null
		if void2 != null and void2.material_override is ShaderMaterial:
			mat2 = void2.material_override as ShaderMaterial
		if mat2 != null:
			var core2: Color = mat2.get_shader_parameter(&"color_core")
			default_ok = core2.b > core2.r
		var motes2 := fx2.get_node_or_null(^"Motes") as GPUParticles3D
		if motes2 != null and motes2.process_material is ParticleProcessMaterial:
			var ramp2 := (motes2.process_material as ParticleProcessMaterial).color_ramp as GradientTexture1D
			if ramp2 != null and ramp2.gradient != null and ramp2.gradient.colors.size() >= 2:
				default_ok = default_ok and ramp2.gradient.colors[1].b > ramp2.gradient.colors[1].r
		_check(default_ok and fx2 != fx, "default portal after tint stays purple (shared resource unpolluted)")
		fx2.queue_free()
	fx.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	# ArenaMain 路由：claude 施法者走橙红，其余角色保持默认紫。
	var old_char := dummy.char_id
	dummy.char_id = "claude"
	var before_count := _portal_children().size()
	arena._spawn_domain_portal(dummy)
	var portals := _portal_children()
	var routed_ok := false
	if portals.size() > before_count:
		var newest: Node3D = portals[portals.size() - 1]
		var vm := newest.get_node_or_null(^"Void") as MeshInstance3D
		if vm != null and vm.material_override is ShaderMaterial:
			var vc: Color = (vm.material_override as ShaderMaterial).get_shader_parameter(&"color_core")
			routed_ok = vc.is_equal_approx(Color(0.94, 0.36, 0.16, 1.0))
		newest.queue_free()
	dummy.char_id = old_char
	_check(routed_ok, "ArenaMain._spawn_domain_portal routes claude to orange-red palette")
	await get_tree().process_frame

func _portal_children() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child in arena.get_children():
		if child is Node3D and child.scene_file_path.ends_with("arcane_portal.tscn") and not child.is_queued_for_deletion():
			out.append(child as Node3D)
	return out

## 在场景上方同步步进，不加载模型、不推进战斗时钟。复用 ArenaMain 的真实结界查询。
func _ai_tactics() -> void:
	var old_format: GameState.MatchFormat = GameState.match_format
	var scores: Vector3i = Vector3i(GameState.round_wins_p1, GameState.round_wins_p2, GameState.current_round_num)
	var modes: Array[int] = GameState.slot_domain_barriers.duplicate()
	var customs: Array[bool] = [GameState.is_slot_barrier_customized(0), GameState.is_slot_barrier_customized(1)]
	var roster: Array[FighterController] = arena.fighters
	var trapped: Dictionary = arena._domain_trapped_ids
	var old_state: String = arena.match_state
	var old_radius: float = arena.arena_builder.arena_radius
	var field: DomainOverlay = arena.domain_overlay
	var original: Dictionary = {}
	for key: String in ["owner_fighter", "is_active", "clash_active", "global_position", "active_radius", "is_closed_barrier"]:
		original[key] = field.get(key)

	var fixture: Node3D = Node3D.new()
	arena.add_child(fixture)
	fixture.global_position = Vector3.UP * 60.0
	arena.match_state = "fighting"
	arena.arena_builder.arena_radius = GameState.ARENA_RADIUS
	arena.fighters = []
	arena._domain_trapped_ids = {}
	field.is_active = false
	field.clash_active = false
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.set_slot_domain_barrier(0, GameState.DomainBarrierMode.CLOSED)
	GameState.set_slot_domain_barrier(1, GameState.DomainBarrierMode.OPEN)
	for slot in range(4):
		var actor: FighterController = FighterController.new()
		fixture.add_child(actor)
		actor.set_physics_process(false)
		actor.fighter_slot = slot
		actor.team_id = slot % 2
		actor.is_ai = true
		actor.is_local_player = false
		actor.arena_ref = arena
		actor.char_id = GameState.DEFAULT_SLOT_CHARS[slot]
		actor.char_info = GameState.get_char(actor.char_id)
		actor.max_hp = float(actor.char_info["max_hp"])
		actor.hp = actor.max_hp
		actor.move_speed = float(actor.char_info["move_speed"])
		arena.fighters.append(actor)
	var first: FighterAI = FighterAI.new()
	var second: FighterAI = FighterAI.new()
	fixture.add_child(first)
	fixture.add_child(second)
	first.setup(arena.fighters[0], 2)
	second.setup(arena.fighters[1], FighterAI.DIFF_MASTER)
	first.set_physics_process(false)
	second.set_physics_process(false)
	_ai_mixed_domains(first, second, field)
	_ai_team_peel(first)
	_ai_ffa_pressure(first, fixture)
	_ai_reactions(first)

	for key: String in original:
		field.set(key, original[key])
	arena._domain_trapped_ids = trapped
	arena.fighters = roster
	arena.arena_builder.arena_radius = old_radius
	arena.match_state = old_state
	for slot in range(2):
		GameState.set_slot_domain_barrier(slot, modes[slot], customs[slot])
	GameState.match_format = old_format
	GameState.round_wins_p1 = scores.x
	GameState.round_wins_p2 = scores.y
	GameState.current_round_num = scores.z
	var actor_id: int = first.fighter.get_instance_id()
	fixture.free()
	_check(not is_instance_valid(first) and not is_instance_valid(second) and not is_instance_id_valid(actor_id),
			"AI fixture frees both brains and their fighters synchronously")

func _ai_mixed_domains(first: FighterAI, second: FighterAI, field: DomainOverlay) -> void:
	var a: FighterController = first.fighter
	var b: FighterController = second.fighter
	a.opponent = b
	b.opponent = a
	first._op = b
	second._op = a
	a.position = Vector3.RIGHT * 11.0
	b.position = Vector3.LEFT * 8.0
	a.ult = a.max_ult
	b.ult = b.max_ult
	first._update_geometry()
	second._update_geometry()
	_check(FighterAI.AiDomain.own_closed(first) and not FighterAI.AiDomain.own_closed(second),
			"AI mixed slot 0 CLOSED and slot 1 OPEN are independent")
	_check(not first._can_cast("F") and second._can_cast("F") and FighterAI.AiDomain.approaching_cast(first),
			"AI at 19m closes for CLOSED while OPEN has enough reach")
	first._apply_movement(STEP, false)
	_check(a.velocity.is_finite() and a.velocity.x < 0.0, "AI full CLOSED advances instead of holding its ranged spacing")
	a.position = Vector3.RIGHT * 4.0
	first._update_geometry()
	_check(first._can_cast("F") and not FighterAI.AiDomain.approaching_cast(first), "AI CLOSED casts at 12m")

	field.is_active = true
	field.owner_fighter = b
	field.is_closed_barrier = false
	field.active_radius = GameState.DOMAIN_RADIUS_OPEN
	field.global_position = b.global_position
	a.position = Vector3.RIGHT * 16.0
	a.ult = 0.0
	first._update_geometry()
	var evac: Vector3 = first._open_domain_evac_dir()
	_check(first._enemy_domain_is_open() and evac.is_equal_approx(Vector3.RIGHT) and evac.is_finite(),
			"AI hard escapes hostile OPEN radially from its actual off-center origin")
	_check(FighterAI.AiDomain.own_open_active(second) and not second._enemy_domain_is_open(),
			"AI OPEN owner kites instead of fleeing own domain")
	first.difficulty = 1
	_check(first._open_domain_evac_dir().is_zero_approx(), "AI standard keeps its friendly domain response")
	first.difficulty = FighterAI.DIFF_MASTER
	a.ult = a.max_ult
	_check(first._can_cast("F") and first._open_domain_evac_dir().is_zero_approx(), "AI can counter outside own capture range")
	a.ult = 0.0
	a.position = Vector3.RIGHT * 17.7
	_check(not first._domain_affects_me(arena) and first._guard_open_edge(Vector3.LEFT).x >= 0.0,
			"AI stops at OPEN edge after debuff clears")
	field.global_position = Vector3.ZERO
	_check(first._open_domain_evac_dir().is_zero_approx(), "AI does not chase an unreachable concentric exit")
	field.global_position = b.global_position
	a.position = Vector3.LEFT * 21.0
	var route: Vector3 = first._open_domain_evac_dir()
	var travel: float = first._ray_exit_circle_t(Vector2(-13.0, 0.0), Vector2(route.x, route.z), field.active_radius + 0.25)
	var end_pos: Vector3 = a.position + route * travel
	_check(route.is_normalized() and end_pos.is_finite() and end_pos.distance_to(b.position) > field.active_radius \
			and end_pos.length() <= arena.get_arena_radius() - GameState.CHAR_FOOTPRINT * 0.5 + 0.01,
			"AI blocked radial exit takes the reachable arena and domain intersection")

	# 让场上结界与阵主当前槽位相反，验证决策优先使用真实场景。
	field.is_closed_barrier = true
	field.active_radius = GameState.DOMAIN_RADIUS_CLOSED
	a.position = Vector3.RIGHT * 10.0
	var guard: Vector3 = FighterAI.AiDomain.guard_enemy_edge(first, Vector3.LEFT)
	_check(not first._enemy_domain_is_open() and not first._enemy_closed_barrier_active() \
			and guard.x >= 0.0 and absf(guard.z) > 0.1, "AI outside CLOSED patrols without charging into debuff")
	a.position = Vector3.LEFT * 5.0
	a.ult = a.max_ult
	arena._domain_trapped_ids[a.get_instance_id()] = true
	first._domain_roll_done = true
	first._domain_roll_pass = false
	first._update_geometry()
	_check(first._enemy_closed_barrier_active() and FighterAI.AiDomain.try_counter(first) and a.cast_slot == "F",
			"AI full-health CLOSED captive prioritizes actual counter cast")
	a._abort_cast(false)
	a.ult = 0.0
	a.velocity = Vector3.ZERO
	field.is_active = false
	field.owner_fighter = null
	arena._domain_trapped_ids.clear()
	first.reset_timers()

func _ai_team_peel(brain: FighterAI) -> void:
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	var me: FighterController = brain.fighter
	var near: FighterController = arena.fighters[1]
	var ally: FighterController = arena.fighters[2]
	var attacker: FighterController = arena.fighters[3]
	me.position = Vector3.ZERO
	near.position = Vector3.RIGHT * 4.5
	ally.position = Vector3.LEFT * 7.0
	attacker.position = Vector3.LEFT * 9.0
	me.opponent = ally
	ally.hp = ally.max_hp * 0.18
	_check(not brain._valid_enemy(ally) and brain._pick_best_enemy() == near, "AI 2v2 rejects wounded ally as target")
	me.opponent = near
	attacker.opponent = ally
	attacker.state_name = "attack"
	attacker.combo_count = 3
	attacker.combo_decay = 0.6
	ally.hitstun_timer = 0.3
	_check(brain._pick_best_enemy() == attacker and brain._peeling, "AI 2v2 peels combo despite closer locked enemy")
	brain._op = attacker
	brain._update_geometry()
	ally.position = me.position
	var split: Vector3 = brain._spread_from_ally(brain._dir)
	_check(split.is_finite() and absf(split.dot(brain._side)) > 0.5, "AI 2v2 overlapping allies take separate lanes")
	near.hp = 0.0
	attacker.is_dead = true
	_check(brain._pick_best_enemy() == null and not brain._peeling, "AI 2v2 never falls back to only living ally")
	near.hp = near.max_hp
	attacker.is_dead = false
	attacker.opponent = null
	attacker.state_name = "idle"
	attacker.combo_count = 0
	attacker.combo_decay = 0.0
	ally.hitstun_timer = 0.0

func _ai_ffa_pressure(brain: FighterAI, fixture: Node3D) -> void:
	GameState.match_format = GameState.MatchFormat.FFA_4P
	var me: FighterController = brain.fighter
	var near: FighterController = arena.fighters[1]
	var weak: FighterController = arena.fighters[2]
	var flank: FighterController = arena.fighters[3]
	weak.position = Vector3.RIGHT * 8.0
	weak.hp = weak.max_hp * 0.08
	flank.position = Vector3.LEFT * 11.0
	_check(brain._pick_best_enemy() == weak and brain._breakaway.is_zero_approx(),
			"AI FFA prioritizes reachable low HP even with equal team IDs")
	near.opponent = me
	near.state_name = "attack"
	flank.position = Vector3.LEFT * 4.5
	flank.opponent = me
	brain.combo_left = 2
	_check(brain._pick_best_enemy() == near and brain.combo_left == 0, "AI FFA prioritizes close attacker while surrounded")
	brain._op = near
	brain._update_geometry()
	brain._apply_movement(STEP, false)
	_check(brain._breakaway.is_finite() and absf(brain._breakaway.z) > 0.9 and me.velocity.is_finite() \
			and absf(me.velocity.z) > 0.1, "AI symmetric pincer produces finite sideways movement")
	near.state_name = "idle"
	near.opponent = null
	flank.opponent = null
	flank.position = Vector3.LEFT * 11.0
	weak.hp = NAN
	_check(brain._pick_best_enemy() == near and brain._breakaway.is_zero_approx(), "AI ignores invalid HP and clears retreat")
	weak.hp = weak.max_hp
	me.hp = me.max_hp * 0.3
	me.mp = 10.0
	var taken: StageProps.EnergyPickup = StageProps.EnergyPickup.new()
	var safe: StageProps.EnergyPickup = StageProps.EnergyPickup.new()
	fixture.add_child(taken)
	fixture.add_child(safe)
	taken.kind = "hp"
	safe.kind = "mp"
	taken.position = Vector3.RIGHT * 5.0
	safe.position = Vector3.LEFT * 4.0
	taken.add_to_group("pickup")
	safe.add_to_group("pickup")
	brain._pickup_scan_at = 0.0
	_check(brain._find_needed_pickup() == safe, "AI FFA avoids losing the race to a guarded HP shard")
	safe.hide()
	_check(brain._find_needed_pickup() == null, "AI drops a collected shard before the next scan")
	me.hp = me.max_hp
	me.mp = me.max_mp
	me.velocity = Vector3.ZERO

func _ai_reactions(brain: FighterAI) -> void:
	var me: FighterController = brain.fighter
	var foe: FighterController = brain._op
	foe.position = Vector3(2.0, 0.6, 0.0)
	foe.last_hit_kind = CombatFeelConfig.HIT_KIND_LAUNCH
	foe.hitstun_duration = 0.5
	foe.hitstun_timer = 0.32
	foe.velocity = Vector3.UP * 4.0
	brain._update_geometry()
	brain.difficulty = 1
	_check(not FighterAI.AiTactics.try_follow_up(brain), "AI standard skips advanced launch follow-up")
	brain.difficulty = FighterAI.DIFF_MASTER
	_check(FighterAI.AiTactics.launched(foe) and FighterAI.AiTactics.try_follow_up(brain) \
			and brain._continue_combo(STEP) and me.state_name == "attack", "AI air melee follows visible launch stun")
	me.state_name = "jump"
	foe.hitstun_timer = 0.0
	_check(not FighterAI.AiTactics.launched(foe), "AI stale launch tag does not extend the juggle window")
	foe.state_name = "attack"
	foe.attack_step = 4
	foe.attack_duration = foe._attack_duration(4)
	foe.attack_elapsed = 0.21
	foe.attack_hit_done = false
	_check(not brain._try_evade(false) and brain._opp_react_at > brain._clock, "AI cannot dodge on first sight of heavy windup")
	brain._opp_dodge_go = true
	brain._clock = brain._opp_react_at + STEP
	me.air_dashes_left = 0
	_check(not brain._try_evade(false) and me.air_dashes_left == 0, "AI respects exhausted air dash quota")
	me.air_dashes_left = 1
	_check(brain._try_evade(false) and me.state_name == "dodge" and me.air_dashes_left == 0,
			"AI delayed heavy response spends exactly one air dash")
	brain.reset_timers()
	_check(brain._breakaway.is_zero_approx() and not brain._peeling and brain._dodge_jump_after < 0.0 \
			and brain._threat_seen.is_empty(), "AI round reset clears pressure and dodge follow-up state")

## Wave 4 Batch 1 三项核心缺陷确定性回归：
## 1) ChatGPT 开放领域过载减速跨物理帧保留，不被封闭结界清理逻辑误抹除；
## 2) 同帧缓冲 dodge + jump 不在第 0 帧吞掉闪避，且下一帧仍可正常跳取消；
## 3) 战中 KO 彻底清空领域/护盾/深度思考/环绕光球与状态可视节点。
func _wave4_core_regressions() -> void:
	# 1. ChatGPT 开放领域 overload_timer 跨物理帧存活
	var dummy_slot := dummy.fighter_slot
	var old_barrier := GameState.slot_domain_barriers[dummy_slot]
	var old_custom := GameState.is_slot_barrier_customized(dummy_slot)
	GameState.set_slot_domain_barrier(dummy_slot, GameState.DomainBarrierMode.OPEN)
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	arena.match_state = "fighting"
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	arena.activate_domain(dummy, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	arena.apply_domain_tick(dummy, "chatgpt")
	var open_ok := arena.is_domain_active() and not arena.is_domain_closed_barrier() and player.overload_timer > 0.0
	for _i in range(2):
		arena._physics_process(STEP)
		player._physics_process(STEP)
	_check(open_ok and player.overload_timer > 0.0,
		"ChatGPT OPEN domain overload_timer survives subsequent physics ticks")
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	GameState.set_slot_domain_barrier(dummy_slot, old_barrier, old_custom)

	# 2. 同帧 dodge + jump 缓冲不于第 0 帧吞掉闪避，下一帧仍可顺滑跳取消
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	player.dodge_recovery_timer = 0.0
	player.invuln_timer = 0.0
	player.input_buffer.clear()
	player._buffer_action("dodge", Vector3.RIGHT)
	player._buffer_action("jump", Vector3.ZERO)
	player._physics_process(STEP)
	var dodge_kept := player.state_name == "dodge" and player.invuln_timer > 0.0
	_check(dodge_kept, "same-frame dodge+jump buffer does not swallow dodge on frame 0")
	player._physics_process(STEP)
	var jump_launched: bool = player.state_name != "dodge" and player.velocity.y > 0.0 \
		and player.takeoff_timer > 0.0 and player.invuln_timer == 0.0
	player._physics_process(STEP)
	_check(jump_launched and player.state_name == "jump",
		"buffered jump still cancels dodge cleanly on the following tick")
	player.input_buffer.clear()

	# 3. 战中 KO 彻底清理领域状态、护盾、深度思考与环绕光球
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	dummy.silence_timer = 2.0
	dummy.overload_timer = 2.0
	dummy.shield_timer = 3.0
	dummy.deep_think_timer = 3.0
	dummy.domain_buff_id = "chatgpt"
	dummy.domain_debuff_id = "whale"
	dummy.domain_status_text = "测试状态"
	dummy.domain_billing_acc = 18.0
	dummy._perfect_trail = 0.4
	dummy._spawn_orbit_orbs()
	dummy._update_visual_status(0.0)
	var had_orbs := not dummy.orbit_orbs.is_empty() and dummy.orbit_timer > 0.0
	dummy._finish_ko(false)
	await get_tree().process_frame
	var timers_clean := dummy.is_dead and dummy.state_name == "ko" \
		and dummy.silence_timer == 0.0 and dummy.overload_timer == 0.0 \
		and dummy.shield_timer == 0.0 and dummy.deep_think_timer == 0.0 \
		and dummy.domain_buff_id.is_empty() and dummy.domain_debuff_id.is_empty() \
		and dummy.domain_status_text.is_empty() and dummy.domain_billing_acc == 0.0 \
		and dummy._perfect_trail == 0.0
	var orbs_clean := had_orbs and dummy.orbit_orbs.is_empty() \
		and dummy.orbit_timer == 0.0 and dummy.orbit_fire_timer == 0.0
	var visuals_clean: bool = (dummy.shield_mesh == null or not dummy.shield_mesh.visible) \
		and (dummy.think_ring == null or not dummy.think_ring.visible) \
		and (dummy.silence_label == null or dummy.silence_label.text.is_empty())
	_check(timers_clean and orbs_clean and visuals_clean,
		"mid-match KO clears domain/shield/deep_think/orbit orbs and status visuals (timers=%s orbs=%s visuals=%s)" % [timers_clean, orbs_clean, visuals_clean])
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
