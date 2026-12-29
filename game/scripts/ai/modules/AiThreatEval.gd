extends RefCounted
## 记录每颗弹体的首次察觉时间，按预计命中时间和出拳阶段选择闪避。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")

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
		var id: int = proj.get_instance_id()
		seen_now[id] = true
		var big: bool = proj.proj_type in FighterAI.BIG_TYPES
		if not ai._threat_seen.has(id):
			# 每颗弹体只掷一次骰子：是否注意到它（避免旧版每帧掷骰导致「必定闪避」）
			var p: float = FighterAI.NOTICE_BIG[ai.difficulty] if big else FighterAI.NOTICE_SMALL[ai.difficulty]
			ai._threat_seen[id] = [randf() < p, ai._clock]
		if tti < ai._threat_tti:
			ai._threat_tti = tti
			ai._threat_id = id
			ai._threat_big = big
			ai._threat_lat = lat.normalized() if lat.length() > 0.25 else Vector3.ZERO
	for k in ai._threat_seen.keys():
		if not seen_now.has(k):
			ai._threat_seen.erase(k)

static func try_evade(ai: FighterAI, busy: bool) -> bool:
	if ai._dodge_lock > 0.0 or ai.fighter.hitstun_timer > 0.0 or ai.fighter.state_name == FighterAI.STATE_DODGE:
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
			if ai.fighter.try_dodge(pick_dodge_dir(ai, ai._threat_lat)):
				ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
				rec[0] = false
				ai._counter_window = 0.45 if ai.difficulty >= 2 else 0.0
				return true

	# B. 对手体术威胁：看准第 3/4 段收招前摇再闪
	if ai._op.state_name == FighterAI.STATE_ATTACK and not ai._op.attack_hit_done and ai._dist < FighterAI.REACH_HEAVY + 0.8 \
			and not ai._query_shot_sight(true).blocked:
		if ai._op.attack_step != ai._opp_step_seen:
			ai._opp_step_seen = ai._op.attack_step
			var p: float = FighterAI.CANCEL_DODGE[ai.difficulty]
			if ai._op.attack_step < 3:
				p *= 0.5
			if ai._mirroring_player() and ai._finisher > 0:
				if ai._op.attack_step == ai._finisher:
					p = 0.99
				elif ai._op.attack_step < ai._finisher:
					p *= 0.35 # 留闪避给惯用收尾，沿用原有反击窗口
			ai._opp_dodge_go = randf() < p
		if ai._opp_dodge_go and ((not busy) or ai.difficulty >= 2):
			var remain: float = ai._op.state_timer - FighterAI.MELEE_HIT_AT
			if remain <= FighterAI.DODGE_LEAD[ai.difficulty]:
				var d: Vector3 = (-ai._dir + ai._side * ai.strafe_dir * 0.7).normalized()
				if ai._cornered():
					d = (ai._side * ai.strafe_dir + ai._center_dir() * 0.6).normalized()
				if ai.fighter.try_dodge(d):
					ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
					ai._opp_dodge_go = false
					ai._counter_window = 0.45 if ai.difficulty >= 2 else 0.0
					return true
	else:
		ai._opp_step_seen = -1
	return false

## 选择闪避方向：优先垂直于弹道、远离弹道线；贴墙不往墙外闪，也不闪进对手怀里
static func pick_dodge_dir(ai: FighterAI, lat: Vector3) -> Vector3:
	var d: Vector3 = lat
	if d.length_squared() < 0.04:
		d = ai._side * ai.strafe_dir
	var outward: Vector3 = -ai._center_dir()
	if ai._cornered() and d.dot(outward) > 0.15:
		d = ai._side * (1.0 if ai._side.dot(outward) < 0.0 else -1.0)
	if d.dot(ai._dir) > 0.6:
		d = ai._side * (1.0 if d.dot(ai._side) >= 0.0 else -1.0)
	return d.normalized() if d.length_squared() > 0.01 else ai._side * ai.strafe_dir
