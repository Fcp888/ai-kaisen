extends RefCounted

const VfxLibrary = preload("res://scripts/combat/VfxLibrary.gd")
const SkillRangeRules = preload("res://scripts/combat/SkillRangeRules.gd")
const STEP: float = 1.0 / 60.0

static func _check(qa: Node, ok: bool, label: String) -> void:
	qa.call("_check", ok, label)

static func run_counter_domain_under_tick(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	arena.activate_domain(dummy, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	player.ult = player.max_ult
	player.mp = player.max_mp
	player.cooldowns["F"] = 0.0
	var cast_ok: bool = player.try_skill("F")
	var hp_before: float = player.hp
	var mp_before: float = player.mp
	# 模拟敌方领域 0.45s 周期跳伤 + Claude 沉默脉冲 + 按量计费扣费在 0.24s 抬手期命中
	arena.apply_domain_tick(dummy, "chatgpt")
	player.take_hit(23.0, Vector3.UP, false, dummy, 0.45)
	player.take_domain_drain(11.0, 4.0)
	_check(qa, cast_ok and player.state_name == "cast" and player.cast_slot == "F" and not player.cast_fired,
		"domain startup resists enemy domain tick without aborting cast")
	_check(qa, player.hp == hp_before and player.mp == mp_before and player.silence_timer == 0.0 and player._perfect_dodge_cd == 0.0,
		"domain startup i-frames block damage/silence/drain without perfect-dodge bonus")
	for _i: int in range(20):
		player._physics_process(STEP)
	_check(qa, arena.domain_overlay.clash_active and arena.domain_overlay.challenger_fighter == player,
		"counter-domain reliably enters clash after windup")
	_check(qa, arena.domain_cutin.is_playing_cutin() and arena.domain_cutin._banner_mode_tag.text == "【阵法对顶 · 争夺主权】",
		"counter-domain triggers clash cutin animation and badge")
	player.state_name = "idle"
	player.ult = player.max_ult
	player.mp = player.max_mp
	player.cooldowns["F"] = 0.0
	var blocked: bool = not player.try_skill("F")
	_check(qa, blocked and player.ult == player.max_ult and player.cooldowns["F"] == 0.0,
		"cannot waste ult/CD casting domain while clash is already active")
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	# 开局 intro 期间屏蔽虚拟动作与移动输入，避免第 1 局偷跑
	arena.match_state = "intro"
	player.input_buffer.clear()
	player.trigger_virtual_action("attack")
	_check(qa, player.input_buffer.is_empty(), "intro state blocks virtual action buffering")
	arena.match_state = "fighting"
	# 目标阵亡时 _resolve_living_enemy 返回 null 不鞭尸
	dummy.is_dead = true
	_check(qa, player._resolve_living_enemy() == null, "dead opponent is skipped by skill target resolver")
	dummy.is_dead = false
	# 攀爬/翻越期间受击立即中断攀岩状态，避免受击定格半空或硬直后瞬移回台沿
	if player.parkour != null:
		player.parkour.is_mantling = true
		player.parkour.is_climbing = true
		player.invuln_timer = 0.0
		player.shield_timer = 0.0
		player.take_hit(15.0, Vector3.LEFT * 4.0, false, dummy)
		_check(qa, not player.parkour.is_mantling and not player.parkour.is_climbing, "hit cancels active parkour climb/mantle")

static func run_cutin_touch_and_teardown(qa: Node) -> void:
	var dc: DomainCutin = DomainCutin.new()
	qa.add_child(dc)
	dc.visible = true
	dc._active = true
	dc._active_char = "whale"
	dc._elapsed = 0.25
	var touch: InputEventScreenTouch = InputEventScreenTouch.new()
	touch.pressed = true
	dc._input(touch)
	var skipped: bool = not dc.is_playing_cutin() and not dc.visible and dc._active_char.is_empty()
	dc._play_banner_cutin("whale")
	var tween: Tween = dc._banner_tween
	var started: bool = tween != null and tween.is_running()
	qa.remove_child(dc)
	_check(qa, skipped and started and not tween.is_running() and dc._banner_tween == null
		and not qa.get_viewport().size_changed.is_connected(dc._on_viewport_size_changed),
		"touch skips cutin and tree exit releases banner tween and resize listener")
	tween = null
	dc.free()

static func run_domain_cutin_custom_char(qa: Node) -> void:
	# 模拟第 5 个未知角色：验证 DomainCutin 篆印/配色/文案走优雅兜底，不崩溃不空白。
	var dc: DomainCutin = DomainCutin.new()
	qa.add_child(dc)
	dc._play_banner_cutin("kimi_custom")
	var ok: bool = dc._banner_active and not dc._banner_title.text.is_empty() \
		and not dc._banner_sub.text.is_empty() and not dc._banner_rule.text.is_empty() \
		and dc._seal != null and dc._banner_bar != null and is_finite(dc._banner_bar.pri.r)
	dc.stop_cutin()
	qa.remove_child(dc)
	dc.free()
	_check(qa, ok, "DomainCutin renders unknown custom char with safe fallback theme")

## 第三批全屏冲击波/径向模糊/色散/故障抖动自然衰减归零；结界涟漪在开放/封闭/无头下安全。
static func run_screen_fx_and_domain_ripple(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	_check(qa, arena.screen_fx != null, "arena owns ScreenFxLayer")
	if arena.screen_fx == null:
		return
	var fx: Variant = arena.screen_fx
	fx.clear_all()
	fx.trigger_shockwave(Vector2(0.5, 0.5))
	fx.trigger_radial_blur(Vector2(0.5, 0.5))
	fx.trigger_chromatic()
	fx.trigger_glitch()
	_check(qa, fx.get_active_effects().size() == 4, "all four screen pulses active")
	for _i: int in range(5):
		fx._process(0.25)
	_check(qa, fx.get_active_effects().is_empty() and not fx.visible, "screen pulses decay to zero and hide")
	fx.trigger_shockwave()
	fx.clear_all()
	_check(qa, fx.get_active_effects().is_empty() and not fx.visible, "clear_all empties and hides")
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
	_check(qa, closed_ok and open_ok, "barrier ripple safe in closed and open domains")
	# 领域斩入暗场时隐藏背景 banner_label，结束后恢复，避免旧横幅透字；战绩评级走 MatchHistory 单源。
	arena.hud.show_banner("领域测试横幅", Color.WHITE, 1.0)
	arena.hud.set_cutin_dim(true)
	var hidden_in_cutin: bool = not arena.hud.banner_label.visible
	arena.hud.set_cutin_dim(false)
	var restored_after_cutin: bool = arena.hud.banner_label.visible
	arena.hud.banner_label.text = ""
	arena.hud.banner_timer = 0.0
	_check(qa, hidden_in_cutin and restored_after_cutin, "HUD hides banner_label during DomainCutin and restores after")
	var hist_script: GDScript = preload("res://scripts/autoload/MatchHistory.gd")
	_check(qa, hist_script.compute_result_rank("胜", true, 1.0, 12, 900.0, 2) == "S+"
		and hist_script.compute_result_rank("负", true, 1.0, 12, 900.0, 2) == "A"
		and hist_script.compute_result_rank("负", true, 0.0, 0, 50.0, 0) == "B",
		"MatchHistory single-source result rank matches S+/A/B thresholds")

## 克劳德领域传送门橙红配色：实例私有材质 / 渐变 / 灯光，且不污染下一次默认紫色传送门。
static func run_claude_portal_tint(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var dummy: FighterController = qa.get("dummy") as FighterController
	var palette: Dictionary = {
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
	var fx: Node3D = VfxLibrary.spawn_arcane_portal(arena, Vector3.UP * 2.0, 0.0, 1.0, 1.6, false, palette)
	_check(qa, fx != null, "claude tinted portal spawns")
	if fx == null:
		return
	var tint_ok: bool = true
	for layer: Dictionary in [
		{"path": ^"Void", "core": palette["void_core"], "mid": palette["void_mid"], "edge": palette["void_edge"]},
		{"path": ^"Swirl", "core": palette["swirl_core"], "mid": palette["swirl_mid"], "edge": palette["swirl_edge"]},
		{"path": ^"Rim", "core": palette["rim_core"], "mid": palette["rim_mid"], "edge": palette["rim_edge"]},
	]:
		var mesh: MeshInstance3D = fx.get_node_or_null(layer["path"]) as MeshInstance3D
		if mesh == null or not (mesh.material_override is ShaderMaterial):
			tint_ok = false
			continue
		var mat: ShaderMaterial = mesh.material_override as ShaderMaterial
		var core: Color = mat.get_shader_parameter(&"color_core")
		var mid: Color = mat.get_shader_parameter(&"color_mid")
		var edge: Color = mat.get_shader_parameter(&"color_edge")
		tint_ok = tint_ok and core.is_equal_approx(layer["core"]) and mid.is_equal_approx(layer["mid"]) \
			and edge.is_equal_approx(layer["edge"]) and core.r > core.b
	_check(qa, tint_ok, "claude portal Void/Swirl/Rim materials are orange-red")
	var light: OmniLight3D = fx.get_node_or_null(^"Light") as OmniLight3D
	_check(qa, light != null and light.light_color.is_equal_approx(palette["light_color"]), "claude portal light is orange-red")
	var motes: GPUParticles3D = fx.get_node_or_null(^"Motes") as GPUParticles3D
	var mote_ok: bool = false
	if motes != null and motes.process_material is ParticleProcessMaterial:
		var pm: ParticleProcessMaterial = motes.process_material as ParticleProcessMaterial
		var ramp: GradientTexture1D = pm.color_ramp as GradientTexture1D
		if ramp != null and ramp.gradient != null:
			var cols: PackedColorArray = ramp.gradient.colors
			mote_ok = cols.size() == 4 and cols[1].is_equal_approx(palette["mote_color"]) \
				and is_zero_approx(cols[0].a) and is_zero_approx(cols[3].a) \
				and is_equal_approx(cols[1].a, 1.0) and is_equal_approx(cols[2].a, 1.0)
	_check(qa, mote_ok, "claude portal motes ramp is orange with 0->1->1->0 alpha")
	# 共享资源零污染：下一次默认传送门仍是原版紫色。
	var fx2: Node3D = VfxLibrary.spawn_arcane_portal(arena, Vector3.UP * 2.0, 0.0, 1.0, 1.6, false)
	var default_ok: bool = false
	if fx2 != null:
		var void2: MeshInstance3D = fx2.get_node_or_null(^"Void") as MeshInstance3D
		var mat2: ShaderMaterial = null
		if void2 != null and void2.material_override is ShaderMaterial:
			mat2 = void2.material_override as ShaderMaterial
		if mat2 != null:
			var core2: Color = mat2.get_shader_parameter(&"color_core")
			default_ok = core2.b > core2.r
		var motes2: GPUParticles3D = fx2.get_node_or_null(^"Motes") as GPUParticles3D
		if motes2 != null and motes2.process_material is ParticleProcessMaterial:
			var ramp2: GradientTexture1D = (motes2.process_material as ParticleProcessMaterial).color_ramp as GradientTexture1D
			if ramp2 != null and ramp2.gradient != null and ramp2.gradient.colors.size() >= 2:
				default_ok = default_ok and ramp2.gradient.colors[1].b > ramp2.gradient.colors[1].r
		_check(qa, default_ok and fx2 != fx, "default portal after tint stays purple (shared resource unpolluted)")
		fx2.queue_free()
	fx.queue_free()
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	# ArenaMain 路由：claude 施法者走橙红，其余角色保持默认紫。
	var old_char: String = dummy.char_id
	dummy.char_id = "claude"
	var before_count: int = _portal_children(arena).size()
	arena._spawn_domain_portal(dummy)
	var portals: Array[Node3D] = _portal_children(arena)
	var routed_ok: bool = false
	if portals.size() > before_count:
		var newest: Node3D = portals[portals.size() - 1]
		var vm: MeshInstance3D = newest.get_node_or_null(^"Void") as MeshInstance3D
		if vm != null and vm.material_override is ShaderMaterial:
			var vc: Color = (vm.material_override as ShaderMaterial).get_shader_parameter(&"color_core")
			routed_ok = vc.is_equal_approx(Color(0.94, 0.36, 0.16, 1.0))
		newest.queue_free()
	dummy.char_id = old_char
	_check(qa, routed_ok, "ArenaMain._spawn_domain_portal routes claude to orange-red palette")
	await qa.get_tree().process_frame

static func _portal_children(arena: ArenaMain) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child: Node in arena.get_children():
		if child is Node3D and child.scene_file_path.ends_with("arcane_portal.tscn") and not child.is_queued_for_deletion():
			out.append(child as Node3D)
	return out

static func run_ai_mixed_domains(qa: Node, first: FighterAI, second: FighterAI, field: DomainOverlay) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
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
	_check(qa, FighterAI.AiDomain.own_closed(first) and not FighterAI.AiDomain.own_closed(second),
			"AI mixed slot 0 CLOSED and slot 1 OPEN are independent")
	_check(qa, not first._can_cast("F") and second._can_cast("F") and FighterAI.AiDomain.approaching_cast(first),
			"AI at 19m closes for CLOSED while OPEN has enough reach")
	first._apply_movement(STEP, false)
	_check(qa, a.velocity.is_finite() and a.velocity.x < 0.0, "AI full CLOSED advances instead of holding its ranged spacing")
	a.position = Vector3.RIGHT * 4.0
	first._update_geometry()
	_check(qa, first._can_cast("F") and not FighterAI.AiDomain.approaching_cast(first), "AI CLOSED casts at 12m")

	field.is_active = true
	field.owner_fighter = b
	field.is_closed_barrier = false
	field.active_radius = GameState.DOMAIN_RADIUS_OPEN
	field.global_position = b.global_position
	a.position = Vector3.RIGHT * 16.0
	a.ult = 0.0
	first._update_geometry()
	var evac: Vector3 = first._open_domain_evac_dir()
	_check(qa, first._enemy_domain_is_open() and evac.is_equal_approx(Vector3.RIGHT) and evac.is_finite(),
			"AI hard escapes hostile OPEN radially from its actual off-center origin")
	_check(qa, FighterAI.AiDomain.own_open_active(second) and not second._enemy_domain_is_open(),
			"AI OPEN owner kites instead of fleeing own domain")
	first.difficulty = 1
	_check(qa, first._open_domain_evac_dir().is_zero_approx(), "AI standard keeps its friendly domain response")
	first.difficulty = FighterAI.DIFF_MASTER
	a.ult = a.max_ult
	_check(qa, first._can_cast("F") and first._open_domain_evac_dir().is_zero_approx(), "AI can counter outside own capture range")
	a.ult = 0.0
	a.position = Vector3.RIGHT * 17.7
	_check(qa, not first._domain_affects_me(arena) and first._guard_open_edge(Vector3.LEFT).x >= 0.0,
			"AI stops at OPEN edge after debuff clears")
	field.global_position = Vector3.ZERO
	_check(qa, first._open_domain_evac_dir().is_zero_approx(), "AI does not chase an unreachable concentric exit")
	field.global_position = b.global_position
	a.position = Vector3.LEFT * 21.0
	var route: Vector3 = first._open_domain_evac_dir()
	var travel: float = first._ray_exit_circle_t(Vector2(-13.0, 0.0), Vector2(route.x, route.z), field.active_radius + 0.25)
	var end_pos: Vector3 = a.position + route * travel
	_check(qa, route.is_normalized() and end_pos.is_finite() and end_pos.distance_to(b.position) > field.active_radius \
			and end_pos.length() <= arena.get_arena_radius() - GameState.CHAR_FOOTPRINT * 0.5 + 0.01,
			"AI blocked radial exit takes the reachable arena and domain intersection")

	# 让场上结界与阵主当前槽位相反，验证决策优先使用真实场景。
	field.is_closed_barrier = true
	field.active_radius = GameState.DOMAIN_RADIUS_CLOSED
	a.position = Vector3.RIGHT * 10.0
	var guard: Vector3 = FighterAI.AiDomain.guard_enemy_edge(first, Vector3.LEFT)
	_check(qa, not first._enemy_domain_is_open() and not first._enemy_closed_barrier_active() \
			and guard.x >= 0.0 and absf(guard.z) > 0.1, "AI outside CLOSED patrols without charging into debuff")
	a.position = Vector3.LEFT * 5.0
	a.ult = a.max_ult
	arena._domain_trapped_ids[a.get_instance_id()] = true
	first._domain_roll_done = true
	first._domain_roll_pass = false
	first._update_geometry()
	_check(qa, first._enemy_closed_barrier_active() and FighterAI.AiDomain.try_counter(first) and a.cast_slot == "F",
			"AI full-health CLOSED captive prioritizes actual counter cast")
	a._abort_cast(false)
	a.ult = 0.0
	a.velocity = Vector3.ZERO
	field.is_active = false
	field.owner_fighter = null
	arena._domain_trapped_ids.clear()
	first.reset_timers()

## Wave 4 Batch 1 领域与战中 KO 状态清理确定性回归：
## 1) ChatGPT 开放领域过载减速跨物理帧保留，不被封闭结界清理逻辑误抹除；
## 2) 战中 KO 彻底清空领域/护盾/深度思考/环绕光球与状态可视节点。
static func run_wave4_domain_and_ko(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	# 1. ChatGPT 开放领域 overload_timer 跨物理帧存活
	var dummy_slot: int = dummy.fighter_slot
	var old_barrier: int = int(GameState.slot_domain_barriers[dummy_slot])
	var old_custom: bool = GameState.is_slot_barrier_customized(dummy_slot)
	GameState.set_slot_domain_barrier(dummy_slot, GameState.DomainBarrierMode.OPEN)
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	arena.match_state = "fighting"
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	arena.activate_domain(dummy, Vector3.ZERO)
	arena.domain_cutin.stop_cutin()
	arena.apply_domain_tick(dummy, "chatgpt")
	var open_ok: bool = arena.is_domain_active() and not arena.is_domain_closed_barrier() and player.overload_timer > 0.0
	for _i: int in range(2):
		arena._physics_process(STEP)
		player._physics_process(STEP)
	_check(qa, open_ok and player.overload_timer > 0.0,
		"ChatGPT OPEN domain overload_timer survives subsequent physics ticks")
	arena.domain_overlay.cancel_all()
	arena.domain_cutin.stop_cutin()
	GameState.set_slot_domain_barrier(dummy_slot, old_barrier, old_custom)

	# 2. 战中 KO 彻底清理领域状态、护盾、深度思考与环绕光球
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
	var had_orbs: bool = not dummy.orbit_orbs.is_empty() and dummy.orbit_timer > 0.0
	dummy._finish_ko(false)
	await qa.get_tree().process_frame
	var timers_clean: bool = dummy.is_dead and dummy.state_name == "ko" \
		and dummy.silence_timer == 0.0 and dummy.overload_timer == 0.0 \
		and dummy.shield_timer == 0.0 and dummy.deep_think_timer == 0.0 \
		and dummy.domain_buff_id.is_empty() and dummy.domain_debuff_id.is_empty() \
		and dummy.domain_status_text.is_empty() and dummy.domain_billing_acc == 0.0 \
		and dummy._perfect_trail == 0.0
	var orbs_clean: bool = had_orbs and dummy.orbit_orbs.is_empty() \
		and dummy.orbit_timer == 0.0 and dummy.orbit_fire_timer == 0.0
	var visuals_clean: bool = (dummy.shield_mesh == null or not dummy.shield_mesh.visible) \
		and (dummy.think_ring == null or not dummy.think_ring.visible) \
		and (dummy.silence_label == null or dummy.silence_label.text.is_empty())
	_check(qa, timers_clean and orbs_clean and visuals_clean,
		"mid-match KO clears domain/shield/deep_think/orbit orbs and status visuals (timers=%s orbs=%s visuals=%s)" % [timers_clean, orbs_clean, visuals_clean])
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
	run_skill_range_mode_a(qa)

## Wave P 技能射程门禁与模式 A（超距不锁直发）确定性回归：
## 仅 Q/R 启用射程门禁，E/F 恒不门禁；超距 Q 不转向锁远端目标仍进 CD，E 保持原锁准逻辑。
static func run_skill_range_mode_a(qa: Node) -> void:
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	_check(qa, SkillRangeRules.is_slot_range_gated("Q") and SkillRangeRules.is_slot_range_gated("R")
		and not SkillRangeRules.is_slot_range_gated("E") and not SkillRangeRules.is_slot_range_gated("F"),
		"SkillRangeRules gates only Q/R and keeps E/F ungated")
	var ranges_ok: bool = (is_equal_approx(SkillRangeRules.get_slot_range("whale", "Q"), 24.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("whale", "R"), 18.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("chatgpt", "Q"), 25.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("chatgpt", "R"), 22.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("claude", "Q"), 20.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("claude", "R"), 9.5)
		and is_equal_approx(SkillRangeRules.get_slot_range("gemini", "Q"), 24.0)
		and is_equal_approx(SkillRangeRules.get_slot_range("gemini", "R"), 22.0))
	_check(qa, ranges_ok, "SkillRangeRules Q/R ranges match all 4 characters")
	var old_char: String = player.char_id
	var old_lock: bool = player.lock_on
	player.char_id = "whale"
	player.reset_for_new_round(Vector3.ZERO, Vector3(0.0, 0.0, -10.0))
	dummy.reset_for_new_round(Vector3(24.0, 0.0, 0.0), Vector3.ZERO)
	_check(qa, SkillRangeRules.is_target_in_range(player, dummy, "whale", "Q")
		and not SkillRangeRules.is_target_in_range(player, dummy, "whale", "R")
		and not SkillRangeRules.is_target_in_range(player, dummy, "claude", "Q")
		and SkillRangeRules.is_target_in_range(player, dummy, "chatgpt", "Q"),
		"SkillRangeRules boundary check at 24.0m")
	dummy.global_position = Vector3(24.05, 0.0, 0.0)
	_check(qa, not SkillRangeRules.is_target_in_range(player, dummy, "whale", "Q")
		and SkillRangeRules.is_target_in_range(player, dummy, "whale", "E")
		and SkillRangeRules.is_target_in_range(player, dummy, "whale", "F"),
		"SkillRangeRules rejects Q at 24.05m while E/F remain unrestricted")
	# 模式 A：超距 Q 不转向锁定远端目标，仍成功释放并进 CD；E 保持原逻辑不受门禁影响。
	dummy.global_position = Vector3(30.0, 0.0, 0.0)
	player.lock_on = true
	player.opponent = dummy
	player.wish_dir = Vector3.ZERO
	player.rotation.y = 0.0
	player.mp = player.max_mp
	player.cooldowns["Q"] = 0.0
	var q_ok: bool = player.try_skill("Q")
	_check(qa, q_ok and float(player.cooldowns["Q"]) > 0.0
		and absf(wrapf(player.rotation.y, -PI, PI)) < 0.05
		and player.cast_aim.dot(Vector3.FORWARD) > 0.95,
		"Mode A out-of-range Q fires straight without turning to lock distant target")
	player._abort_cast(false)
	player.reset_for_new_round(Vector3.ZERO, Vector3(0.0, 0.0, -10.0))
	player.lock_on = true
	player.opponent = dummy
	player.wish_dir = Vector3.ZERO
	player.rotation.y = 0.0
	player.mp = player.max_mp
	player.cooldowns["E"] = 0.0
	var e_ok: bool = player.try_skill("E")
	_check(qa, e_ok and float(player.cooldowns["E"]) > 0.0 and player.cast_aim.dot(Vector3.RIGHT) > 0.95,
		"Slot E keeps original targeting unaffected by range gate")
	player._abort_cast(false)
	player.char_id = old_char
	player.lock_on = old_lock
	player.reset_for_new_round(Vector3.LEFT * 4.0, Vector3.RIGHT * 4.0)
	dummy.reset_for_new_round(Vector3.RIGHT * 4.0, Vector3.LEFT * 4.0)
