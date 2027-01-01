extends RefCounted
## 多人选敌与短时威胁感知。只读取战场上已出现的动作、位置和弹体。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiPersona = preload("res://scripts/ai/AiPersonaProfiles.gd")
const AREA_WINDUP: int = -2

## 仅在换敌采样时看全场。分数单位是米，越小越优先；近似同分保留原锁定。
static func pick_best_enemy(ai: FighterAI) -> FighterController:
	var me: FighterController = ai.fighter
	var arena: Node = me.arena_ref
	ai._peeling = false
	ai._breakaway = Vector3.ZERO
	if not is_instance_valid(arena) or not arena.has_method("get_fighters"):
		return me.opponent if ai._valid_enemy(me.opponent) else null
	var enemies: Array[FighterController] = []
	var ally: FighterController = null
	for candidate in arena.get_fighters():
		if not is_instance_valid(candidate):
			continue
		var other: FighterController = candidate as FighterController
		if not ai._live_other(other):
			continue
		if GameState.are_allies(me.team_id, other.team_id, GameState.match_format):
			ally = other
		else:
			enemies.append(other)
	var ffa: bool = ai.difficulty >= 2 and GameState.match_format == GameState.MatchFormat.FFA_4P
	if ffa and not ai._clash_active():
		ai._breakaway = _escape_pressure(ai, enemies)
		if not ai._breakaway.is_zero_approx():
			ai.combo_left = 0
			ai._counter_window = 0.0
			ai.slide_timer = 0.0
			ai.move_mode = FighterAI.MOVE_RETREAT
	var trapped: bool = ai._enemy_closed_barrier_active()
	var center: Vector3 = ai._domain_center_world() if trapped else Vector3.ZERO
	var radius: float = ai._enemy_domain_radius() if trapped else 0.0
	var best: FighterController = null
	var best_score: float = INF
	for foe in enemies:
		var distance: float = me.global_position.distance_to(foe.global_position)
		var hp_ratio: float = clampf(foe.hp / foe.max_hp, 0.0, 1.0)
		var score: float = distance - (1.0 - hp_ratio) * 4.0
		var peel: float = _peel_value(ally, foe) if ai.difficulty >= 2 and is_instance_valid(ally) else 0.0
		score -= peel
		if foe == me.opponent:
			score -= 1.25
		if trapped and Vector2(foe.global_position.x - center.x, foe.global_position.z - center.z).length() > radius:
			score += radius
		if ffa:
			if not ai._breakaway.is_zero_approx():
				# 被包夹先看近处出手者，不能被远方残血牵着穿过人群。
				if foe.opponent == me and distance < 9.0:
					score -= 5.0 if foe.state_name in [FighterAI.STATE_ATTACK, FighterAI.STATE_CAST] else 3.0
			elif hp_ratio < 0.28 and foe.invuln_timer < 0.2:
				score -= (1.0 - hp_ratio / 0.28) * 8.0 * clampf((22.0 - distance) / 10.0, 0.0, 1.0)
		if score < best_score:
			best_score = score
			best = foe
			ai._peeling = peel > 0.0
	return best

static func _peel_value(ally: FighterController, foe: FighterController) -> float:
	var distance: float = ally.global_position.distance_to(foe.global_position)
	var close_hit: bool = distance < FighterAI.REACH_HEAVY + 0.8 and foe.state_name == FighterAI.STATE_ATTACK
	var focused: bool = foe.opponent == ally and distance < 15.0
	if not focused and not close_hit:
		return 0.0
	var low: bool = ally.hp <= ally.max_hp * 0.36
	var combo: bool = foe.combo_count >= 2 and foe.combo_decay > 0.0 and focused
	var pinned: bool = ally.hitstun_timer > 0.0
	if not low and not pinned and not combo:
		return 0.0
	var urgency: float = (7.0 if low else 0.0) + (8.0 if pinned or combo else 0.0)
	return urgency + (3.0 if close_hit or foe.state_name == FighterAI.STATE_CAST else 0.0)

## 以最大化最近追兵的脱离角为准。两侧夹击时沿垂直方向脱围，不归一化相消的合力。
static func _escape_pressure(ai: FighterAI, enemies: Array[FighterController]) -> Vector3:
	var incoming: Array[Vector3] = []
	var press_r: float = AiPersona.f(ai.style, "ffa_pressure_radius", 9.0)
	for foe in enemies:
		var offset: Vector3 = foe.global_position - ai.fighter.global_position
		var distance: float = offset.length()
		if distance >= press_r or (foe.opponent != ai.fighter and distance > FighterAI.REACH_HEAVY):
			continue
		offset.y = 0.0
		incoming.append(offset.normalized() if not offset.is_zero_approx() else Vector3.FORWARD)
	if incoming.size() < 2:
		return Vector3.ZERO
	var inward: Vector3 = ai._center_dir()
	var cornered: bool = ai._cornered()
	var best: Vector3 = -incoming[0]
	var best_score: float = -INF
	for i in range(12):
		var direction: Vector3 = -incoming[0].rotated(Vector3.UP, i * TAU / 12.0)
		var score: float = 1.0
		for toward in incoming:
			score = minf(score, -direction.dot(toward))
		score += direction.dot(inward) * (0.85 if cornered else 0.08)
		if score > best_score and not ai.fighter.test_move(ai.fighter.global_transform, direction * 1.6):
			best_score = score
			best = direction
	return best

static func scan_threats(ai: FighterAI) -> void:
	ai._threat_id = 0
	ai._threat_tti = 99.0
	var arena: Node = ai.fighter.arena_ref
	if arena == null or not is_instance_valid(arena):
		return
	var me_c: Vector3 = ai.fighter.global_position + Vector3(0, 0.95, 0)
	var seen_now: Dictionary = {}
	for child in arena.get_children():
		var proj: Projectile = child as Projectile
		if proj == null or proj.is_queued_for_deletion() or not is_instance_valid(proj.owner_fighter) \
				or proj.owner_fighter == ai.fighter or proj.owner_fighter.is_queued_for_deletion():
			continue
		if proj.owner_fighter is FighterController \
				and GameState.are_allies(ai.fighter.team_id, (proj.owner_fighter as FighterController).team_id, GameState.match_format):
			continue
		if not proj.global_position.is_finite() or not proj.direction.is_finite() or not is_finite(proj.speed) \
				or proj.speed <= 0.0 or not is_finite(proj.radius):
			continue
		# 追踪弹离开预估命中线再绕回来仍用第一眼的结果，直到实例离场才清理。
		var id: int = proj.get_instance_id()
		seen_now[id] = true
		var to_me: Vector3 = me_c - proj.global_position
		var dirn: Vector3 = proj.direction
		var along: float = to_me.dot(dirn)
		if along <= 0.0:
			continue
		var spd: float = maxf(proj.speed, 1.0)
		var tti: float = along / spd
		if tti > FighterAI.THREAT_SIGHT:
			continue
		var lat: Vector3 = to_me - dirn * along
		var hit_r: float = proj.radius + 0.72 + 0.35
		if proj.homing_strength > 0.0:
			hit_r += 0.9
		if lat.length() > hit_r:
			continue
		var big: bool = proj.proj_type in FighterAI.BIG_TYPES
		if not ai._threat_seen.has(id):
			# 每颗弹体只掷一次骰子：是否注意到它（避免旧版每帧掷骰导致「必定闪避」）
			var p: float = FighterAI.NOTICE_BIG[ai.difficulty] if big else FighterAI.NOTICE_SMALL[ai.difficulty]
			ai._threat_seen[id] = [randf() < p, ai._clock]
		var record: Array = ai._threat_seen[id]
		if tti < ai._threat_tti and (ai.difficulty < 2 or bool(record[0])):
			ai._threat_tti = tti
			ai._threat_id = id
			ai._threat_big = big
			lat.y = 0.0
			ai._threat_lat = lat.normalized() if lat.length() > 0.25 else dirn.cross(Vector3.UP).normalized() * ai.strafe_dir
	for k in ai._threat_seen.keys():
		if not seen_now.has(k):
			ai._threat_seen.erase(k)

## 范围震退按配置半径判断，点名漩涡和落星只在对手已朝自己施放时响应。布环没有瞬时命中。
static func _area_windup(ai: FighterAI) -> bool:
	var foe: FighterController = ai._op
	if ai.difficulty < 2 or foe.state_name != FighterAI.STATE_CAST or foe.cast_slot != CombatIds.SLOT_R or foe.cast_fired:
		return false
	var tactics: Dictionary = foe.char_info.get("ai", {})
	var radius: float = float(tactics.get("r_radius", 0.0))
	if radius > 0.0:
		return ai._dist <= radius and not bool(ai._query_shot_sight(true).blocked)
	if foe.opponent != ai.fighter:
		return false
	return foe.char_id == CombatIds.CHAR_GEMINI or (foe.char_id == CombatIds.CHAR_WHALE \
			and not bool(ai._query_shot_sight(true).blocked))

static func _evade(ai: FighterAI, direction: Vector3, impact: float, strong: bool) -> bool:
	var grounded: bool = ai.fighter.is_on_floor() and ai.fighter.takeoff_timer <= 0.0
	if ai.difficulty >= 2:
		direction = AiDomain.guard_enemy_edge(ai, ai._steer_off_wall(ai._avoid_closed_wall(direction)))
		if ai.fighter.test_move(ai.fighter.global_transform, direction * 1.35):
			direction = AiDomain.guard_enemy_edge(ai, ai._steer_off_wall(ai._avoid_closed_wall(-direction)))
	if not ai.fighter.try_dodge(direction):
		return false
	ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
	ai._counter_window = 0.62 * AiPersona.f(ai.style, "counter_window_mul", 1.0) if ai.difficulty >= 2 else 0.0
	ai._dodge_jump_after = -1.0
	# 跳会回收闪避无敌。预估打击越过自己后再切跳，不提前浪费这次闪避。
	var jc_p: float = clampf(FighterAI.JUMP_CANCEL[ai.difficulty] * AiPersona.f(ai.style, "jump_cancel_mul", 1.0), 0.0, 0.92)
	if strong and grounded and ai.difficulty >= 2 and randf() < jc_p:
		ai._dodge_jump_after = clampf(impact + 0.055, 0.14, 0.28)
	return true

static func try_evade(ai: FighterAI, busy: bool) -> bool:
	var foe: FighterController = ai._op
	var melee: bool = foe.state_name == FighterAI.STATE_ATTACK and not foe.attack_hit_done
	var area: bool = _area_windup(ai)
	if not melee and not area:
		ai._opp_step_seen = -1
	if ai._dodge_lock > 0.0 or ai.fighter.hitstun_timer > 0.0 or ai.fighter.state_name == FighterAI.STATE_DODGE:
		return false
	if ai.fighter.state_name == FighterAI.STATE_CAST and ai.fighter.cast_slot == CombatIds.SLOT_F:
		return false

	# A. 弹体威胁（巨鲸 / 封禁 / 紫星 / 水弹 …）
	if ai._threat_id != 0 and ai._threat_seen.has(ai._threat_id) and is_instance_id_valid(ai._threat_id):
		var rec: Array = ai._threat_seen[ai._threat_id]
		var noticed: bool = bool(rec[0])
		var since: float = ai._clock - float(rec[1])
		# 困难及以上可从出招/施法中直接闪避 CANCEL；标准只在被巨型弹体锁定时才肯中断动作
		var can_cancel: bool = (not busy) or ai.difficulty >= 2 or ai._threat_big
		var dodge_tti: float = FighterAI.DODGE_TTI[ai.difficulty]
		if ai._opening_counter_strafe_boost() > 0.0 and ai._op.state_name == FighterAI.STATE_CAST \
				and ai._op.cast_slot in [CombatIds.SLOT_Q, CombatIds.SLOT_E]:
			dodge_tti += 0.06
		if noticed and can_cancel and since >= FighterAI.REACTION[ai.difficulty] and ai._threat_tti <= dodge_tti:
			if _evade(ai, pick_dodge_dir(ai, ai._threat_lat), ai._threat_tti, ai._threat_big):
				rec[0] = false
				return true

	# 每段前摇只作一次选择。第四拳 0.86 秒，实际命中点在约 0.292 秒。
	if not area and (not melee or ai._dist >= FighterAI.REACH_HEAVY + 0.8 or bool(ai._query_shot_sight(true).blocked)):
		return false
	var step: int = AREA_WINDUP if area else foe.attack_step
	if step != ai._opp_step_seen:
		ai._opp_step_seen = step
		ai._opp_react_at = ai._clock + FighterAI.REACTION[ai.difficulty]
		var chance: float = clampf(FighterAI.CANCEL_DODGE[ai.difficulty] * AiPersona.f(ai.style, "cancel_dodge_mul", 1.0), 0.0, 0.94)
		if melee and step < 3:
			chance *= 0.5
		if melee and ai._mirroring_player() and ai._finisher > 0:
			if step == ai._finisher:
				chance = 0.88
			elif step < ai._finisher:
				chance *= 0.35
		ai._opp_dodge_go = randf() < chance
	if not ai._opp_dodge_go or ai._clock < ai._opp_react_at or (busy and ai.difficulty < 2):
		return false
	var remain: float = foe.cast_release_at - foe.cast_elapsed if area \
			else foe.attack_duration * FighterAI.MELEE_HIT_PROGRESS - foe.attack_elapsed
	if remain < 0.0 or remain > FighterAI.DODGE_LEAD[ai.difficulty]:
		return false
	var d: Vector3 = (-ai._dir + ai._side * ai.strafe_dir * 0.7).normalized()
	if ai._cornered():
		d = (ai._side * ai.strafe_dir + ai._center_dir() * 0.6).normalized()
	else:
		var fwd_bias: float = AiPersona.f(ai.style, "dodge_forward_bias", 0.0) - (0.30 if AiPersona.is_low_hp_kite(ai) else 0.0)
		if fwd_bias > 0.2 and not area and ai._dist_flat > 2.0 and not AiDomain.holding_enemy_edge(ai):
			var cut: Vector3 = (ai._dir * fwd_bias + ai._side * ai.strafe_dir * 0.92).normalized()
			if ai._dash_path_clear(cut):
				d = cut
		elif fwd_bias < -0.2:
			d = (-ai._dir * 1.15 + ai._side * ai.strafe_dir * 0.55).normalized()
		elif absf(fwd_bias) < 0.1 and ai.style == CombatIds.CHAR_CLAUDE:
			d = (-ai._dir * 0.35 + ai._side * ai.strafe_dir * 0.95).normalized()
	if not _evade(ai, d, remain, area or step >= 3):
		return false
	ai._opp_dodge_go = false
	return true

## 选择闪避方向：优先垂直于弹道、远离弹道线；贴墙不往墙外闪，安全前提下按角色人格微调前切或后拉
static func pick_dodge_dir(ai: FighterAI, lat: Vector3) -> Vector3:
	var d: Vector3 = lat
	if d.length_squared() < 0.04:
		d = ai._side * ai.strafe_dir
	var outward: Vector3 = -ai._center_dir()
	if ai._cornered() and d.dot(outward) > 0.15:
		d = ai._side * (1.0 if ai._side.dot(outward) < 0.0 else -1.0)
	if d.dot(ai._dir) > 0.6:
		d = ai._side * (1.0 if d.dot(ai._side) >= 0.0 else -1.0)
	if not ai._cornered() and not AiDomain.holding_enemy_edge(ai):
		var fwd_bias: float = AiPersona.f(ai.style, "dodge_forward_bias", 0.0) - (0.28 if AiPersona.is_low_hp_kite(ai) else 0.0)
		if fwd_bias > 0.2 and ai._dist_flat > 3.2:
			var cut: Vector3 = (d.normalized() + ai._dir * 0.28).normalized()
			if ai._dash_path_clear(cut):
				d = cut
		elif fwd_bias < -0.2:
			d = (d.normalized() - ai._dir * 0.28).normalized()
	return d.normalized() if d.length_squared() > 0.01 else ai._side * ai.strafe_dir
