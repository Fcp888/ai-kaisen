extends RefCounted
## 标准、困难和超大场远距离的晶石筛选。目标和限频时间归当前 AI 所有。

const PICKUP_GROUP := "pickup"
const HP := "hp"
const MP := "mp"
const ULT := "ult"

# 旧场景的 pickup 组也可能包含只提供 kind 属性的 Node3D。
static func _pickup_kind(p: Node3D) -> String:
	if p is StageProps.EnergyPickup:
		return (p as StageProps.EnergyPickup).kind
	return String(p.get("kind"))

static func needs_pickup(fighter: FighterController, kind: String) -> bool:
	match kind:
		HP: return fighter.hp < fighter.max_hp * 0.58
		MP: return fighter.mp < fighter.max_mp * 0.38
		ULT: return fighter.ult < fighter.max_ult * 0.95
	return false

static func pickup_in_range(fighter: FighterController, p: StageProps.EnergyPickup) -> bool:
	if not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_visible_in_tree() or not needs_pickup(fighter, p.kind):
		return false
	var offset := p.global_position - fighter.global_position
	return offset.is_finite() and absf(offset.y) <= 2.0 and Vector2(offset.x, offset.z).length_squared() <= 14.0 * 14.0

## 缓存期间也要检查刚出现的结界与脱围方向，避免绕回减益圈或追着墙外的晶石跑。
static func _on_route(ai: FighterAI, orb: Node3D) -> bool:
	var offset: Vector3 = orb.global_position - ai.fighter.global_position
	if not offset.is_finite():
		return false
	offset.y = 0.0
	if not ai._breakaway.is_zero_approx() and offset.normalized().dot(ai._breakaway) < 0.55:
		return false
	if ai._opponent_domain_active():
		var rel: Vector3 = orb.global_position - ai._domain_center_world()
		var gap: float = Vector2(rel.x, rel.z).length() - ai._enemy_domain_radius()
		if ai._enemy_closed_barrier_active():
			return gap <= -0.8
		if not ai._domain_affects_me(ai.fighter.arena_ref):
			return gap >= 1.0
	return true

## 只在扫描时比较到达时间。混战优先补血，已经被人抢先占住的落点不值得追。
static func _race_cost(ai: FighterAI, orb: StageProps.EnergyPickup, distance: float) -> float:
	var arena: Node = ai.fighter.arena_ref
	if ai.difficulty < 2 or GameState.match_format == GameState.MatchFormat.DUEL_1V1 or not arena.has_method("get_fighters"):
		return 0.0
	var eta: float = distance / maxf(1.0, ai.fighter.move_speed)
	var wounded: bool = orb.kind == HP and ai.fighter.hp < ai.fighter.max_hp * 0.45
	var cost: float = -5.0 if wounded else 0.0
	for candidate in arena.get_fighters():
		var other: FighterController = candidate as FighterController
		if not ai._live_other(other) or not is_finite(other.move_speed):
			continue
		var rival_eta: float = other.global_position.distance_to(orb.global_position) / maxf(1.0, other.move_speed)
		if GameState.are_allies(ai.fighter.team_id, other.team_id, GameState.match_format):
			if orb.kind == HP and other.hp / other.max_hp < ai.fighter.hp / ai.fighter.max_hp and rival_eta <= eta + 0.45:
				return INF
		elif GameState.match_format == GameState.MatchFormat.FFA_4P:
			if rival_eta + 0.18 < eta:
				return INF
			if absf(eta - rival_eta) < 0.3:
				cost += 2.0 if rival_eta < eta else -1.0
	return cost

## 困难以上只缓存最近目标，空扫描也限频。两次扫描间仍检查目标是否已被抢走。
static func seek_pickup(ai: FighterAI) -> Node3D:
	if (ai._dist_flat < 4.0 and ai._breakaway.is_zero_approx()) or ai._clash_active():
		return null
	if ai._clock < ai._pickup_scan_at:
		return ai._pickup_target if pickup_in_range(ai.fighter, ai._pickup_target) and _on_route(ai, ai._pickup_target) else null
	ai._pickup_scan_at = ai._clock + 0.35
	ai._pickup_target = null
	if not (needs_pickup(ai.fighter, HP) or needs_pickup(ai.fighter, MP) or needs_pickup(ai.fighter, ULT)):
		return null
	var arena: Node = ai.fighter.arena_ref if is_instance_valid(ai.fighter.arena_ref) else ai.fighter.get_parent()
	if not is_instance_valid(arena) or not arena.is_inside_tree():
		return null
	var best_score: float = INF
	for node in arena.get_tree().get_nodes_in_group(PICKUP_GROUP):
		var orb := node as StageProps.EnergyPickup
		if not pickup_in_range(ai.fighter, orb) or not arena.is_ancestor_of(orb) or not _on_route(ai, orb):
			continue
		var distance: float = ai.fighter.global_position.distance_to(orb.global_position)
		var score: float = distance + _race_cost(ai, orb, distance)
		if score < best_score:
			best_score = score
			ai._pickup_target = orb
	return ai._pickup_target

## 超大场远距（arena_r > 40m 且 >24m）：放宽晶石需求阈值并扩大到 26m 顺路半径，只拿不会大幅偏离对手路线的晶石。
static func pickup_giant_far_ok(ai: FighterAI, p: Node3D) -> bool:
	if p == null or not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_visible_in_tree():
		return false
	var me := ai.fighter.global_position
	var pp := p.global_position
	var flat_d := Vector2(pp.x - me.x, pp.z - me.z).length()
	if not pp.is_finite() or flat_d > 26.0 or absf(pp.y - me.y) > 4.5 or not _on_route(ai, p):
		return false
	var k: String = _pickup_kind(p)
	var need: bool = ((k == HP and ai.fighter.hp < ai.fighter.max_hp * 0.82)
		or (k == MP and ai.fighter.mp < ai.fighter.max_mp * 0.70)
		or (k == ULT and ai.fighter.ult < ai.fighter.max_ult * 0.96))
	if not need:
		return false
	if ai._op != null and is_instance_valid(ai._op):
		var op_d: float = Vector2(pp.x - ai._op.global_position.x, pp.z - ai._op.global_position.z).length()
		var detour := (flat_d + op_d) - ai._dist_flat
		if detour > 20.0:
			return false
	return true

static func seek_giant_far_pickup(ai: FighterAI) -> Node3D:
	if ai._clash_active():
		return null
	if ai._clock < ai._pickup_scan_at:
		return ai._pickup_target if pickup_giant_far_ok(ai, ai._pickup_target) else null
	ai._pickup_scan_at = ai._clock + 0.35
	ai._pickup_target = null
	var arena: Node = ai.fighter.arena_ref if is_instance_valid(ai.fighter.arena_ref) else ai.fighter.get_parent()
	if not is_instance_valid(arena) or not arena.is_inside_tree():
		return null
	var best_score := INF
	for node in ai.get_tree().get_nodes_in_group(PICKUP_GROUP):
		var p := node as StageProps.EnergyPickup
		if not pickup_giant_far_ok(ai, p) or not arena.is_ancestor_of(p):
			continue
		var me := ai.fighter.global_position
		var pp := p.global_position
		var flat_d := Vector2(pp.x - me.x, pp.z - me.z).length()
		var op_d: float = (Vector2(pp.x - ai._op.global_position.x, pp.z - ai._op.global_position.z).length()
				if (ai._op != null and is_instance_valid(ai._op)) else flat_d)
		var detour: float = maxf(0.0, (flat_d + op_d) - ai._dist_flat)
		var score: float = detour * 1.4 + flat_d * 0.6 + _race_cost(ai, p, flat_d)
		if score < best_score:
			best_score = score
			ai._pickup_target = p
	return ai._pickup_target

## 新手不抢球，标准保留原有的 8 米范围与资源阈值；超大场远距改用顺路晶石搜索。
static func find_needed_pickup(ai: FighterAI) -> Node3D:
	if ai.difficulty <= 0 or not ai.is_inside_tree() or ai._peeling or not is_instance_valid(ai.fighter.arena_ref):
		return null
	if ai._giant_far_engage():
		return seek_giant_far_pickup(ai)
	if ai.difficulty >= 2:
		return seek_pickup(ai)
	var me: Vector3 = ai.fighter.global_position
	var best: Node3D = null
	var best_d: float = 8.0
	for n in ai.get_tree().get_nodes_in_group(PICKUP_GROUP):
		var p: Node3D = n as Node3D
		if not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_visible_in_tree() \
				or not ai.fighter.arena_ref.is_ancestor_of(p) or not p.global_position.is_finite():
			continue
		var d: float = Vector2(p.global_position.x - me.x, p.global_position.z - me.z).length()
		var k: String = _pickup_kind(p)
		if d <= best_d and absf(p.global_position.y - me.y) <= 2.0 and (
				(k == HP and ai.fighter.hp < ai.fighter.max_hp * 0.72)
				or (k == MP and ai.fighter.mp < ai.fighter.max_mp * 0.55)
				or (k == ULT and ai.fighter.ult < ai.fighter.max_ult * 0.90)):
			best = p
			best_d = d
	return best
