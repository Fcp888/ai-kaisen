extends Node
## 全角色受击反馈检查与断言计数。由入口继承，弱引用与清场检查共用同一份列表。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Feedback = preload("res://scripts/arena/main/ArenaHitFeedback.gd")
const HitRules = preload("res://scripts/combat/HitReactionRules.gd")
const HitPose = preload("res://scripts/fighter/modules/HitReactionPose.gd")
const Visuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")
const STEP: float = 1.0 / 60.0

var _checks: int = 0
var _failures: int = 0
var _probes: Array[WeakRef] = []
var _observed_kinds: Dictionary = {}

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("[AllCharsCombatQA] FAIL ", label)

func _assert_hit_kinds(attacker: FighterController, victim: FighterController) -> void:
	var arena: ArenaMain = victim.arena_ref as ArenaMain
	var kinds: Array[String] = ["light_slash", "heavy_finisher", "projectile", "beam_tick", "shockwave", "guard_shield", "launch_air"]
	var hitstun: Dictionary = {}
	var anims: Dictionary = {}
	var pitch: Dictionary = {}
	for kind: String in kinds:
		_prepare_feedback(arena, attacker)
		victim.reset_for_new_round(victim.global_position, attacker.global_position)
		victim.shield_timer = 1.0 if kind == "guard_shield" else 0.0
		victim.hp = victim.max_hp
		victim.anim_cur = "Idle"
		var impulse: Vector3 = Vector3(0.0, 0.3, 3.0)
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

	var profs: Dictionary = {}
	for kind: String in kinds:
		profs[kind] = Feel.get_hit_kind_profile(kind)
	var data_driven: bool = profs["light_slash"]["pitch"] != profs["heavy_finisher"]["pitch"] \
		and str(profs["beam_tick"]["anim"]) == "" and is_zero_approx(float(profs["guard_shield"]["hitstun"])) \
		and profs["launch_air"]["lift"] > profs["shockwave"]["lift"]
	_check(data_driven, "hit kind profiles are data-driven and mutually distinct")

	# 四方向受击：正面后仰 / 背后前扑 / 左甩右 / 右甩左。
	var front: Dictionary = _hit_spring_signs(victim, attacker, Vector3(0.0, 0.2, 1.0))
	var back: Dictionary = _hit_spring_signs(victim, attacker, Vector3(0.0, 0.2, -1.0))
	var left: Dictionary = _hit_spring_signs(victim, attacker, Vector3(1.0, 0.2, 0.0))
	var right: Dictionary = _hit_spring_signs(victim, attacker, Vector3(-1.0, 0.2, 0.0))
	_check(front["pitch"] > 0.0 and back["pitch"] < 0.0, "front hit leans backward / back hit leans forward")
	_check(left["roll"] < 0.0 and right["roll"] > 0.0, "left hit swings right / right hit swings left")
	# 叠加骨骼脉冲方向符号一致。
	var rig_front: Dictionary = _hit_rig_signs(victim, attacker, Vector3(0.0, 0.2, 1.0))
	var rig_back: Dictionary = _hit_rig_signs(victim, attacker, Vector3(0.0, 0.2, -1.0))
	_check(rig_front["pitch"] > 0.0 and rig_back["pitch"] < 0.0, "skeleton chest impulse flips sign front/back")

	# 未显式指定 hit_kind 的旧调用也能智能推断（弹幕 / 灼烧 / 冲击波）。
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(30.0, Vector3(0.0, 1.0, 4.0), false, attacker)
	var infer_proj: String = str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(12.0, Vector3(0.0, 0.2, 0.0), false, attacker)
	var infer_beam: String = str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	victim.reset_for_new_round(victim.global_position, attacker.global_position)
	victim.take_hit(60.0, Vector3(0.0, 5.0, 0.0), true, attacker)
	var infer_shock: String = str(victim._skeleton_rig.get_last_hit_reaction()["kind"])
	_check(infer_proj == "projectile" and infer_beam == "beam_tick" and infer_shock == "shockwave",
		"legacy take_hit calls infer projectile/beam_tick/shockwave kinds")
	_assert_hit_reaction_tiers(attacker, victim)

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
		for i: int in 8:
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
	for fx: Node3D in [wave, ring.aura, f._hit_light] + f._ghosts:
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
	# 预置倒地与硬直残余，验证致死 KO 彻底清空倒地/硬直/无敌元数据。
	HitRules.apply_knockdown(extra, {"lie_duration": HitRules.KNOCKDOWN_LIE_TIME, "getup_duration": HitRules.KNOCKDOWN_GETUP_TIME, "getup_invuln": HitRules.KNOCKDOWN_GETUP_INVULN}, Vector3(0.0, 4.5, 10.0))
	extra.invuln_timer = 0.0
	var bolt: Projectile = arena.spawn_projectile({"type": "orb", "owner": a, "arena": arena,
			"dir": Vector3.RIGHT, "damage": 20.0, "hit_kind": "projectile"})
	if ArenaMain._live(bolt):
		bolt._on_hit(extra)
		arena._update_fx(0.0)
		_assert_dispatched(arena, a, extra, "ko_blow")
		_check(extra.is_dead and ring.closed and not ring.warning and ring.aura == null and ring.dodge_wave == null
				and extra._ghosts.is_empty() and extra._hit_light == null and _count_motif(arena, "projectile") == 0,
				"lethal projectile supersedes ordinary impact and clears combat layers")
		_check(not extra.has_meta(HitRules.META_IS_KNOCKDOWN) and not extra.has_meta(HitRules.META_KNOCKDOWN_PHASE)
				and not extra.has_meta(HitRules.META_REACTION_KIND) and not extra.has_meta(HitRules.META_GETUP_INVULN)
				and is_zero_approx(extra.hitstun_timer) and is_zero_approx(extra.invuln_timer)
				and not HitPose.is_downed_fighter(extra),
				"KO clears knockdown, hitstun, and getup invuln residual state")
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


func _assert_hit_reaction_tiers(attacker: FighterController, victim: FighterController) -> void:
	var orig_atk: Vector3 = attacker.global_position
	var orig_vic: Vector3 = victim.global_position
	victim.reset_for_new_round(orig_vic, orig_atk)
	attacker.global_position = orig_vic - Vector3(0.0, 0.0, 2.2)

	# 1) 普攻 1-2 段轻击后退、3 段/重击弯腰捂腹(gut_fold)、贴脸大招/重技能升级倒地(knockdown)。
	var r1: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_LIGHT, false, 18.0, Vector3(0.0, 0.65, 4.8),
			attacker, victim, 2.2, false, true, false, {"attack_step": 1, "hit_kind": Feel.HIT_KIND_LIGHT})
	var r2: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_LIGHT, false, 20.0, Vector3(0.0, 0.85, 5.6),
			attacker, victim, 2.2, false, true, false, {"attack_step": 2, "hit_kind": Feel.HIT_KIND_LIGHT})
	_check(str(r1["kind"]) == HitRules.REACT_LIGHT and str(r1["pose"]) == HitRules.POSE_UPRIGHT
			and not bool(r1["is_knockdown"]) and str(r2["kind"]) == HitRules.REACT_LIGHT
			and str(r2["pose"]) == HitRules.POSE_UPRIGHT and not bool(r2["is_knockdown"])
			and float(r2["min_horiz"]) > float(r1["min_horiz"]),
			"combo steps 1-2 resolve to upright light recoil with escalating push")

	var r3: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_LIGHT, false, 26.0, Vector3(0.0, 0.55, 7.2),
			attacker, victim, 2.2, false, true, false, {"attack_step": 3, "hit_kind": Feel.HIT_KIND_LIGHT})
	var r_heavy: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_HEAVY, true, 42.0, Vector3(0.0, 0.4, 7.0),
			attacker, victim, 6.5, false, true, false, {"hit_kind": Feel.HIT_KIND_HEAVY})
	var gut_body: Dictionary = HitPose.compute_body_pose(HitPose.KEY_GUT_FOLD, Vector3(0.0, 0.0, 1.0), 0.35, false)
	var gut_bone: Dictionary = HitPose.compute_bone_profile(HitPose.KEY_GUT_FOLD, Vector3(0.0, 0.0, 1.0),
			Feel.get_hit_kind_profile(Feel.HIT_KIND_HEAVY))
	var light_bone: Dictionary = HitPose.compute_bone_profile(HitPose.KEY_LIGHT, Vector3(0.0, 0.0, 1.0),
			Feel.get_hit_kind_profile(Feel.HIT_KIND_LIGHT))
	var gut_angles: Vector3 = gut_body["angles"] as Vector3
	var gut_offset: Vector3 = gut_body["offset"] as Vector3
	victim.take_hit(26.0, Vector3(0.0, 0.55, 7.2), false, attacker, 0.0, {"attack_step": 3, "hit_kind": Feel.HIT_KIND_LIGHT})
	_check(str(r3["kind"]) == HitRules.REACT_GUT_FOLD and str(r3["pose"]) == HitRules.POSE_GUT_FOLD
			and not bool(r3["is_knockdown"]) and str(r_heavy["kind"]) == HitRules.REACT_GUT_FOLD
			and HitPose.normalize_pose_key(str(r3["pose"])) == HitPose.KEY_GUT_FOLD
			and gut_angles.x < 0.0 and gut_offset.y < 0.0 and is_equal_approx(float(gut_body["damping"]), 0.74)
			and str(gut_bone["pose_key"]) == HitPose.KEY_GUT_FOLD and float(gut_bone["spine_fold"]) > 0.0
			and float(gut_bone["decay_rate"]) < float(light_bone["decay_rate"])
			and str(victim.get_meta(HitRules.META_REACTION_KIND, "")) == HitRules.REACT_GUT_FOLD
			and HitPose.resolve_active_key(victim) == HitPose.KEY_GUT_FOLD and victim.spring_pitch_vel <= -2.0,
			"step-3 and heavy hits map to gut_fold pose key, forward bend, and slower damping")

	var r_ult: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_SHOCKWAVE, true, 90.0, Vector3(0.0, 4.5, 11.0),
			attacker, victim, 3.0, false, true, false, {"skill_slot": "F", "hit_kind": Feel.HIT_KIND_SHOCKWAVE})
	var r_skill: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_HEAVY, true, 55.0, Vector3(0.0, 2.0, 8.5),
			attacker, victim, 3.5, false, true, false, {"skill_origin": "whale_E", "hit_kind": Feel.HIT_KIND_HEAVY})
	var r_step4: Dictionary = HitRules.resolve_reaction(Feel.HIT_KIND_HEAVY, true, 36.0, Vector3(0.0, 4.6, 13.0),
			attacker, victim, 2.2, false, true, false, {"attack_step": 4, "hit_kind": Feel.HIT_KIND_HEAVY})
	_check(str(r_ult["kind"]) == HitRules.REACT_KNOCKDOWN and bool(r_ult["is_knockdown"])
			and str(r_skill["kind"]) == HitRules.REACT_KNOCKDOWN and bool(r_skill["is_knockdown"])
			and str(r_step4["kind"]) == HitRules.REACT_KNOCKDOWN and bool(r_step4["is_knockdown"])
			and is_equal_approx(float(r_ult["getup_invuln"]), HitRules.KNOCKDOWN_GETUP_INVULN),
			"point-blank ult, heavy skill, and step-4 finisher upgrade to knockdown")

	# 2) knockdown -> ground_lie -> getup 完整状态推进 + 0.35s 起身无敌免疫与到期恢复。
	victim.reset_for_new_round(orig_vic, attacker.global_position)
	victim.hp = victim.max_hp
	var kd_hit: bool = victim.take_hit(45.0, Vector3(0.0, 4.5, 11.0), true, attacker, 0.0,
			{"skill_slot": "F", "hit_kind": Feel.HIT_KIND_SHOCKWAVE})
	var entered_air: bool = kd_hit and bool(victim.get_meta(HitRules.META_IS_KNOCKDOWN, false)) \
			and str(victim.get_meta(HitRules.META_KNOCKDOWN_PHASE, "")) == HitRules.KD_PHASE_AIR \
			and HitPose.is_downed_fighter(victim) and HitPose.resolve_active_key(victim) == HitPose.KEY_KNOCKDOWN
	var entered_ground: bool = false
	for _i: int in range(32):
		victim._tick_timers(STEP)
		if str(victim.get_meta(HitRules.META_KNOCKDOWN_PHASE, "")) == HitRules.KD_PHASE_GROUND:
			entered_ground = HitPose.resolve_active_key(victim) == HitPose.KEY_GROUND_LIE and victim.hitstun_timer > 0.0
			break
	var entered_getup: bool = false
	for _i: int in range(40):
		victim._tick_timers(STEP)
		if str(victim.get_meta(HitRules.META_KNOCKDOWN_PHASE, "")) == HitRules.KD_PHASE_GETUP:
			entered_getup = HitPose.resolve_active_key(victim) == HitPose.KEY_GETUP \
					and is_equal_approx(victim.invuln_timer, HitRules.KNOCKDOWN_GETUP_INVULN) \
					and not victim._dodge_invulnerable
			break
	_check(entered_air and entered_ground and entered_getup,
			"knockdown progresses air -> ground_lie -> getup with 0.35s getup invuln")

	var hp_invuln: float = victim.hp
	var blocked_during_getup: bool = not victim.take_hit(25.0, Vector3(0.0, 0.3, 4.0), false, attacker, 0.0,
			{"hit_kind": Feel.HIT_KIND_LIGHT}) and is_equal_approx(victim.hp, hp_invuln)
	for _i: int in range(28):
		victim._tick_timers(STEP)
	var recovered: bool = not victim.has_meta(HitRules.META_IS_KNOCKDOWN) \
			and not HitPose.is_downed_fighter(victim) and is_zero_approx(victim.hitstun_timer) \
			and is_zero_approx(victim.invuln_timer)
	var hit_after_invuln: bool = victim.take_hit(15.0, Vector3(0.0, 0.3, 3.0), false, attacker, 0.0,
			{"hit_kind": Feel.HIT_KIND_LIGHT}) and victim.hp < hp_invuln
	_check(blocked_during_getup and recovered and hit_after_invuln,
			"0.35s getup invuln blocks damage and expires cleanly to normal vulnerability")

	# 3) reset_for_new_round 彻底清除倒地/硬直/无敌残余状态。
	victim.take_hit(45.0, Vector3(0.0, 4.5, 11.0), true, attacker, 0.0,
			{"skill_slot": "F", "hit_kind": Feel.HIT_KIND_SHOCKWAVE})
	victim.invuln_timer = HitRules.KNOCKDOWN_GETUP_INVULN
	victim.reset_for_new_round(orig_vic, orig_atk)
	attacker.global_position = orig_atk
	_check(not victim.has_meta(HitRules.META_IS_KNOCKDOWN) and not victim.has_meta(HitRules.META_KNOCKDOWN_PHASE)
			and not victim.has_meta(HitRules.META_REACTION_KIND) and not victim.has_meta(HitRules.META_GETUP_INVULN)
			and is_zero_approx(victim.hitstun_timer) and is_zero_approx(victim.invuln_timer)
			and not HitPose.is_downed_fighter(victim) and victim.state_name == "idle",
			"reset_for_new_round clears knockdown, hitstun, and getup invuln residual state")
