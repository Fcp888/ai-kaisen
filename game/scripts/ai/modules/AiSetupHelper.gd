extends RefCounted
## AI 初始化装配、物理帧守卫、镜影习惯追踪与通用几何/状态辅助函数。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Habits = preload("res://scripts/ai/PlayerHabitTracker.gd")
const AiDecisionCore = preload("res://scripts/ai/modules/AiDecisionCore.gd")
const AiPickups = preload("res://scripts/ai/modules/AiPickups.gd")
const AiThreatEval = preload("res://scripts/ai/modules/AiThreatEval.gd")

# ═══════════════════════ 角色装配与物理帧入口 ═══════════════════════
static func setup_fighter(ai: FighterAI, f: FighterController, diff: int) -> void:
	ai.fighter = f
	ai.difficulty = diff
	var info: Dictionary = GameState.get_char(f.char_id if is_instance_valid(f) else "")
	ai.style = info.get("id", "")
	ai._tactics = info.get("ai", {})
	ai._spacing = ai._tactics.get("spacing", Vector2(4.0, 8.0))
	ai._combo_cap = clampi(int(ai._tactics.get("combo_cap", 3)), 1, 4)
	ai._q_speed = float(ai._tactics.get("q_speed", 30.0))
	ai._e_speed = float(ai._tactics.get("e_speed", 24.0))
	ai._e_range = ai._tactics.get("e_range", Vector2(4.0, 20.0))
	ai._mobility_e = bool(info.get("skills", {}).get(CombatIds.SLOT_E, {}).get("mobility_only", false))
	if is_instance_valid(f):
		if GameState.mode == GameState.GameMode.VS_AI and is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_local_fighter"):
			var player: FighterController = f.arena_ref.get_local_fighter()
			if is_instance_valid(player) and player.is_local_player and not player.is_ai and not player.has_node(FighterAI.TRACKER_NAME):
				var tracker: Node = Habits.new()
				tracker.name = FighterAI.TRACKER_NAME
				player.add_child(tracker)
	ai.reset_state()

static func physics_tick(ai: FighterAI, delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var f: FighterController = ai.fighter
	if not is_instance_valid(f) or not f.is_ai or f.is_dead or f.is_queued_for_deletion() \
			or not f.is_inside_tree() or not is_finite(f.hp) or f.hp <= 0.0 \
			or not f.global_transform.is_finite() or not is_finite(f.move_speed) \
			or not is_instance_valid(f.arena_ref) or f.arena_ref.is_queued_for_deletion() or not match_running(ai):
		if ai._round_running:
			ai.reset_timers()
		return
	if not f.velocity.is_finite():
		f.velocity = Vector3.ZERO
	var arena: ArenaMain = f.arena_ref as ArenaMain
	if arena != null:
		ai._tick_radius = arena.get_arena_radius()
		ai._tick_no_domain = not arena.is_domain_active() and not arena.is_clash_active()
	AiDecisionCore.tick_decision(ai, delta)
	ai._tick_radius = 0.0
	ai._tick_no_domain = false

# ═══════════════════════ 通用状态、场地与判定辅助 ═══════════════════════
static func match_running(ai: FighterAI) -> bool:
	var arena: Node = ai.fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("is_match_running"):
		return bool(arena.is_match_running())
	return true

static func live_other(ai: FighterAI, f: FighterController) -> bool:
	return is_instance_valid(f) and f != ai.fighter and not f.is_queued_for_deletion() \
		and f.is_inside_tree() and not f.is_dead and is_finite(f.hp) and f.hp > 0.0 \
		and is_finite(f.max_hp) and f.max_hp > 0.0 and f.global_position.is_finite() and f.velocity.is_finite()

static func valid_enemy(ai: FighterAI, f: FighterController) -> bool:
	return live_other(ai, f) and not GameState.are_allies(ai.fighter.team_id, f.team_id, GameState.match_format)

static func slot_needs_sight(ai: FighterAI, slot: String) -> bool:
	return (slot == CombatIds.SLOT_Q or (slot == CombatIds.SLOT_E and not ai._mobility_e)
			or (slot == CombatIds.SLOT_R and ai.style in [CombatIds.CHAR_WHALE, CombatIds.CHAR_CLAUDE]))

static func cornered(ai: FighterAI) -> bool:
	var p: Vector3 = ai.fighter.global_position
	var limit: float = ai._arena_radius() - 3.4
	return limit < 0.0 or p.x * p.x + p.z * p.z > limit * limit

static func center_dir(ai: FighterAI) -> Vector3:
	var p: Vector3 = ai.fighter.global_position
	var c: Vector3 = Vector3(-p.x, 0.0, -p.z)
	return c.normalized() if c.length_squared() > 0.01 else Vector3.ZERO

static func spawn_dust(ai: FighterAI) -> void:
	var arena: Node = ai.fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("spawn_dust_ring"):
		arena.spawn_dust_ring(ai.fighter.global_position)

static func opponent_locked(ai: FighterAI) -> bool:
	if ai._op.hitstun_timer > 0.06 or ai._op.overload_timer > 0.0 or ai._op.state_name == FighterAI.STATE_CAST:
		return true
	return ai._op.state_name == FighterAI.STATE_ATTACK and ai._op.attack_hit_done

static func opponent_recovering(ai: FighterAI) -> bool:
	return ai._op.state_name == FighterAI.STATE_CAST or (ai._op.state_name == FighterAI.STATE_ATTACK and ai._op.attack_hit_done)

static func try_evade(ai: FighterAI, busy: bool) -> bool:
	if ai._threat_id == 0 and (not ai._opp_dodge_go or ai._clock < ai._opp_react_at):
		if ai._op.state_name == FighterAI.STATE_ATTACK and not ai._op.attack_hit_done and ai._opp_step_seen == ai._op.attack_step:
			return false
		if ai._op.state_name == FighterAI.STATE_CAST and ai._op.cast_slot == CombatIds.SLOT_R and not ai._op.cast_fired \
				and ai._opp_step_seen == AiThreatEval.AREA_WINDUP:
			return false
	return AiThreatEval.try_evade(ai, busy)

static func next_reach(ai: FighterAI) -> float:
	var next_step: int = (ai.fighter.attack_step % 4) + 1
	return FighterAI.REACH_HEAVY if next_step == 4 else FighterAI.REACH_LIGHT

static func opponent_execute(ai: FighterAI) -> bool:
	return ai.difficulty >= FighterAI.DIFF_MASTER and ai._breakaway.is_zero_approx() and is_instance_valid(ai._op) \
			and ai._op.max_hp > 0.0 and ai._op.hp < ai._op.max_hp * 0.28

static func giant_far_engage(ai: FighterAI) -> bool:
	return ai._dist_flat > 24.0 and GameState.is_giant_radius(ai._arena_radius())

static func find_needed_pickup(ai: FighterAI) -> Node3D:
	if ai.difficulty <= 0:
		return null
	if ai.difficulty == 1 and not giant_far_engage(ai):
		if ai._clock < ai._standard_scan_at:
			return null
		var pickup: Node3D = AiPickups.find_needed_pickup(ai)
		if pickup == null:
			ai._standard_scan_at = ai._clock + 0.20
		return pickup
	return AiPickups.find_needed_pickup(ai)

# ═══════════════════════ 镜影习惯追踪与开局反制 ═══════════════════════
static func mirroring_player(ai: FighterAI) -> bool:
	return ai.difficulty == FighterAI.DIFF_MIRROR and GameState.mode == GameState.GameMode.VS_AI \
		and is_instance_valid(ai._op) and ai._op.is_local_player and not ai._op.is_ai

static func clear_opening_counter(ai: FighterAI) -> void:
	ai._opening_habit = ""
	ai._opening_counter_timer = 0.0

static func load_mirror_habits(ai: FighterAI, data: Dictionary) -> void:
	clear_opening_counter(ai)
	if not mirroring_player(ai):
		return
	ai._opening_habit = Habits.get_opening_slot(data)
	if ai._opening_habit != "":
		ai._opening_counter_timer = 3.8

static func opening_counter_spacing_delta(ai: FighterAI) -> float:
	if ai._opening_counter_timer <= 0.0 or not mirroring_player(ai):
		return 0.0
	match ai._opening_habit:
		FighterAI.OPENING_MELEE: return 1.5
		CombatIds.SLOT_R: return -1.8
	return 0.0

static func opening_counter_strafe_boost(ai: FighterAI) -> float:
	if ai._opening_counter_timer > 0.0 and mirroring_player(ai) and ai._opening_habit in [CombatIds.SLOT_Q, CombatIds.SLOT_E]:
		return 0.45
	return 0.0

static func expect_domain(ai: FighterAI) -> bool:
	if ai._domain_hp < 0.0 or not mirroring_player(ai) or ai._op.max_hp <= 0.0 or ai._opponent_domain_active():
		return false
	var hp_pct: float = 100.0 * ai._op.hp / ai._op.max_hp
	return absf(hp_pct - ai._domain_hp) <= 8.0 and (ai._op.ult >= ai._op.max_ult * 0.9
			or (ai._op.state_name == FighterAI.STATE_CAST and ai._op.cast_slot == CombatIds.SLOT_F))
