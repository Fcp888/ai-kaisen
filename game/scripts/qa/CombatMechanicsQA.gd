extends Node

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLibrary = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const CC0_CLIPS := [
	&"cc0_spell_enter", &"cc0_spell_shoot", &"cc0_sword", &"cc0_jump_start",
	&"cc0_jump_land", &"cc0_dodge_fwd", &"cc0_domain_raise", &"cc0_ninja_jump",
]
const STEP := 1.0 / 60.0
var checks := 0
var failures := 0
var arena: ArenaMain
var player: FighterController
var dummy: FighterController

func _ready() -> void:
	get_tree().create_timer(60.0, true, false, true).timeout.connect(_timeout)
	_run.call_deferred()

func _timeout() -> void:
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
	_cutin_touch_and_teardown()
	arena.queue_free()
	await get_tree().process_frame
	AudioManager.stop_all_audio()
	# Allow the headless audio mixer to release stopped WAV playbacks.
	await get_tree().create_timer(0.5, true, false, true).timeout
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
