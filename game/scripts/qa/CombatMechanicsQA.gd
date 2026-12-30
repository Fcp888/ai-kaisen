extends Node

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLibrary = preload("res://scripts/combat/VfxLibrary.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const FighterSkeletonRig = preload("res://scripts/fighter/FighterSkeletonRig.gd")
const CombatQaDomainChecks = preload("res://scripts/qa/CombatQaDomainChecks.gd")
const CombatQaMovementChecks = preload("res://scripts/qa/CombatQaMovementChecks.gd")
const CombatQaHitstopChecks = preload("res://scripts/qa/CombatQaHitstopChecks.gd")
const CombatQaFfaChecks = preload("res://scripts/qa/CombatQaFfaChecks.gd")
const CombatQaCameraAndAiChecks = preload("res://scripts/qa/CombatQaCameraAndAiChecks.gd")
const CC0_CLIPS: Array[StringName] = [
	&"cc0_spell_enter", &"cc0_spell_shoot", &"cc0_sword", &"cc0_jump_start",
	&"cc0_jump_land", &"cc0_dodge_fwd", &"cc0_domain_raise", &"cc0_ninja_jump",
]
const STEP: float = 1.0 / 60.0
var checks: int = 0
var failures: int = 0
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

func _wait_real_ms(ms: int) -> void:
	var deadline: int = Time.get_ticks_usec() + ms * 1000
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
	# process_frame 先于节点的 _process，确保跨过截止时间的这一帧也已执行。
	await get_tree().process_frame

func _camera_edges() -> void:
	CombatQaCameraAndAiChecks.run_camera_edges(self)

func _run() -> void:
	_combat_feel()
	_dynamic_character_profile()
	CombatQaHitstopChecks.run_local_hitstop_config(self)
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
		await CombatQaHitstopChecks.run_local_hitstop_runtime(self)
		CombatQaMovementChecks.run_perfect_dodge_suite(self)
		_shield_deflect()
		CombatQaDomainChecks.run_counter_domain_under_tick(self)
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
		CombatQaDomainChecks.run_domain_cutin_custom_char(self)
		CombatQaHitstopChecks.run_skill_interrupt_refund(self)
		await CombatQaMovementChecks.run_air_and_dodge_jump(self)
		CombatQaHitstopChecks.run_cast_and_round_edges(self)
		await CombatQaMovementChecks.run_obstacle_occlusion_rules(self)
		CombatQaDomainChecks.run_screen_fx_and_domain_ripple(self)
		await CombatQaFfaChecks.run_ffa_targeting_and_mouse_camera(self)
		await CombatQaCameraAndAiChecks.run_camera_prefs_and_panel(self)
		await CombatQaDomainChecks.run_claude_portal_tint(self)
		CombatQaMovementChecks.run_wave4_dodge_jump_buffer(self)
		await CombatQaDomainChecks.run_wave4_domain_and_ko(self)
	CombatQaDomainChecks.run_cutin_touch_and_teardown(self)
	CombatQaCameraAndAiChecks.run_ai_tactics(self)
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
	var anim_player: AnimationPlayer = player.anim_player
	_check(is_instance_valid(anim_player), "player AnimationPlayer")
	if not is_instance_valid(anim_player):
		return
	var installed: bool = anim_player.has_animation_library(&"cc0")
	var added: int = Cc0Anims.install_on(anim_player)
	_check(added == (0 if installed else CC0_CLIPS.size()), "cc0 initial install count")
	_check(Cc0Anims.install_on(anim_player) == 0, "cc0 repeat install adds nothing")
	_check(anim_player.has_animation_library(&"cc0"), "cc0 library installed")
	if not anim_player.has_animation_library(&"cc0"):
		return
	var library: AnimationLibrary = anim_player.get_animation_library(&"cc0")
	for key: StringName in CC0_CLIPS:
		_check(library.has_animation(key), "%s exists" % key)
		if not library.has_animation(key):
			continue
		var clip: Animation = library.get_animation(key)
		_check(clip.length > 0.2, "%s duration > 0.2s" % key)
		_check(clip.get_track_count() > 0, "%s has tracks" % key)

func _combat_feel() -> void:
	var first: Dictionary = CombatFeelConfig.get_melee_profile(1)
	var last: Dictionary = CombatFeelConfig.get_melee_profile(4)
	var previous: Dictionary = first
	for step: int in range(2, 5):
		var current: Dictionary = CombatFeelConfig.get_melee_profile(step)
		for field: String in ["hitstop", "shake", "spark_count", "ring_count"]:
			_check(previous.has(field) and current.has(field) and current[field] >= previous[field],
				"melee step %d nondecreasing %s" % [step, field])
		previous = current
	for field: String in ["hitstop", "shake", "spark_count", "ring_count"]:
		_check(last.get(field, 0) > first.get(field, 0), "melee finisher increases " + field)
	_check(CombatFeelConfig.get_melee_profile(0) == first, "melee clamp low")
	_check(CombatFeelConfig.get_melee_profile(99) == last, "melee clamp high")
	_check_copy(last, CombatFeelConfig.get_melee_profile(4),
		CombatFeelConfig.MELEE_PROFILES[4], "hitstop", "melee")

	for cid: String in ["whale", "claude", "chatgpt", "gemini"]:
		var skill: Dictionary = CombatFeelConfig.get_skill_profile(cid, "E")
		_check(skill == CombatFeelConfig.get_skill_profile(cid, "6"), cid + " E alias 6")
		_check(skill == CombatFeelConfig.get_skill_profile(cid, "KP_6"), cid + " E alias KP_6")
		_check(not String(skill.get("label", "")).strip_edges().is_empty()
			and skill.get("hit_hitstop", 0) > 0 and skill.get("cast_ring_count", 0) >= 1,
			cid + " E feedback")
		_check_copy(skill, CombatFeelConfig.get_skill_profile(cid, "E"),
			CombatFeelConfig.SKILL_PROFILES.get(cid + "_E", {}), "label", cid + " E")
		var colors: Dictionary = CombatFeelConfig.get_accent_pair(cid)
		_check(colors.get("primary") is Color and colors.get("core") is Color
			and colors.get("rim") is Color, cid + " accent colors")
		_check_copy(colors, CombatFeelConfig.get_accent_pair(cid),
			CombatFeelConfig.ACCENTS.get(cid, {}), "primary", cid + " accents")

	for kind: String in ["giant_whale", "fengjin", "gemini_super_star", "dragon"]:
		var impact: Dictionary = CombatFeelConfig.get_projectile_profile(kind)
		_check(impact.get("hitstop", 0) > 0 and impact.get("wave_size", 0) > 0
			and impact.get("spark_count", 0) > 0, kind + " impact feedback")
		_check_copy(impact, CombatFeelConfig.get_projectile_profile(kind),
			CombatFeelConfig.PROJECTILE_PROFILES.get(kind, {}), "hitstop", kind)
	var orb: Dictionary = CombatFeelConfig.get_projectile_profile("orb")
	_check(not orb.is_empty() and CombatFeelConfig.get_projectile_profile("unknown") == orb,
		"unknown projectile falls back to orb")

	var overlap: Vector3 = Vector3(2, 3, -4)
	for direction: Vector3 in [
		CombatFeelConfig.safe_hit_dir(Vector3.ZERO, Vector3.ZERO),
		CombatFeelConfig.safe_hit_dir(overlap, overlap, Vector3.ZERO),
		CombatFeelConfig.safe_hit_dir(overlap, overlap, Vector3(3, 0, 4)),
	]:
		_check(direction.is_finite() and direction.is_normalized(), "overlap unit hit direction")

func _check_copy(profile: Dictionary, other: Dictionary, source: Dictionary,
		field: String, label: String) -> void:
	var original: Dictionary = source.duplicate()
	var valid: bool = profile == original and profile.has(field) and not profile.is_read_only()
	if valid:
		profile.erase(field)
		valid = not profile.has(field) and source == original and other == original
		profile[field] = original[field]
	_check(valid, label + " independent profile copy")

func _dynamic_character_profile() -> void:
	var cid: String = "demo_test_hero"
	var palette: Dictionary = {"primary": Color("#19b584"), "core": Color("#fff2ce"), "rim": Color("#a3ff42")}
	var overrides: Dictionary = {"label": "翠光斩", "hit_hitstop": 0.075, "cast_ring_count": 3}
	var expected: Dictionary = CombatFeelConfig.SKILL_PROFILES["default_ranged"].duplicate()
	expected.merge(overrides, true)
	expected["cast_color"] = palette["primary"]
	expected["core_color"] = palette["core"]
	CombatFeelConfig.register_character_profile(cid, palette, {"E": overrides})

	var colors: Dictionary = CombatFeelConfig.get_accent_pair(cid)
	_check(colors == palette, "dynamic character accents")
	_check(not colors.is_read_only() and colors.erase("primary")
		and CombatFeelConfig.get_accent_pair(cid) == palette, "dynamic accents independent copy")
	for slot: String in ["E", "6", "KP_6"]:
		var skill: Dictionary = CombatFeelConfig.get_skill_profile(cid, slot)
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
	var stats: Dictionary = VfxLibrary.get_cache_stats()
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

func _shield_deflect() -> void:
	player.reset_for_new_round(player.global_position, dummy.global_position)
	player.shield_timer = 1.0
	var hp: float = player.hp
	player.take_hit(40.0, Vector3.LEFT, false, dummy)
	_check(player.hp == hp - 10.0 and player._shield_feedback_cd > 0.0, "shield quarter damage and feedback")

func _round_reset() -> void:
	var spawn: Vector3 = player.global_position
	player.global_position += Vector3(2, 1, 0)
	player.velocity = Vector3.RIGHT
	player.hp = 1.0
	player.mp = 0.0
	player.silence_timer = 3.0
	for slot: String in player.cooldowns:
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
	for slot: String in ["Q", "E", "R", "F"]:
		_check(player.cooldowns.get(slot) == 0.0, "reset " + slot)

func _training() -> void:
	for flags: int in range(4):
		GameState.training_infinite_mp = (flags & 1) != 0
		GameState.training_zero_cd = (flags & 2) != 0
		player.mp = 0.0
		player.ult = 0.0
		for slot: String in player.cooldowns:
			player.cooldowns[slot] = 5.0
		for _frame: int in range(3):
			await get_tree().physics_frame
		_check((player.mp == player.max_mp) == GameState.training_infinite_mp, "MP flags=%d" % flags)
		_check((player.ult == player.max_ult) == GameState.training_infinite_mp, "ult flags=%d" % flags)
		for slot: String in player.cooldowns:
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
	for _frame: int in range(60):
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
	var before: float = ai.think_timer
	ai._physics_process(STEP)
	_check(ai._round_running and ai.think_timer < before, "sparring decision timer")
	_check(Vector2(dummy.velocity.x, dummy.velocity.z).length() > 0.0, "sparring movement")
	var old_team: int = player.team_id
	var old_pos: Vector3 = player.global_position
	var old_hp: float = player.hp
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

func _heavy_clash_feedback() -> void:
	var previous_popup: int = Projectile._last_clash_popup_ms
	var previous_shake: float = arena.shake_amount
	var shake_enabled: bool = AudioManager.camera_shake_enabled
	Projectile._last_clash_popup_ms = -10000
	AudioManager.camera_shake_enabled = true
	arena.shake_amount = 0.0
	var start_ms: int = Time.get_ticks_msec()
	_clash("giant_whale", "orb", false, true)
	_check(Projectile._last_clash_popup_ms >= start_ms and arena.shake_amount >= 0.14,
		"heavy clash records popup time and shakes camera")
	Projectile._last_clash_popup_ms = previous_popup
	arena.shake_amount = previous_shake
	AudioManager.camera_shake_enabled = shake_enabled

func _bolt(kind: String, fighter: FighterController) -> Projectile:
	var bolt: Projectile = Projectile.new()
	arena.add_child(bolt)
	bolt.setup({"type": kind, "owner": fighter, "arena": arena, "speed": 0.0})
	bolt.global_position = Vector3.UP * 8
	return bolt

func _clash(first: String, second: String, lose_first: bool, lose_second: bool, same_owner: bool = false) -> void:
	var a: Projectile = _bolt(first, player)
	var b: Projectile = _bolt(second, player if same_owner else dummy)
	a._process(STEP)
	var label: String = "%s vs %s same_owner=%s" % [first, second, same_owner]
	_check(a.is_queued_for_deletion() == lose_first, label + " first")
	_check(b.is_queued_for_deletion() == lose_second, label + " second")
	a.free()
	b.free()

func _skeleton_rig_safety() -> void:
	var rig: FighterSkeletonRig = FighterSkeletonRig.new()
	var model: Node3D = Node3D.new()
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
	for _i: int in range(3):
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
	for key: StringName in CC0_CLIPS:
		if not library.has_animation(key):
			_check(false, "%s present for root-fixity" % key)
			continue
		var clip: Animation = library.get_animation(key)
		var root_track: int = -1
		for i: int in range(clip.get_track_count()):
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
