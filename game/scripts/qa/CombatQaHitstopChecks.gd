extends RefCounted

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const STEP: float = 1.0 / 60.0

static func _check(qa: Node, ok: bool, label: String) -> void:
	qa.call("_check", ok, label)

static func _bolt(arena: ArenaMain, kind: String, fighter: FighterController) -> Projectile:
	var bolt: Projectile = Projectile.new()
	arena.add_child(bolt)
	bolt.setup({"type": kind, "owner": fighter, "arena": arena, "speed": 0.0})
	bolt.global_position = Vector3.UP * 8.0
	return bolt

static func _wait_real_ms(qa: Node, ms: int) -> void:
	var deadline: int = Time.get_ticks_usec() + ms * 1000
	while Time.get_ticks_usec() < deadline:
		await qa.get_tree().process_frame
	# process_frame 先于节点的 _process，确保跨过截止时间的这一帧也已执行。
	await qa.get_tree().process_frame

static func run_local_hitstop_config(qa: Node) -> void:
	var max_stop: float = CombatFeelConfig.MAX_LOCAL_HITSTOP
	var min_scale: float = CombatFeelConfig.MIN_LOCAL_TIME_SCALE
	# 全部正式 profile 的局部顿帧返回值合法、无 NaN/负值，且落在硬限幅内。
	var melee_ok: bool = true
	for step: int in range(1, 5):
		var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(step))
		var stop: float = float(prof.get("local_hitstop", -1.0))
		var scale: float = float(prof.get("local_time_scale", -1.0))
		if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) \
			or scale < min_scale or scale > 1.0 or not (prof.get("black_flash_crit") is bool):
			melee_ok = false
	_check(qa, melee_ok, "melee local hitstop finite, non-negative and clamped")
	var skill_ok: bool = true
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
	_check(qa, skill_ok, "skill local hitstop finite, non-negative and clamped")
	var proj_ok: bool = true
	for kind: String in CombatFeelConfig.PROJECTILE_PROFILES.keys():
		var prof: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_projectile_profile(kind))
		var stop: float = float(prof.get("local_hitstop", -1.0))
		var scale: float = float(prof.get("local_time_scale", -1.0))
		if not is_finite(stop) or stop < 0.0 or stop > max_stop or not is_finite(scale) or scale < min_scale or scale > 1.0:
			proj_ok = false
	_check(qa, proj_ok, "projectile local hitstop finite, non-negative and clamped")
	# 非法输入安全回退，绝不产生 NaN/负值/超界。
	var safe: Dictionary = CombatFeelConfig.get_local_hitstop_profile({})
	_check(qa, is_zero_approx(float(safe["local_hitstop"])) and is_equal_approx(float(safe["local_time_scale"]), 1.0)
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
		_check(qa, is_finite(stop) and stop >= 0.0 and stop <= max_stop and is_finite(scale) and scale >= min_scale and scale <= 1.0,
			"invalid local hitstop input sanitized")
	# 旧字段兼容与硬限幅。
	_check(qa, is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"hitstop": 0.05})["local_hitstop"]), 0.05),
		"legacy hitstop field honored")
	_check(qa, is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"hit_hitstop": 0.06})["local_hitstop"]), 0.06),
		"legacy hit_hitstop field honored")
	var capped: Dictionary = CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 5.0, "local_time_scale": 9.0})
	_check(qa, is_equal_approx(float(capped["local_hitstop"]), max_stop) and is_equal_approx(float(capped["local_time_scale"]), 1.0),
		"over-range clamped to hard limits")
	_check(qa, is_equal_approx(float(CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 0.05, "local_time_scale": 0.0})["local_time_scale"]), min_scale),
		"time scale floored to MIN_LOCAL_TIME_SCALE")
	_check(qa, CombatFeelConfig.get_local_hitstop_profile({"local_hitstop": 0.05, "black_flash_crit": "yes"})["black_flash_crit"] == false,
		"non-bool crit rejected")
	# 查询返回独立副本，外部修改不污染配置。
	var copy: Dictionary = CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(2))
	copy["local_hitstop"] = 99.0
	_check(qa, float(CombatFeelConfig.get_local_hitstop_profile(CombatFeelConfig.get_melee_profile(2))["local_hitstop"]) <= max_stop,
		"local hitstop query returns independent copy")
	# 动态注册携带合法局部顿帧字段；越界注册被拒绝并保留默认。
	# register_character_profile 返回 void：直接调用后经 get_accent_pair / get_skill_profile 验证生效。
	# accent 必填 primary/core/rim 三色（与 ACCENTS 键一致）。
	CombatFeelConfig.register_character_profile("qa_hitstop_hero",
		{"primary": Color("#88CCFF"), "core": Color.WHITE, "rim": Color("#A3FF42")},
		{"E": {"local_hitstop": 0.09, "local_time_scale": 0.12, "black_flash_crit": true}})
	var hero: Dictionary = CombatFeelConfig.get_skill_profile("qa_hitstop_hero", "E")
	var hero_accent: Dictionary = CombatFeelConfig.get_accent_pair("qa_hitstop_hero")
	_check(qa, hero_accent.get("primary") == Color("#88CCFF") and is_equal_approx(float(hero["local_hitstop"]), 0.09)
		and is_equal_approx(float(hero["local_time_scale"]), 0.12) and hero["black_flash_crit"] == true,
		"registered character keeps valid local hitstop fields")
	CombatFeelConfig.register_character_profile("qa_hitstop_bad",
		{"primary": Color("#88CCFF"), "core": Color.WHITE, "rim": Color("#A3FF42")},
		{"E": {"local_hitstop": 0.5}})
	_check(qa, CombatFeelConfig.get_accent_pair("qa_hitstop_bad") == CombatFeelConfig.ACCENTS["default"]
		and CombatFeelConfig.get_skill_profile("qa_hitstop_bad", "E") == CombatFeelConfig.get_skill_profile("default", "E"),
		"over-range local hitstop registration rejected")
	CombatFeelConfig.unregister_character_profile("qa_hitstop_hero")
	CombatFeelConfig.unregister_character_profile("qa_hitstop_bad")

static func run_local_hitstop_runtime(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var ready_for_test: bool = is_instance_valid(player.anim_player) and is_instance_valid(dummy.anim_player) and is_instance_valid(arena.screen_fx)
	_check(qa, ready_for_test, "local hitstop has both animation players and the screen FX layer")
	if not ready_for_test:
		return
	var old_mode: GameState.GameMode = GameState.mode
	var old_scale: float = Engine.time_scale
	var old_player_pos: Vector3 = player.global_position
	var old_dummy_pos: Vector3 = dummy.global_position
	# 只暂停物理决策，保留真正的动画采样和 _process 恢复路径。
	var resume_physics: Array[Node] = []
	for node: Node in [player, dummy, arena.p2_ai]:
		if is_instance_valid(node) and node.is_physics_processing():
			node.set_physics_process(false)
			resume_physics.append(node)
	GameState.mode = GameState.GameMode.VS_AI
	var a: Vector3 = Vector3.UP * 8.0
	var b: Vector3 = a + Vector3.RIGHT * 0.5
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	await qa.get_tree().physics_frame
	# 护盾减伤但不换受击片段，便于严格核对双方不同的原速。
	player.anim_player.speed_scale = 1.25
	dummy.anim_player.speed_scale = 0.75
	dummy.shield_timer = 0.5
	player.attack_step = 1
	var light: Dictionary = CombatFeelConfig.get_melee_profile(1)
	var rate: float = float(light.local_time_scale)
	player._resolve_melee_hit()
	_check(qa, dummy.hp < dummy.max_hp and player.is_local_hitstop_active() and dummy.is_local_hitstop_active(),
		"offline melee applies local hitstop to both fighters")
	_check(qa, rate < 1.0 and is_equal_approx(player.anim_player.speed_scale, 1.25 * rate)
		and is_equal_approx(dummy.anim_player.speed_scale, 0.75 * rate) and arena.hitstop_timer == 0.0,
		"light melee scales both original animation speeds without a global stop")
	Engine.time_scale = 0.1
	await _wait_real_ms(qa, ceili(float(light.local_hitstop) * 2000.0))
	_check(qa, not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.25 and dummy.anim_player.speed_scale == 0.75 and is_equal_approx(Engine.time_scale, 0.1),
		"real time restores both exact base speeds during global slow motion")
	Engine.time_scale = 1.0
	_check_hitstop_merge(qa, arena, player, dummy)
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	await qa.get_tree().physics_frame
	dummy._surge_pending = true
	dummy._check_surge_contact()
	_check(qa, not dummy._surge_pending and player.hp == player.max_hp and player.is_local_hitstop_active()
		and dummy.is_local_hitstop_active() and arena.hitstop_timer > 0.0 and arena.hitstop_timer <= 0.035,
		"dragon surge contact has no damage and caps the offline heavy stop at 35ms")
	# 按场景顺序推进 3 个 60Hz 帧，跨过全局微顿的开始和结束。
	_check(qa, arena.screen_fx.process_priority < arena.process_priority, "screen pulses consume delta before the arena changes time scale")
	for _i: int in range(3):
		var frame_delta: float = STEP * Engine.time_scale
		arena.screen_fx._process(frame_delta)
		arena._process(frame_delta)
	_check(qa, arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0 and "chromatic" in arena.screen_fx.get_active_effects(),
		"offline micro stop releases without cutting the chromatic pulse short")
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	arena.screen_fx.clear_all()
	_check_multiplayer_hitstop(qa, arena, player, dummy)
	player.reset_for_new_round(old_player_pos, old_dummy_pos)
	dummy.reset_for_new_round(old_dummy_pos, old_player_pos)
	_check(qa, not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.0 and dummy.anim_player.speed_scale == 1.0
		and player.flash_timer == 0.0 and dummy.flash_timer == 0.0, "round reset clears local hitstop and flash immediately")
	GameState.mode = old_mode
	Engine.time_scale = old_scale
	var bolt: Projectile = _bolt(arena, "giant_whale", player)
	dummy.invuln_timer = 0.5
	bolt._on_hit(dummy)
	_check(qa, not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and arena.screen_fx.get_active_effects().is_empty(), "invulnerable target does not trigger projectile feedback")
	dummy.invuln_timer = 0.0
	dummy.hp = 1.0
	bolt._on_hit(dummy)
	_check(qa, dummy.hp == dummy.max_hp and player.is_local_hitstop_active() and dummy.is_local_hitstop_active()
		and arena.hitstop_timer == 0.0, "signature projectile registers even when the training dummy immediately heals")
	bolt.free()
	arena.screen_fx.clear_all()
	player.reset_for_new_round(old_player_pos, old_dummy_pos)
	dummy.reset_for_new_round(old_dummy_pos, old_player_pos)
	for node: Node in resume_physics:
		node.set_physics_process(true)

static func _check_hitstop_merge(qa: Node, arena: ArenaMain, player: FighterController, dummy: FighterController) -> void:
	player.apply_local_hitstop(NAN)
	dummy.apply_local_hitstop(0.05, NAN)
	_check(qa, not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active()
		and player.anim_player.speed_scale == 1.25 and dummy.anim_player.speed_scale == 0.75,
		"non-finite direct requests do not poison the clock or animation speeds")
	arena.trigger_local_hitstop(player, dummy, CombatFeelConfig.get_projectile_profile("vortex"))
	_check(qa, not player.is_local_hitstop_active() and not dummy.is_local_hitstop_active(), "zero-duration damage leaves both speeds alone")
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.09, "local_time_scale": 0.4})
	var deadline: int = player._local_hitstop_until_usec
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.02, "local_time_scale": 0.125})
	arena.trigger_local_hitstop(player, dummy, {"local_hitstop": 0.03, "local_time_scale": 0.5})
	_check(qa, player._local_hitstop_until_usec == deadline and is_equal_approx(player.anim_player.speed_scale, 1.25 * 0.125)
		and is_equal_approx(dummy.anim_player.speed_scale, 0.75 * 0.125), "overlapping hits keep the latest deadline and lowest rate without stacking")
	player._play_anim("Run", 0.0, 2.0, true)
	_check(qa, player.anim_player.speed_scale == 0.125, "new clip keeps local hitstop")
	player._play_anim("Run", 0.0, 1.5)
	_check(qa, player.anim_player.speed_scale == 0.75 * 0.125, "same clip tempo change applies hitstop once")
	player.clear_local_hitstop()
	dummy.clear_local_hitstop()
	_check(qa, player.anim_player.speed_scale == 0.75 and dummy.anim_player.speed_scale == 0.75, "clear restores the current clip base")

static func _check_multiplayer_hitstop(qa: Node, arena: ArenaMain, player: FighterController, dummy: FighterController) -> void:
	var old_mode: GameState.GameMode = GameState.mode
	var old_format: GameState.MatchFormat = GameState.match_format
	var scale_before: float = Engine.time_scale
	var isolated: bool = true
	for mode: GameState.GameMode in [GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]:
		GameState.mode = mode
		arena.trigger_hitstop(0.055)
		isolated = isolated and not arena._allows_global_slowmo() and arena.hitstop_timer == 0.0
	GameState.mode = old_mode
	for fmt: GameState.MatchFormat in [GameState.MatchFormat.TEAM_2V2, GameState.MatchFormat.FFA_4P]:
		GameState.match_format = fmt
		arena.trigger_hitstop(0.055)
		isolated = isolated and not arena._allows_global_slowmo() and arena.hitstop_timer == 0.0
	GameState.match_format = old_format
	_check(qa, isolated and Engine.time_scale == scale_before, "LAN and 4P modes reject slow motion even with a partial roster")
	var spectator: FighterController = FighterController.new()
	arena.add_child(spectator)
	spectator.anim_player = AnimationPlayer.new()
	spectator.add_child(spectator.anim_player)
	arena.fighters.append(spectator)
	arena.trigger_local_hitstop(player, dummy, CombatFeelConfig.get_melee_profile(4))
	_check(qa, player.is_local_hitstop_active() and dummy.is_local_hitstop_active() and not spectator.is_local_hitstop_active()
		and spectator.anim_player.speed_scale == 1.0 and arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0,
		"multiplayer critical only slows attacker and victim")
	arena.trigger_hitstop(0.055)
	_check(qa, arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0, "legacy global hitstop also respects multiplayer")
	var fx: ScreenFxLayer = arena.screen_fx
	_check(qa, "chromatic" in fx.get_active_effects() and player.flash_timer > 0.0 and dummy.flash_timer > 0.0,
		"black flash triggers both body lights and chromatic pulse")
	fx._process(0.12)
	_check(qa, "chromatic" in fx.get_active_effects(), "critical pulse is still active at 120ms")
	fx._process(0.03)
	_check(qa, fx.get_active_effects().is_empty() and not fx.visible, "critical pulse decays naturally by 150ms")
	# 把旁观者放入同一次横扫的攻击范围，验证第二个目标也有顿帧，连击只算一次。
	player.clear_local_hitstop()
	dummy.clear_local_hitstop()
	spectator.global_position = player.global_position + Vector3.RIGHT * 1.5
	player.attack_step = 1
	player._resolve_melee_hit()
	_check(qa, dummy.hp < dummy.max_hp and spectator.hp < spectator.max_hp and player.combo_count == 1
		and player.is_local_hitstop_active() and dummy.is_local_hitstop_active() and spectator.is_local_hitstop_active()
		and arena.hitstop_timer == 0.0 and Engine.time_scale == 1.0, "one melee swing slows every victim and awards one combo")
	arena.fighters.erase(spectator)
	spectator.apply_local_hitstop(0.04, 0.5)
	var start: int = Time.get_ticks_usec()
	spectator.apply_local_hitstop(5.0, 0.0)
	var cap: int = roundi(CombatFeelConfig.MAX_LOCAL_HITSTOP * 1_000_000.0)
	_check(qa, spectator._local_hitstop_until_usec >= start + cap and spectator._local_hitstop_until_usec <= Time.get_ticks_usec() + cap
		and is_equal_approx(spectator.anim_player.speed_scale, CombatFeelConfig.MIN_LOCAL_TIME_SCALE), "direct hitstop clamps duration and rate")
	spectator._finish_ko()
	spectator.apply_local_hitstop(0.1)
	_check(qa, not spectator.is_local_hitstop_active() and spectator.anim_player.speed_scale == 1.0, "KO clears hitstop and rejects reapplication")
	spectator.reset_for_new_round(Vector3.ZERO, Vector3.RIGHT)
	spectator.apply_local_hitstop(0.1)
	arena.remove_child(spectator)
	_check(qa, not spectator.is_local_hitstop_active() and spectator.anim_player.speed_scale == 1.0, "exit tree immediately restores animation speed")
	spectator.free()

## 前摇未打出即被打断：CD/蓝量/大招/last_cast_slot 全额返还；正常释放后受击绝不退 CD。
static func run_skill_interrupt_refund(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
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
	_check(qa, cast_ok and player.state_name == "cast" and not player.cast_fired, "Q enters unfired windup")
	_check(qa, float(player.cooldowns["Q"]) > 0.0 and player.mp < mp_before, "windup consumes CD and MP")
	player.take_hit(18.0, Vector3.LEFT * 3.0, false, dummy)
	_check(qa, is_equal_approx(float(player.cooldowns["Q"]), 0.0), "interrupt refunds Q cooldown to zero")
	_check(qa, is_equal_approx(player.mp, mp_before), "interrupt refunds MP in full")
	_check(qa, is_equal_approx(player.ult, ult_before), "interrupt restores pre-cast ult (no free gain)")
	_check(qa, player.last_cast_slot == last_before, "interrupt restores last_cast_slot")
	# 反向防 Bug：前摇正常释放（cast_fired）后再受击，CD 保持不被错误清空，杜绝无限刷新。
	player.reset_for_new_round(player.global_position, dummy.global_position)
	player.mp = player.max_mp
	player.ult = 40.0
	player.invuln_timer = 0.0
	player.shield_timer = 0.0
	var fire_ok: bool = player.try_skill("Q")
	for _i: int in range(12):
		player._update_cast(STEP)
	_check(qa, fire_ok and player.cast_fired, "Q fires after windup steps")
	var cd_fired: float = float(player.cooldowns["Q"])
	player.take_hit(18.0, Vector3.LEFT * 3.0, false, dummy)
	_check(qa, cd_fired > 0.0 and is_equal_approx(float(player.cooldowns["Q"]), cd_fired),
		"released cast keeps CD on hit (no infinite refresh)")
	player.reset_for_new_round(player.global_position, dummy.global_position)

static func run_cast_and_round_edges(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var a: Vector3 = player.global_position
	var b: Vector3 = dummy.global_position
	player.state_name = "mantle"
	player.parkour.is_mantling = true
	player.parkour.is_edge_assist = true
	player.last_cast_slot = "R"
	player.ult = 30.0
	player.shield_timer = 0.5
	_check(qa, player.try_skill("E") and not player.parkour.is_busy() and not player.try_attack() and not player.try_dodge(Vector3.RIGHT)
		and not player._can_jump() and not player.try_skill("Q"), "mantle detaches immediately and windup cannot self-cancel")
	player.collect_pickup("ult", 6.0)
	player.take_hit(12.0, Vector3.LEFT, true, dummy, 0.3)
	arena.trigger_local_hitstop(dummy, player, CombatFeelConfig.get_melee_profile(4))
	_check(qa, player.silence_timer > 0.0 and player.hitstun_timer == 0.0 and player.cast_slot.is_empty() and not player.cast_fired
		and player.cooldowns.E == 0.0 and player.mp == player.max_mp and player.ult == 36.0 and player.last_cast_slot == "R",
		"shielded silence interrupts windup and preserves an independent ult pickup")
	_check(qa, player.hp == player.max_hp - 3.0 and player._hit_light.light_color.b > player._hit_light.light_color.r,
		"critical flash preserves shield tint and quarter damage")
	player.reset_for_new_round(a, b)
	player.state_name = "jump"
	var began: bool = player.try_skill("R")
	player.hitstun_timer = STEP * 0.5
	player._physics_process(STEP)
	_check(qa, began and player.state_name != "cast" and player.cooldowns.R == 0.0 and player.mp == player.max_mp
		and player._pending_cast_refund.is_empty(), "sub-frame hitstun still refunds airborne R")

	player.reset_for_new_round(a, b)
	player.ult = player.max_ult
	player.last_cast_slot = "Q"
	var count: int = player.domains_cast_count
	began = player.try_skill("F")
	arena.domain_overlay.activate(player, a, 3.0, player.char_id)
	player._update_cast(player.cast_release_at)
	_check(qa, began and player.domains_cast_count == count and player.ult == player.max_ult and player.cooldowns.F == 0.0
		and player.last_cast_slot == "Q" and not player.cast_fired and player.invuln_timer == 0.0 and player._training_release_frame == -1,
		"domain ownership changed during windup refunds F without ghost invulnerability or active frame")
	arena.domain_overlay.cancel_all()
	player.reset_for_new_round(a, b)
	player.deep_think_timer = 1.0
	began = player.try_skill("Q")
	player.arena_ref = null
	player._update_cast(player.cast_release_at)
	player.arena_ref = arena
	_check(qa, began and player.cooldowns.Q == 0.0 and not player.cast_fired and player.cast_slot.is_empty()
		and player.deep_think_timer == 1.0 and player._training_release_frame == -1, "lost spawn context rolls back without spending charged buff")

	player.reset_for_new_round(a, b)
	began = player.try_attack()
	player._update_attack(player.attack_duration * 0.35)
	var canceled: bool = player.try_skill("E")
	player._tick_timers(0.8)
	_check(qa, began and canceled and player.attack_step == 0, "canceling active melee cannot bank the next combo step forever")
	player.reset_for_new_round(a, b)
	dummy.reset_for_new_round(b, a)
	dummy.air_dashes_left = 0
	began = dummy.try_skill("E")
	dummy._update_cast(dummy.cast_release_at)
	_check(qa, began and dummy.cast_fired and dummy._surge_pending and dummy.state_name == "dodge"
		and dummy.air_dashes_left == 0 and player.hp == player.max_hp, "mobility E starts with no air dash and deals zero damage")
	dummy._update_dodge(0.13)
	var e_cd: float = float(dummy.cooldowns.E)
	_check(qa, dummy.try_skill("Q") and not dummy._surge_pending and e_cd > 0.0 and dummy.cooldowns.E == e_cd,
		"canceling surge clears contact and keeps the released E cooldown")
	dummy.apply_local_hitstop(0.08, 0.1)
	dummy.play_victory()
	_check(qa, dummy.cooldowns.Q == 0.0 and dummy.last_cast_slot == "E" and not dummy.is_local_hitstop_active()
		and dummy.anim_player.speed_scale == 1.0, "victory cancels pending Q and restores animation speed immediately")
	dummy.reset_for_new_round(b, a)
	dummy._rpc_skill_event("E", b, 0.0, Vector3.LEFT)
	dummy._tick_remote_action(dummy.cast_release_at)
	dummy._tick_remote_action(dummy.dodge_duration)
	_check(qa, dummy.state_name == "idle" and not dummy._surge_pending and not dummy.remote_action_only, "remote surge retires with its dodge")
	dummy.reset_for_new_round(b, a)

	# 用未接入计分信号的替身触发同步致死，避免结束整个 QA 对局。
	var probe: FighterController = FighterController.new()
	qa.add_child(probe)
	probe.arena_ref = arena
	probe.char_id = player.char_id
	probe.char_info = player.char_info
	probe.team_id = dummy.team_id
	probe.global_position = a
	probe.hp = 1.0
	probe.last_cast_slot = "E"
	probe.domain_debuff_id = player.char_id
	var old_damage: float = player.total_damage_dealt
	arena.domain_overlay.activate(player, a, 3.0, player.char_id)
	probe._buffer_action("skill_q", Vector3.ZERO)
	_check(qa, probe._consume_input_buffer() and probe.is_dead and probe.input_buffer.is_empty() and probe._pending_cast_refund.is_empty()
		and probe.cooldowns.Q == 0.0 and probe.mp == probe.max_mp - 8.0 and probe.last_cast_slot == "E",
		"lethal cast tax clears the input queue and refunds only the unspent skill")
	arena.domain_overlay.cancel_all()
	player.total_damage_dealt = old_damage
	probe.free()
