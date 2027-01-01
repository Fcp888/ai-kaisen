extends RefCounted
## 按优先级选择反击、领域、道具和角色招式。视线、消耗与实际出手由 FighterAI 处理。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiPersona = preload("res://scripts/ai/AiPersonaProfiles.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const COOLING_CORE: String = "cooling_core"

## 困难及以上：第三拳命中（对手重度硬直）后直接取消成技能；炼狱及以上允许截断第 4 拳直接取消
static func special_cancel(ai: FighterAI) -> bool:
	if ai.fighter.attack_step != 3 or (ai.combo_left > 0 and ai.difficulty < 3) or ai._dist > 4.6:
		return false
	match ai.style:
		CombatIds.CHAR_CLAUDE:
			if ai._can_cast(CombatIds.SLOT_R) and claude_r_in_reach(ai):
				return ai._cast(CombatIds.SLOT_R)
		CombatIds.CHAR_WHALE, CombatIds.CHAR_GEMINI:
			if ai._can_cast(CombatIds.SLOT_Q):
				return ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		CombatIds.CHAR_CHATGPT:
			# 白龙娘 Q 为高伤追踪龙弹优先收尾；Q 冷却时可用龙翼突进 E 追击落点
			if ai._can_cast(CombatIds.SLOT_Q):
				return ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
			if ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat >= 2.2 and ai._dist_flat <= 9.0:
				return ai._cast(CombatIds.SLOT_E, ai._aim_flat())
	return false

## 宗师及以上：对手闪避 invuln_timer <= 0.14 时，预判其闪避落点甩 Q/E 抓落地
static func try_punish_dodge_end(ai: FighterAI) -> bool:
	if ai.difficulty < FighterAI.DIFF_MASTER or ai._op == null or not is_instance_valid(ai._op):
		return false
	if ai._op.state_name != FighterAI.STATE_DODGE or ai._op.invuln_timer > 0.14:
		return false
	var my_st: String = ai.fighter.state_name
	if ai.fighter.hitstun_timer > 0.0 or ai.fighter.silence_timer > 0.0 or my_st == FighterAI.STATE_DODGE or my_st == FighterAI.STATE_CAST:
		return false
	if my_st == FighterAI.STATE_ATTACK and not ai.fighter.attack_hit_done:
		return false
	if ai._dist_flat < 0.8 or ai._dist_flat > 23.0:
		return false

	# 闪避剩余位移的平均速度约为当前速度的 0.75 倍，预估落点比瞄当前位置更能抓住收招
	var remain: float = clampf(minf(ai._op.state_timer, ai._op.invuln_timer), 0.0, 0.32)
	var flat_vel: Vector3 = Vector3(ai._op.velocity.x, 0.0, ai._op.velocity.z)
	var landing: Vector3 = ai._op.global_position + flat_vel * remain * 0.75 + Vector3(0.0, 1.0, 0.0)
	var from: Vector3 = ai.fighter.global_position + Vector3(0.0, 1.1, 0.0)

	var order: Array[String] = AiPersona.punish_order(ai.style, ai._dist_flat >= 6.0)
	for slot: String in order:
		if slot == CombatIds.SLOT_E:
			if ai._mobility_e or not ai._can_cast(CombatIds.SLOT_E):
				continue
			if ai._dist_flat < ai._e_range.x or ai._dist_flat > ai._e_range.y:
				continue
		elif not ai._can_cast(CombatIds.SLOT_Q):
			continue
		if ai._cast(slot, (landing - from).normalized()):
			return true
	return false

## 残血斩杀：贴身连段 + 技能全速压制，不捡球绕路、不后撤
static func think_execute(ai: FighterAI) -> void:
	if ai.fighter.silence_timer > 0.0:
		if ai._dist_flat < 3.9:
			ai._start_combo(mini(FighterAI.COMBO_MAX[ai.difficulty], ai._combo_cap))
		return
	var melee_d: float = 3.7 if AiPersona.b(ai.style, "execute_rush_melee", true) and not AiPersona.is_low_hp_kite(ai) else 2.6
	if ai._dist_flat < melee_d and absf(ai._op.global_position.y - ai.fighter.global_position.y) < 1.8:
		ai._start_combo(mini(FighterAI.COMBO_MAX[ai.difficulty], ai._combo_cap))
		return
	if not ai._mobility_e and ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat >= ai._e_range.x and ai._dist_flat <= ai._e_range.y:
		if ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed)):
			return
	if ai._can_cast(CombatIds.SLOT_Q) and ai._dist_flat < 22.0:
		if ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
			return
	if ai._dist_flat < 4.5:
		ai._start_combo(mini(FighterAI.COMBO_MAX[ai.difficulty], ai._combo_cap))

static func launched(foe: FighterController) -> bool:
	return foe.last_hit_kind == Feel.HIT_KIND_LAUNCH and foe.hitstun_timer > 0.0 and not foe.is_on_floor()

## 只追已经出现的浮空、硬直或收招。沿用角色自身弹速、E 距离与控制器的连段/跳跃配额。
static func try_follow_up(ai: FighterAI) -> bool:
	var foe: FighterController = ai._op
	if ai.difficulty < 2 or foe.invuln_timer > 0.0 or ai._dist > 22.0:
		return false
	var delay: float = FighterAI.REACTION[ai.difficulty]
	var stunned: bool = foe.hitstun_timer > 0.0 and foe.hitstun_duration - foe.hitstun_timer >= delay
	var recovery: bool = (foe.state_name == FighterAI.STATE_ATTACK and foe.attack_hit_done \
			and foe.attack_elapsed >= foe.attack_duration * FighterAI.MELEE_HIT_PROGRESS + delay) \
			or (foe.state_name == FighterAI.STATE_CAST and foe.cast_fired and foe.cast_elapsed >= foe.cast_release_at + delay)
	if not stunned and not recovery:
		return false
	var airborne: bool = launched(foe)
	var rise: float = foe.global_position.y - ai.fighter.global_position.y
	if airborne and rise > 1.1 and rise < 3.6 and ai._dist_flat < 3.1 and foe.hitstun_timer > 0.16 \
			and ai.fighter.is_on_floor() and ai._has_attack_lane(true) and ai._request_jump():
		ai.think_timer = 0.07
		return true
	if ai._dist <= ai._next_reach() + FighterAI.ENGAGE_MARGIN and absf(rise) <= 1.8:
		if ai.combo_left <= 0:
			ai._start_combo(mini(2, ai._combo_cap))
		return ai.combo_left > 0
	if ai.fighter.silence_timer > 0.0:
		return false
	if (airborne or ai.difficulty >= 3) and ai._can_cast(CombatIds.SLOT_Q) \
			and ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
		return true
	return not ai._mobility_e and ai._dist_flat >= ai._e_range.x and ai._dist_flat <= ai._e_range.y \
			and ai._can_cast(CombatIds.SLOT_E) and ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed))

## 复用选敌时的拆火判断。乱斗只抓已向第三人出招的空当，不为抢人头冲进夹击。
static func _try_intervene(ai: FighterAI) -> bool:
	var peel: bool = ai._peeling and GameState.match_format == GameState.MatchFormat.TEAM_2V2
	if not peel and GameState.match_format != GameState.MatchFormat.FFA_4P:
		return false
	var foe: FighterController = ai._op
	if foe.invuln_timer > 0.08 or foe.hitstun_timer > 0.0 or ai._dist > 18.0:
		return false
	var delay: float = FighterAI.REACTION[ai.difficulty]
	var committed: bool = (foe.state_name == FighterAI.STATE_ATTACK and foe.attack_elapsed >= delay) \
			or (foe.state_name == FighterAI.STATE_CAST and foe.cast_elapsed >= delay)
	if not committed:
		return false
	if not peel and (not is_instance_valid(foe.opponent) or not ai._valid_enemy(foe.opponent)):
		return false
	# 救援先找即时击退或封技。乱斗贴身只打一拳，保留下一次脱围的机会。
	if peel and ai.style == CombatIds.CHAR_CLAUDE and claude_r_in_reach(ai) and ai._can_cast(CombatIds.SLOT_R):
		if ai._cast(CombatIds.SLOT_R):
			return true
	if ai._dist <= ai._next_reach() + FighterAI.ENGAGE_MARGIN and absf(foe.global_position.y - ai.fighter.global_position.y) <= 1.8:
		if ai.combo_left <= 0:
			ai._start_combo(mini(2, ai._combo_cap) if peel else 1)
		return ai.combo_left > 0
	if ai.fighter.silence_timer > 0.0:
		return false
	if peel and (ai.style == CombatIds.CHAR_WHALE or ai.style == CombatIds.CHAR_CLAUDE) \
			and ai._dist_flat >= ai._e_range.x and ai._dist_flat <= ai._e_range.y and ai._can_cast(CombatIds.SLOT_E):
		return ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed))
	# 远处的第三方交战只用有机会赶上的快弹，不交位移。
	if not peel and ai._dist > ai._q_speed * 0.50:
		return false
	return ai._can_cast(CombatIds.SLOT_Q) and ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))

## 可原地够到的敌人仍能打。隔着敌方圈线时，圈外人守边，封闭结界内的囚禁者不追圈外人。
static func separated_by_domain(ai: FighterAI) -> bool:
	if ai._tick_no_domain or ai.difficulty < 2 or ai._dist <= ai._next_reach() + FighterAI.ENGAGE_MARGIN:
		return false
	var trapped: bool = ai._enemy_closed_barrier_active()
	if not trapped and not AiDomain.holding_enemy_edge(ai):
		return false
	var offset: Vector3 = ai._op.global_position - ai._domain_center_world()
	var radius: float = ai._enemy_domain_radius()
	var inside: bool = offset.x * offset.x + offset.z * offset.z <= radius * radius
	return inside != trapped

static func decide(ai: FighterAI) -> void:
	# 新手和标准只在原有思考节奏中响应领域。困难以上已在续段和闪避前检查过。
	if ai.difficulty < 2 and AiDomain.try_counter(ai):
		return
	var clashing: bool = ai.difficulty >= 2 and ai._clash_active()
	if not clashing and try_ultimate(ai):
		return
	if not ai._breakaway.is_zero_approx() and not clashing:
		# 被夹击时给脱围留出移动时间，仅在拉开后抓硬直点射。
		if ai._dist_flat > 5.0 and ai._opponent_locked() and ai._can_cast(CombatIds.SLOT_Q):
			ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		return
	if ai.difficulty >= 2 and not clashing and _try_intervene(ai):
		return
	if not clashing and ai._dist <= 22.0 and separated_by_domain(ai):
		if ai._can_cast(CombatIds.SLOT_Q):
			ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
			return
		if not ai._mobility_e and ai._dist_flat >= ai._e_range.x and ai._dist_flat <= ai._e_range.y and ai._can_cast(CombatIds.SLOT_E):
			ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed))
			return
	if AiDomain.approaching_cast(ai) and not ai._giant_far_engage():
		return
	if try_follow_up(ai):
		return
	var exec_hp: float = AiPersona.f(ai.style, "execute_hp_ratio", 0.28)
	if (ai._opponent_execute() or (ai.difficulty >= FighterAI.DIFF_MASTER and ai._breakaway.is_zero_approx() and ai._op.max_hp > 0.0 and ai._op.hp < ai._op.max_hp * exec_hp)) and not ai._giant_far_engage():
		think_execute(ai)
		return
	if try_detonate_cooling_core(ai):
		return
	if ai.fighter.silence_timer > 0.0:
		think_silenced(ai)
		return
	if not clashing and ai._giant_far_engage():
		think_giant_far(ai)
		return
	# 每次常规决策只额外尝试一次对空，未出手则沿用角色策略。
	if (not clashing and ai.difficulty >= FighterAI.DIFF_MASTER and ai._dist_flat >= 7.0 and ai._dist_flat <= 18.0
			and ai._op.global_position.y - ai.fighter.global_position.y > 2.8 and not ai._op.is_on_floor()
			and ai._can_cast(CombatIds.SLOT_Q) and randf() < 0.20):
		if ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
			return
	match ai.style:
		CombatIds.CHAR_WHALE:
			think_whale(ai)
		CombatIds.CHAR_CLAUDE:
			think_claude(ai)
		CombatIds.CHAR_CHATGPT:
			think_chatgpt(ai)
		CombatIds.CHAR_GEMINI:
			think_gemini(ai)
		_:
			think_melee_and_space(ai)

## v0.8：对手贴近存活散热核心且自身在安全距离外时，用 Q 瞄准核心中心引爆
static func try_detonate_cooling_core(ai: FighterAI) -> bool:
	if ai.difficulty < 1 or ai._op == null or not is_instance_valid(ai._op) or not ai._can_cast(CombatIds.SLOT_Q):
		return false
	var arena: Node = ai.fighter.arena_ref
	var builder: ArenaBuilder = arena.get("arena_builder") as ArenaBuilder if is_instance_valid(arena) else null
	if not is_instance_valid(builder):
		return false
	for d: StageProps.DestructibleProp in builder.destructibles:
		if not is_instance_valid(d) or d.is_queued_for_deletion() or not d.is_inside_tree() \
				or d.prop_kind != COOLING_CORE or d.is_broken:
			continue
		var cp: Vector3 = d.global_position
		if not cp.is_finite() or cp.distance_squared_to(ai._op.global_position) >= 6.5 * 6.5 \
				or cp.distance_squared_to(ai.fighter.global_position) <= 7.4 * 7.4:
			continue
		# 爆炸有友伤。沿用 ArenaMain 的 3D 爆炸半径，队友在范围内不主动引爆。
		var ally_at_risk: bool = false
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2 and arena.has_method("get_fighters"):
			var roster: Array = arena.fighters if arena is ArenaMain else arena.get_fighters()
			for candidate: Variant in roster:
				if not is_instance_valid(candidate):
					continue
				var ally: FighterController = candidate as FighterController
				if ai._live_other(ally) and GameState.are_allies(ally.team_id, ai.fighter.team_id, GameState.match_format) \
						and cp.distance_squared_to(ally.global_position) <= 7.2 * 7.2:
					ally_at_risk = true
					break
		var aim: Vector3 = cp + Vector3.UP * 0.20 - ai.fighter.global_position
		if not ally_at_risk and ai._cast(CombatIds.SLOT_Q, aim.normalized(), d):
			return true
	return false

## v0.3：全员 F 均为【领域展开】（自身为中心），无需预判瞄准
static func try_ultimate(ai: FighterAI) -> bool:
	if not ai._can_cast(CombatIds.SLOT_F):
		ai._ult_wait = 0.0
		return false
	# 对手已开领域时，F 一律交给「阵法对顶」掷骰裁决，不在这里抢开
	if ai._opponent_domain_active():
		ai._ult_wait = 0.0
		return false
	if ai._expect_domain():
		return false
	var locked: bool = ai._opponent_locked() or ai._opponent_recovering()
	var low_op: bool = ai._op.max_hp > 0.0 and ai._op.hp < ai._op.max_hp * 0.45
	var wait_cap: float = minf(FighterAI.ULT_PATIENCE[ai.difficulty], AiPersona.f(ai.style, "domain_max_wait", 1.0)) if ai.difficulty >= 2 else FighterAI.ULT_PATIENCE[ai.difficulty]
	var ready_win: bool = (locked or ai._can_cast(CombatIds.SLOT_E) or ai._can_cast(CombatIds.SLOT_R)) if ai.style == CombatIds.CHAR_GEMINI else (locked or low_op or not AiPersona.b(ai.style, "domain_wait_lock", false))
	if (ai.difficulty >= 2 and ready_win) or (ai.difficulty < 2 and (locked or ai.style == CombatIds.CHAR_CHATGPT)) or ai._ult_wait >= wait_cap:
		ai._ult_wait = 0.0
		return ai._cast(CombatIds.SLOT_F)
	ai._ult_wait += FighterAI.THINK_INTERVAL[ai.difficulty]
	return false

## 被封禁：只能靠体术周旋
static func think_silenced(ai: FighterAI) -> void:
	if ai._dist_flat < 3.6 and randf() < 0.6:
		ai._start_combo(randi_range(1, 2))
		return
	if ai._dist_flat < 5.0 and ai.difficulty >= 1 and randf() < 0.45:
		ai._start_backslide()

## 小鲸鲸：深海控场风筝手 —— 优先 R 漩涡接 Q/E 连招，对手贴脸果断反推拉距
static func think_whale(ai: FighterAI) -> void:
	var rate: float = FighterAI.SKILL_RATE[ai.difficulty]
	# 1) R 深海漩涡起手（手握 Q/E 时优先控场拉扯接连招）
	if ai._can_cast(CombatIds.SLOT_R) and ai._dist_flat > 4.8 and ai._dist_flat < 18.5:
		var pr: float = (0.85 if ai._can_cast(CombatIds.SLOT_Q) or ai._opponent_locked() else 0.58) * rate
		if randf() < pr and ai._cast(CombatIds.SLOT_R):
			return
	# 2) E 巨鲸冲击抓硬直/中距压制
	if ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat > ai._e_range.x and ai._dist_flat < ai._e_range.y:
		var p: float = (0.92 if ai._opponent_locked() or ai._opponent_recovering() else 0.48) * rate
		if randf() < p and ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed)):
			return
	# 3) 中远距思维水弹风筝
	if ai._can_cast(CombatIds.SLOT_Q) and ai._dist_flat > 4.0 and ai._dist_flat < 24.0 and randf() < 0.84 * rate:
		ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		return
	# 4) 被贴脸：优先水弹反推 / 果断后滑拉开，减少硬拼体术
	if ai._dist_flat < 3.5:
		if ai._can_cast(CombatIds.SLOT_Q) and randf() < 0.72 * rate and ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
			return
		if not ai._cornered() and not ai._enemy_closed_barrier_active() and randf() < 0.68:
			ai._start_backslide()
			return
		if randf() < 0.55:
			ai._start_combo(randi_range(1, 2))

## R 在 0.20s 前摇后按三维球判定。先排除高台隔层、无敌和正被击退出圈的目标。
static func claude_r_in_reach(ai: FighterAI) -> bool:
	const RELEASE: float = 0.20
	var radius: float = float(ai._tactics.get("r_radius", 0.0))
	if ai._op.invuln_timer > RELEASE or ai._dist >= radius - 0.7:
		return false
	var predicted: Vector3 = ai._op.global_position + ai._op.velocity * RELEASE
	return ai.fighter.global_position.distance_squared_to(predicted) < radius * radius

static func think_claude(ai: FighterAI) -> void:
	var rate: float = FighterAI.SKILL_RATE[ai.difficulty]
	# 沉默只取最长剩余时间。已有充足控制时先用短 CD 的 Q 施压，R 留给下一次近身。
	if ai.difficulty >= 1 and ai._op.silence_timer > 0.35 and ai._op.invuln_timer <= 0.18 \
			and ai._dist > FighterAI.REACH_LIGHT and ai._dist < 22.0 and ai._can_cast(CombatIds.SLOT_Q) and randf() < rate:
		if ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
			return
	# 1) E 封禁制裁（4m~16m）：专盯敌方起手/施法/收招破招封技，平时冷静留招
	if ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat > ai._e_range.x \
			and ai._dist_flat < ai._e_range.y and ai._op.invuln_timer <= 0.22:
		var windup: bool = ai._op.state_name == FighterAI.STATE_CAST or ai._op.state_name == FighterAI.STATE_ATTACK
		var p: float = (0.96 if windup or ai._opponent_recovering() or ai._opponent_locked() else 0.30) * rate
		if randf() < p and ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed)):
			return
	# 2) 对手贴脸 / 硬直时接「拒绝请求」震开（判定半径 9.5m）
	if ai._can_cast(CombatIds.SLOT_R) and claude_r_in_reach(ai):
		var closing: float = -ai._op.velocity.dot(ai._dir)
		var danger: bool = ai._op.state_name == FighterAI.STATE_ATTACK or closing > 3.5
		var p2: float = (0.9 if ai._op.hitstun_timer > 0.05 or danger else 0.38) * rate
		if randf() < p2 and ai._cast(CombatIds.SLOT_R):
			return
	# 3) 中远距书页刃
	if ai._can_cast(CombatIds.SLOT_Q) and ai._dist_flat > 3.8 and ai._dist_flat < 22.0 and randf() < 0.62 * rate:
		ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		return
	# 4) 抓对手收招硬直 → 体术惩罚
	if ai._dist_flat < 4.0 and ai._opponent_recovering():
		ai._start_combo(3)

## 白龙娘：游击压制 —— 多模态环起手 → 龙翼突进贴身 → 4 连击（保持原有逻辑）
static func think_chatgpt(ai: FighterAI) -> void:
	var rate: float = FighterAI.SKILL_RATE[ai.difficulty]
	# E 为约 5.5m 的无敌位移。跨层时优先跑酷，不消耗突进。
	var locked: bool = ai._opponent_locked()
	var escape_speed: float = maxf(0.0, ai._op.velocity.dot(ai._dir))
	var reach: float = ai._e_range.y - minf(1.6, escape_speed * 0.32)
	var can_surge: bool = ai._dist_flat >= ai._e_range.x and ai._dist_flat <= reach and ai._op.invuln_timer <= 0.08 \
			and absf(ai._op.global_position.y - ai.fighter.global_position.y) < 1.8 and ai._can_cast(CombatIds.SLOT_E)
	if can_surge and locked and randf() < 0.92 * rate:
		if ai._cast(CombatIds.SLOT_E, ai._aim_flat()):
			return
	# R 持续 5 秒，提前布环，贴身时优先连击。
	if ai._can_cast(CombatIds.SLOT_R) and ai.fighter.orbit_timer <= 0.0 \
			and ai._dist_flat >= 3.6 and ai._dist_flat < 20.0 and randf() < 0.92 * rate:
		if ai._cast(CombatIds.SLOT_R):
			return
	if can_surge and not locked and randf() < 0.92 * rate:
		if ai._cast(CombatIds.SLOT_E, ai._aim_flat()):
			return
	# 3) 贴身追击
	if ai._dist_flat < 3.9 and randf() < 0.90:
		ai._start_combo(4 if ai.difficulty >= 1 else randi_range(2, 3))
		return
	# 4) 中远距追踪弹
	if ai._can_cast(CombatIds.SLOT_Q) and ai._dist_flat >= 3.2 and ai._dist_flat < 22.0 and randf() < 0.72 * rate:
		ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		return
	think_melee_and_space(ai)

## Gemini v0.3：Q 紫星五连射 + E 超新星群中距爆发 + R 四角星雨封走位
static func think_gemini(ai: FighterAI) -> void:
	var rate: float = FighterAI.SKILL_RATE[ai.difficulty]
	# 超大开放场：用追踪弹覆盖重新接敌的 13~20m，给高位展开的 E 留出收束距离。
	var arena: Node = ai.fighter.arena_ref
	var active: bool = is_instance_valid(arena) and arena.has_method("is_domain_active") and arena.is_domain_active()
	var closed: bool = AiDomain.active_closed(ai.fighter) if active else AiDomain.own_closed(ai)
	var giant_open: bool = GameState.is_giant_radius(ai._arena_radius()) and not closed
	var e_min: float = 7.0 if giant_open else ai._e_range.x
	var e_max: float = 20.0 if giant_open else ai._e_range.y
	if ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat > e_min and ai._dist_flat < e_max:
		var p: float = (0.88 if ai._opponent_locked() else 0.5) * rate
		if randf() < p and ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed)):
			return
	# 2) 紫星连射：越近扇形越集中，命中越多
	var q_max: float = 18.5 if giant_open else 13.0
	if ai._can_cast(CombatIds.SLOT_Q) and ai._dist_flat > 1.4 and ai._dist_flat < q_max and randf() < 0.82 * rate:
		ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed))
		return
	# 3) 四角星雨：占领高台俯射或对手被控时极高意愿倾泻星雨
	var high_adv: bool = ai.fighter.global_position.y - ai._op.global_position.y > 1.2
	if ai._can_cast(CombatIds.SLOT_R) and ai._dist_flat > 3.6 and randf() < (0.90 if high_adv or ai._opponent_locked() else 0.52) * rate:
		ai._cast(CombatIds.SLOT_R)
		return
	# 4) 贴身短连段（低血时改为灵动后滑拉开反打）
	if ai._dist_flat < 3.4:
		if AiPersona.is_low_hp_kite(ai) and not ai._cornered() and not ai._enemy_closed_barrier_active():
			ai._start_backslide()
			return
		if randf() < 0.75:
			ai._start_combo(randi_range(2, 3))
			return
	think_melee_and_space(ai)

## 超大场追击时穿插预判 Q，优先用位移拉近距离。
static func think_giant_far(ai: FighterAI) -> void:
	ai.pause_timer = 0.0
	if ai._dist_flat > 8.0:
		ai.combo_left = 0
	if ai.move_mode != FighterAI.MOVE_SLIDE:
		ai.move_mode = FighterAI.MOVE_APPROACH
	var rate: float = FighterAI.SKILL_RATE[ai.difficulty]
	if ai._mobility_e and ai.difficulty >= 1 and ai._can_cast(CombatIds.SLOT_E) and randf() < 0.75 * rate and ai._cast(CombatIds.SLOT_E, ai._aim_flat()):
		return
	var locked: bool = ai._opponent_locked()
	if locked and ai.difficulty >= 1 and not ai._mobility_e and ai._can_cast(CombatIds.SLOT_E) and ai._dist_flat <= ai._e_range.y * 1.15:
		if ai._cast(CombatIds.SLOT_E, ai._aim_at_opponent(ai._e_speed)):
			return
	if ai._dist_flat <= 48.0 and ai._clock >= ai._giant_q_at and ai._can_cast(CombatIds.SLOT_Q) and randf() < (0.75 if locked else 0.22) * rate:
		if ai._cast(CombatIds.SLOT_Q, ai._aim_at_opponent(ai._q_speed)):
			ai._giant_q_at = ai._clock + 2.8

## 通用：近身起体术连段，否则交给距离带走位
static func think_melee_and_space(ai: FighterAI) -> void:
	# 身处敌方「算力碾压」开放领域（仍在圈内受 debuff）：避免近战连段，交给走位拉距离等待领域结束；封闭结界逃不掉则反打。
	if ai._enemy_domain_id() == CombatIds.CHAR_CHATGPT and not ai._enemy_closed_barrier_active():
		return
	if ai._dist_flat < FighterAI.REACH_LIGHT + FighterAI.ENGAGE_MARGIN + 0.5 \
			and absf(ai._op.global_position.y - ai.fighter.global_position.y) < 1.8:
		var p: float = float(ai._tactics.get("melee_drive", 0.6)) * (0.75 if ai.difficulty == 0 else 1.0)
		# 对顶期间（clash）地狱难度抢攻压制，近身意愿拉满
		if ai._clash_active() and ai.difficulty >= 2:
			p = 1.0
		if ai.fighter.hp < ai.fighter.max_hp * 0.3:
			p += 0.15
		if randf() < p:
			var hi: int = mini(FighterAI.COMBO_MAX[ai.difficulty], ai._combo_cap)
			var lo: int = mini(FighterAI.COMBO_MIN[ai.difficulty], hi)
			ai._start_combo(randi_range(lo, hi))
			return
	# 简单难度偶尔发呆，给新手留破绽
	if ai.difficulty == 0 and randf() < 0.20:
		ai.pause_timer = randf_range(0.45, 0.9)
