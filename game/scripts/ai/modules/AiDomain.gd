extends RefCounted
## 未开阵只看自己的槽位。开阵后只用场上真实形态、世界圆心、半径和捕获名单。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiPersona = preload("res://scripts/ai/AiPersonaProfiles.gd")

const CAPTURE_RANGE: float = 12.0
const EDGE_GAP: float = 1.4

static func own_closed(ai: FighterAI) -> bool:
	return GameState.is_closed_domain(ai.fighter.fighter_slot)

static func cast_range(ai: FighterAI) -> float:
	var closed: bool = own_closed(ai)
	var reach: float = minf(GameState.get_domain_radius(closed), float(ai._tactics.get("ult_range", 18.0)))
	if closed and ai.difficulty >= 2:
		reach = minf(reach, AiPersona.f(ai.style, "domain_open_range", reach))
	return minf(CAPTURE_RANGE, reach) if closed and ai.difficulty >= 2 else reach

static func approaching_cast(ai: FighterAI) -> bool:
	if ai.difficulty < 2 or not ai._skill_ready(CombatIds.SLOT_F) or ai._dist_flat <= cast_range(ai):
		return false
	var arena: Node = ai.fighter.arena_ref
	return is_instance_valid(arena) and not (arena.has_method("is_domain_active") and arena.is_domain_active()) \
			and not ai._expect_domain()

static func active_closed(fighter: FighterController) -> bool:
	var arena: Node = fighter.arena_ref
	if not is_instance_valid(arena):
		return true
	if arena.has_method("is_domain_closed_barrier"):
		return bool(arena.is_domain_closed_barrier())
	var overlay: Variant = arena.get("domain_overlay")
	if is_instance_valid(overlay):
		var flag: Variant = overlay.get("is_closed_barrier")
		if flag != null:
			return bool(flag)
	# 旧场景只信阵主槽位。形态未知时不指挥角色撞墙。
	if arena.has_method("get_domain_owner"):
		var caster: FighterController = arena.get_domain_owner() as FighterController
		if is_instance_valid(caster):
			return GameState.is_closed_domain(caster.fighter_slot)
	return true

static func own_open_active(ai: FighterAI) -> bool:
	var arena: Node = ai.fighter.arena_ref
	return ai.difficulty >= 2 and is_instance_valid(arena) and arena.has_method("get_domain_owner") \
			and arena.get_domain_owner() == ai.fighter and not clash_active(ai.fighter) and not active_closed(ai.fighter)

static func enemy_domain_is_open(fighter: FighterController) -> bool:
	return not clash_active(fighter) and opponent_domain_active(fighter) and not active_closed(fighter)

static func enemy_domain_radius(fighter: FighterController) -> float:
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_active_domain_radius"):
			var active_r := float(arena.get_active_domain_radius())
			if is_finite(active_r) and active_r > 0.0:
				return active_r
		var ov: Variant = arena.get("domain_overlay")
		if ov != null and is_instance_valid(ov):
			var r_v: Variant = ov.get("active_radius")
			if r_v != null and is_finite(float(r_v)) and float(r_v) > 0.0:
				return float(r_v)
	return GameState.get_domain_radius(active_closed(fighter)) if is_instance_valid(fighter) else GameState.DOMAIN_RADIUS_CLOSED

static func domain_center_world(fighter: FighterController) -> Vector3:
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_active_domain_center"):
			var center: Variant = arena.get_active_domain_center()
			if center is Vector3 and center.is_finite():
				return center
		var ov: Variant = arena.get("domain_overlay")
		if is_instance_valid(ov) and ov is Node3D and ov.is_inside_tree() and ov.global_position.is_finite():
			return (ov as Node3D).global_position
	return Vector3.ZERO

## 一次领域只掷一次意愿。被捕获或低血量时，困难以上在首个合法取消窗口抢对顶。
static func try_counter(ai: FighterAI) -> bool:
	if not opponent_domain_active(ai.fighter) or clash_active(ai.fighter):
		ai._domain_roll_done = false
		ai._domain_roll_pass = false
		ai._domain_kite_timer = 0.0
		return false
	if not domain_affects_me(ai.fighter, ai.fighter.arena_ref):
		return false
	var trapped: bool = enemy_closed_barrier_active(ai.fighter)
	if not ai._domain_roll_done:
		ai._domain_roll_done = true
		var base_p: float = FighterAI.DOMAIN_COUNTER[ai.difficulty]
		var counter_p: float = base_p if trapped else clampf(base_p * AiPersona.f(ai.style, "domain_counter_mul", 1.0), 0.10, 0.98)
		ai._domain_roll_pass = randf() < counter_p
		if ai.difficulty >= 2 and not ai._can_cast(CombatIds.SLOT_F):
			ai._domain_kite_timer = 0.32
	var hp_floor: float = AiPersona.f(ai.style, "domain_counter_hp_floor", 0.78)
	if not ai._domain_roll_pass and (ai.difficulty < 2 or (ai.fighter.hp >= ai.fighter.max_hp * hp_floor and not trapped)):
		return false
	if not ai.fighter._can_cancel_into("skill") or not ai._cast(CombatIds.SLOT_F):
		return false
	ai._ult_wait = 0.0
	ai.combo_left = 0
	ai._dodge_jump_after = -1.0
	return true

static func try_evacuate(ai: FighterAI, delta: float) -> bool:
	var direction: Vector3 = open_domain_evac_dir(ai)
	if direction.is_zero_approx():
		return false
	ai.combo_left = 0
	ai.pause_timer = 0.0
	ai.slide_timer = 0.0
	ai._after_combo_timer = 0.0
	ai._counter_window = 0.0
	ai.fighter.wish_dir = Vector3.ZERO
	if ai._clock >= ai._evac_dodge_at and ai._dodge_lock <= 0.0 and ai._dash_path_clear(direction):
		if ai.fighter.try_dodge(direction):
			ai._evac_dodge_at = ai._clock + 0.85
			ai._dodge_lock = maxf(FighterAI.DODGE_LOCK[ai.difficulty], 0.50)
			return true
	ai.fighter.rotation.y = lerp_angle(ai.fighter.rotation.y, atan2(-direction.x, -direction.z),
			minf(1.0, delta * FighterAI.TURN_SPEED[ai.difficulty]))
	ai._apply_movement(delta, false, direction)
	return true

## 径向出口若在场外，最近可行点在领域圆与场地圆的交点。标准场同心时可能完全无解。
static func open_domain_evac_dir(ai: FighterAI) -> Vector3:
	if ai.difficulty < 2 or not enemy_domain_is_open(ai.fighter) or not domain_affects_me(ai.fighter, ai.fighter.arena_ref):
		return Vector3.ZERO
	if ai.fighter.domain_buff_id != "" or (ai.fighter.state_name == FighterAI.STATE_CAST and ai.fighter.cast_slot == CombatIds.SLOT_F):
		return Vector3.ZERO
	if ai._can_cast(CombatIds.SLOT_F) and (not ai._domain_roll_done or ai._domain_roll_pass):
		return Vector3.ZERO
	var center: Vector3 = domain_center_world(ai.fighter)
	var c: Vector2 = Vector2(center.x, center.z)
	var p: Vector2 = Vector2(ai.fighter.global_position.x, ai.fighter.global_position.z)
	var rel: Vector2 = p - c
	var radius: float = enemy_domain_radius(ai.fighter)
	var max_r: float = ai._arena_radius() - GameState.CHAR_FOOTPRINT * 0.5
	var slack: float = c.length() + max_r - radius
	if slack <= 0.01 or rel.length() > radius:
		return Vector3.ZERO
	var target_r: float = radius + minf(0.25, slack * 0.5)
	var u: Vector2 = rel.normalized() if not rel.is_zero_approx() else Vector2(-ai._dir.x, -ai._dir.z)
	if u.is_zero_approx():
		u = Vector2.RIGHT
	if (c + u * target_r).length() > max_r and not c.is_zero_approx():
		var inward: Vector2 = -c.normalized()
		var cosine: float = (c.length_squared() + target_r * target_r - max_r * max_r) / (2.0 * c.length() * target_r)
		var side: float = 1.0 if inward.cross(u) >= 0.0 else -1.0
		u = inward.rotated(acos(clampf(cosine, -1.0, 1.0)) * side)
	var exit_dir: Vector2 = (u * target_r - rel).normalized()
	# 仅直线被掩体挡住时才试探绕行，两侧都受阻交给常规脱困。
	for angle: float in [0.0, 0.35, -0.35, 0.75, -0.75, 1.25, -1.25, 1.7, -1.7]:
		var ray: Vector2 = exit_dir.rotated(angle * ai.strafe_dir)
		var distance: float = ray_exit_circle_t(rel, ray, target_r)
		if distance <= 0.0 or (p + ray * distance).length() > max_r + 0.001:
			continue
		var direction: Vector3 = Vector3(ray.x, 0.0, ray.y)
		if not ai.fighter.test_move(ai.fighter.global_transform, direction * minf(1.8, distance)):
			return direction
	ai._begin_obstacle_strafe({})
	return Vector3.ZERO

## 圈外仍可射击。拦住向圈心的赶路冲刺和寻路，防止刚出圈就被 GIANT 追击拉回。
static func holding_open_edge(ai: FighterAI) -> bool:
	return holding_enemy_edge(ai) and not active_closed(ai.fighter)

static func holding_enemy_edge(ai: FighterAI) -> bool:
	if ai.difficulty < 2 or not opponent_domain_active(ai.fighter) or clash_active(ai.fighter):
		return false
	var gap: float = dist_to_domain_center(ai.fighter) - enemy_domain_radius(ai.fighter)
	return gap > 0.0 and gap < 7.0 and not enemy_closed_barrier_active(ai.fighter)

static func guard_open_edge(ai: FighterAI, want: Vector3) -> Vector3:
	return guard_enemy_edge(ai, want) if holding_open_edge(ai) else want

## 圈外人没有被补抓，也不应自行走进去吃减益。正对圆心时把被截掉的分量转成沿边走位。
static func guard_enemy_edge(ai: FighterAI, want: Vector3) -> Vector3:
	if not holding_enemy_edge(ai) or want.is_zero_approx():
		return want
	var rel: Vector3 = ai.fighter.global_position - domain_center_world(ai.fighter)
	rel.y = 0.0
	var gap: float = rel.length() - enemy_domain_radius(ai.fighter)
	var out: Vector3 = rel.normalized()
	var minimum: float = clampf((EDGE_GAP - gap) * 0.75, -1.0, 0.75)
	var tangent: Vector3 = Vector3(-out.z, 0.0, out.x)
	var lateral: float = want.normalized().dot(tangent)
	if ai._cornered() and out.dot(ai._center_dir()) < 0.0:
		minimum = minf(0.0, minimum)
		lateral = ai._center_dir().dot(tangent)
	if want.normalized().dot(out) >= minimum:
		return want
	var side: float = signf(lateral) if absf(lateral) > 0.08 else ai.strafe_dir
	return (out * minimum + tangent * side * sqrt(maxf(0.0, 1.0 - minimum * minimum))) * want.length()

static func ray_exit_circle_t(rel: Vector2, u: Vector2, target_r: float) -> float:
	# 解 |rel + t*u|^2 = target_r^2 的正向远根（rel = p - center，u 为单位向量），即沿射线出圈的最短距离。
	var wu := rel.dot(u)
	var c_term := rel.length_squared() - target_r * target_r
	var disc := wu * wu - c_term
	if disc < 0.0:
		return -1.0
	return -wu + sqrt(disc)

## 实体墙只限制展开瞬间被捕获且仍在圈内的敌人。
static func enemy_closed_barrier_active(fighter: FighterController) -> bool:
	var arena: Node = fighter.arena_ref
	if not opponent_domain_active(fighter) or clash_active(fighter) or not active_closed(fighter):
		return false
	# ArenaMain 未公开被困查询，旧场景没有名单时沿用圈内判定。
	var trapped: Variant = arena.get("_domain_trapped_ids") if is_instance_valid(arena) else null
	return trapped.has(fighter.get_instance_id()) if trapped is Dictionary else domain_affects_me(fighter, arena)

static func dist_to_domain_center(fighter: FighterController) -> float:
	if fighter == null or not is_instance_valid(fighter):
		return 0.0
	var center := domain_center_world(fighter)
	var p := fighter.global_position
	return Vector2(p.x - center.x, p.z - center.z).length()

static func domain_affects_me(fighter: FighterController, arena: Node) -> bool:
	if arena != null and is_instance_valid(arena) and arena.has_method("is_domain_debuff_active_on"):
		return bool(arena.is_domain_debuff_active_on(fighter))
	if clash_active(fighter) or not opponent_domain_active(fighter):
		return false
	if is_instance_valid(arena) and arena.has_method("is_position_in_domain"):
		return bool(arena.is_position_in_domain(fighter.global_position, false))
	return dist_to_domain_center(fighter) <= enemy_domain_radius(fighter)

static func avoid_closed_wall(ai: FighterAI, dir: Vector3) -> Vector3:
	if dir.is_zero_approx() or not enemy_closed_barrier_active(ai.fighter):
		return dir
	return ai._steer_inside_circle(dir, domain_center_world(ai.fighter), enemy_domain_radius(ai.fighter) - 0.8)

static func opponent_domain_active(fighter: FighterController) -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena):
		if arena.has_method("is_domain_active") and arena.has_method("get_domain_owner"):
			if not bool(arena.is_domain_active()):
				return false
			var owner := arena.get_domain_owner() as FighterController
			return is_instance_valid(owner) and owner != fighter \
					and not GameState.are_allies(owner.team_id, fighter.team_id, GameState.match_format)
	# 兜底：自己身上挂着领域 debuff，说明正身处敌方领域内
	return fighter.domain_debuff_id != ""

## 返回当前对「我」生效的敌方领域属主 char_id（whale/claude/chatgpt/gemini）；已逃出开放领域圈外或领域未波及我时返回 ""
static func enemy_domain_id(fighter: FighterController) -> String:
	var arena: Node = fighter.arena_ref
	if not domain_affects_me(fighter, arena):
		return ""
	if is_instance_valid(arena) and arena.has_method("get_domain_owner"):
		var owner := arena.get_domain_owner() as FighterController
		return owner.char_id if is_instance_valid(owner) and owner != fighter else ""
	# 兜底：debuff id 即施术者 char_id（domain_debuff_id 由 ArenaMain 按圈内范围实时刷新）
	var debuff: String = fighter.domain_debuff_id
	if debuff in CombatIds.ALL_CHARS:
		return debuff
	return ""

## 领域对顶（clash）是否正在进行
static func clash_active(fighter: FighterController) -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("is_clash_active"):
		return bool(arena.is_clash_active())
	return false
