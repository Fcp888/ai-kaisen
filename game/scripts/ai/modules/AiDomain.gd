extends RefCounted
## 敌方领域、结界与逃逸路线。查询只依赖角色和当前场景，走位决策才读取 AI 状态。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")

## 对顶中不撤离。旧场景按覆盖层或全局设置判断结界。
static func enemy_domain_is_open(fighter: FighterController) -> bool:
	if clash_active(fighter) or not opponent_domain_active(fighter):
		return false
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("is_domain_closed_barrier"):
			return not bool(arena.is_domain_closed_barrier())
		var ov: Variant = arena.get("domain_overlay")
		if ov != null and is_instance_valid(ov):
			var flag: Variant = ov.get("is_closed_barrier")
			if flag != null:
				return not bool(flag)
	return not GameState.is_closed_domain()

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
	return GameState.get_domain_radius()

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

## 高阶 AI（tier >= 3）：敌方开放领域（not is_closed_barrier）且自身未开大时，沿领域圆外侧最短可行方向撤离。
## 能立即对顶或没有安全出口时原地应战。只在圈内计算路线，出圈后交给边缘走位。
static func open_domain_evac_dir(ai: FighterAI) -> Vector3:
	if ai.difficulty < 3 or not enemy_domain_is_open(ai.fighter) or not domain_affects_me(ai.fighter, ai.fighter.arena_ref):
		return Vector3.ZERO
	if ai.fighter.domain_buff_id != "" or (ai.fighter.state_name == FighterAI.STATE_CAST and ai.fighter.cast_slot == CombatIds.SLOT_F):
		return Vector3.ZERO
	# 能马上开 F 对顶时不逃（tier >= 3 对顶意愿 100%，交由 _decide 的对顶逻辑处理）。
	if ai._can_cast(CombatIds.SLOT_F):
		return Vector3.ZERO
	var center := domain_center_world(ai.fighter)
	var d_r := enemy_domain_radius(ai.fighter)
	var p := ai.fighter.global_position
	var rel := Vector2(p.x - center.x, p.z - center.z)
	var dist_c := rel.length()
	var target_r := d_r + 1.25
	var max_r := maxf(2.0, ai._arena_radius() - 1.15)
	if Vector2(center.x, center.z).length() + max_r < target_r:
		return Vector3.ZERO
	var u0 := rel / dist_c if dist_c > 0.05 else Vector2(-ai._dir.x, -ai._dir.z).normalized()
	if u0.length_squared() < 0.01:
		u0 = Vector2.RIGHT
	var best_dir := Vector3.ZERO
	var best_score := INF
	for deg in [0.0, 14.0, -14.0, 28.0, -28.0, 42.0, -42.0, 58.0, -58.0, 75.0, -75.0, 95.0, -95.0]:
		var deg_f: float = float(deg)
		var u := u0.rotated(deg_to_rad(deg_f))
		var t_exit := ray_exit_circle_t(rel, u, target_r)
		if t_exit <= 0.0:
			continue
		if (Vector2(p.x, p.z) + u * t_exit).length_squared() > max_r * max_r:
			continue
		var score := t_exit + absf(deg_f) * 0.012
		var direction := Vector3(u.x, 0.0, u.y)
		if score < best_score and not ai.fighter.test_move(ai.fighter.global_transform, direction * minf(1.8, t_exit)):
			best_score = score
			best_dir = direction
			if deg_f == 0.0:
				break
	return best_dir

## 圈外仍可射击。拦住向圈心的赶路冲刺和寻路，防止刚出圈就被 GIANT 追击拉回。
static func holding_open_edge(ai: FighterAI) -> bool:
	if ai.difficulty < 3 or ai._opponent_execute() or not enemy_domain_is_open(ai.fighter):
		return false
	var gap := dist_to_domain_center(ai.fighter) - enemy_domain_radius(ai.fighter)
	return gap > 0.0 and gap < 7.0

static func guard_open_edge(ai: FighterAI, want: Vector3) -> Vector3:
	if not holding_open_edge(ai):
		return want
	var rel := ai.fighter.global_position - domain_center_world(ai.fighter)
	rel.y = 0.0
	var gap := rel.length() - enemy_domain_radius(ai.fighter)
	if gap > 2.5:
		return want
	var out := rel.normalized()
	# 距离边界 1.25m 时径向速度为零，继续切向走位。靠近场地墙时允许停下。
	var minimum := clampf((1.25 - gap) * 0.8, -1.0, 0.6) * want.length()
	if ai._cornered() and out.dot(ai._center_dir()) < 0.0:
		minimum = minf(0.0, minimum)
	return (want + out * maxf(0.0, minimum - want.dot(out))).limit_length(want.length())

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
	if clash_active(fighter) or not opponent_domain_active(fighter) or enemy_domain_is_open(fighter):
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
