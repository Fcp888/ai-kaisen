extends RefCounted
## AI 主循环调度、状态复位、训练木桩、几何/计时更新与领域撤离。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiParkour = preload("res://scripts/ai/modules/AiParkour.gd")
const AiPersona = preload("res://scripts/ai/AiPersonaProfiles.gd")
const NO_HINT: Dictionary = {}

# 换目标只作废与旧敌人相关的意图。保留本局时间、闪避锁、领域掷骰和在途弹体感知。
static func clear_target_intent(ai: FighterAI) -> void:
	ai._clear_opening_counter()
	ai.think_timer = 0.0
	ai.pause_timer = 0.0
	ai.slide_timer = 0.0
	ai.move_mode = FighterAI.MOVE_APPROACH
	ai.combo_left = 0
	ai.combo_gap = 0.0
	ai.combo_timeout = 0.0
	ai._after_combo_timer = 0.0
	ai._close_time = 0.0
	ai._combo_seen = ai.fighter.combo_count if is_instance_valid(ai.fighter) else 0
	ai._combo_landed = false
	ai._opp_step_seen = -1
	ai._opp_dodge_go = false
	ai._opp_react_at = 0.0
	ai._ult_wait = 0.0
	ai._counter_window = 0.0
	ai._escape_pad = null
	ai._pursuit_until = 0.0
	ai._pickup_target = null
	ai._pickup_scan_at = 0.0
	ai._standard_scan_at = 0.0
	ai._stuck_timer = 0.0
	ai._want_moving = false
	ai._obstacle_strafe_timer = 0.0
	ai._sight_cache_frame = -1
	ai._sight_target_id = 0
	ai._sight_excludes.clear()
	ai._sight_cache.clear()

static func reset_timers(ai: FighterAI) -> void:
	if is_instance_valid(ai.fighter) and ai.fighter.is_ai:
		ai.fighter.wish_dir = Vector3.ZERO
	ai._round_running = false
	clear_target_intent(ai)
	ai._target_scan_at = 0.0
	ai._no_enemy_retry = 0.0
	ai.think_timer = randf_range(0.0, FighterAI.THINK_INTERVAL[ai.difficulty] * 2.0) if ai.difficulty >= 3 else randf_range(0.15, 0.35)
	ai.strafe_dir = 1.0 if randf() < 0.5 else -1.0
	ai.strafe_timer = maxf(0.45, randf_range(0.9, 1.8) * AiPersona.f(ai.style, "strafe_interval_mul", 1.0))
	ai.scan_timer = 0.0
	ai._threat_id = 0
	ai._threat_tti = 99.0
	ai._threat_lat = Vector3.ZERO
	ai._threat_big = false
	ai._threat_seen.clear()
	ai._dodge_lock = 0.0
	ai._dodge_jump_after = -1.0
	ai._peeling = false
	ai._breakaway = Vector3.ZERO
	ai._was_stunned = false
	ai._clock = 0.0
	ai._domain_dodge_at = 0.0
	ai._pad_ready_at = 0.0
	ai._pad_until = 0.0
	ai._evac_dodge_at = 0.0
	ai._giant_dash_at = 0.0
	ai._giant_q_at = 0.0
	ai._jump_at = 0.0
	ai._stuck_pos = Vector3.ZERO
	ai._obstacle_strafe_side = 1.0
	ai._domain_kite_timer = 0.0
	ai._domain_roll_done = false
	ai._domain_roll_pass = false
	ai._op = null

static func _busy(state: String) -> bool:
	return state == FighterAI.STATE_DODGE or state == FighterAI.STATE_ATTACK or state == FighterAI.STATE_CAST

## 正式场景的发射器统一登记 _arena_proj。无弹时省掉 get_children、临时字典和 keys 数组。
static func _scan_projectiles(ai: FighterAI) -> void:
	ai.scan_timer = FighterAI.SCAN_INTERVAL
	var arena: Node = ai.fighter.arena_ref
	if arena is ArenaMain and arena.is_inside_tree():
		var tree: SceneTree = arena.get_tree()
		if not tree.has_group(&"_arena_proj") and not tree.has_group(&"projectiles"):
			ai._threat_id = 0
			ai._threat_tti = 99.0
			ai._threat_lat = Vector3.ZERO
			ai._threat_big = false
			if not ai._threat_seen.is_empty():
				ai._threat_seen.clear()
			return
	ai._scan_threats()

## 原锁定也可能突然转火队友。只清理与救援、脱围冲突的移动和收招意图，保留闪避锁及反应时间。
static func _prioritize_pressure(ai: FighterAI) -> void:
	ai._after_combo_timer = 0.0
	ai._close_time = 0.0
	ai.slide_timer = 0.0
	ai.pause_timer = 0.0
	ai._pickup_target = null
	if ai._peeling:
		ai._escape_pad = null
		ai.move_mode = FighterAI.MOVE_APPROACH
	else:
		ai._pursuit_until = 0.0
		ai._obstacle_strafe_timer = 0.0
		ai.move_mode = FighterAI.MOVE_RETREAT

static func tick_decision(ai: FighterAI, delta: float) -> void:
	var op: FighterController = ai.fighter.opponent
	var st: String = ai.fighter.state_name
	var busy: bool = _busy(st)
	var rescore: bool = not busy and ai.fighter.hitstun_timer <= 0.0 and GameState.match_format != GameState.MatchFormat.DUEL_1V1 \
			and (ai._clock >= ai._target_scan_at or (ai._was_stunned and ai.difficulty >= 3))
	# 已锁定目标死亡、换队或离树立即重选。只有确认全场无敌人后才限频空扫描。
	if op == null and ai._no_enemy_retry > 0.0:
		ai._no_enemy_retry = maxf(0.0, ai._no_enemy_retry - delta)
	elif rescore or not is_instance_valid(op) or not ai._valid_enemy(op):
		op = ai._pick_best_enemy()
		ai.fighter.opponent = op
		var interval: float = 0.32 if ai._round_running and ai._dist_flat > 14.0 and not ai._peeling and ai._breakaway.is_zero_approx() else 0.22
		ai._target_scan_at = ai._clock + maxf(interval, FighterAI.THINK_INTERVAL[ai.difficulty])
		if op == null:
			if ai._round_running:
				ai.reset_timers()
			ai._no_enemy_retry = maxf(0.1, FighterAI.THINK_INTERVAL[ai.difficulty])
	if op == null:
		ai.fighter.wish_dir = Vector3.ZERO
		if st == FighterAI.STATE_IDLE or st == FighterAI.STATE_RUN or st == FighterAI.STATE_JUMP:
			ai.fighter.velocity.x = 0.0
			ai.fighter.velocity.z = 0.0
		return
	ai._no_enemy_retry = 0.0
	if ai._round_running and ai._op != op:
		ai._clear_target_intent()
		if ai.difficulty < 2:
			ai.think_timer = FighterAI.REACTION[ai.difficulty]

	var mode: int = -1
	if GameState.mode == GameState.GameMode.TRAINING and not ai.fighter.is_local_player:
		mode = GameState.training_dummy_mode
		var tier: int = GameState.ai_difficulty if mode == 2 else 0
		if ai.difficulty != tier:
			ai.difficulty = tier
	if mode != ai._dummy_mode:
		ai._dummy_mode = mode
		ai.reset_timers()
	ai._op = op
	if not ai._round_running and ai.difficulty == FighterAI.DIFF_MIRROR:
		# BO3 复用同一个 AI 节点。新回合只读取一次上一回合结算的档案。
		ai._load_local_profile()
		ai._load_mirror_habits(ai._opening_profile)
	ai._round_running = true
	if ai._opening_counter_timer > 0.0:
		ai._opening_counter_timer = maxf(0.0, ai._opening_counter_timer - delta)
	if mode == 0 or mode == 1:
		ai._clock += delta
		ai._update_geometry()
		ai._tick_dummy(delta, mode == 1)
		return

	if ai._peeling and (ai.difficulty < 2 or GameState.match_format != GameState.MatchFormat.TEAM_2V2):
		ai._peeling = false
	var escaping: bool = not ai._breakaway.is_zero_approx()
	if escaping and (ai.difficulty < 2 or GameState.match_format != GameState.MatchFormat.FFA_4P or ai._clash_active()):
		ai._breakaway = Vector3.ZERO
		escaping = false
	if rescore and (ai._peeling or escaping):
		_prioritize_pressure(ai)

	if ai.difficulty == FighterAI.DIFF_BOSS:
		ai._apply_boss_aura(minf(delta, 0.04))
	ai._update_geometry()
	ai._tick_timers(delta)

	# —— 1. 硬直中什么都做不了；恢复后决定拉开还是反击 ——
	if ai.fighter.hitstun_timer > 0.0:
		ai._was_stunned = true
		ai._pursuit_until = 0.0
		ai.fighter.wish_dir = Vector3.ZERO
		return

	# 跑酷攀岩 / 抓边翻越期间：把控制权交给 ParkourController，不打断攀爬、不抢写速度。
	if ai._parkour_busy():
		ai._was_stunned = false
		ai._tick_parkour_traversal()
		return

	var recovered: bool = ai._was_stunned
	if ai._was_stunned:
		ai._was_stunned = false
		if not escaping:
			ai._on_recovered_from_hit()

	if busy:
		ai.fighter.wish_dir = Vector3.ZERO
		ai._pursuit_until = 0.0

	if ai.difficulty >= 2 and (not ai._tick_no_domain or ai._domain_roll_done) and AiDomain.try_counter(ai):
		return
	# 跳取消会提前回收无敌。先刷新逼近中的第二发，再决定是否交跳。
	if ai.scan_timer <= 0.0:
		_scan_projectiles(ai)
	elif ai._threat_id != 0:
		ai._threat_tti = maxf(0.0, ai._threat_tti - delta)
	if ai._dodge_jump_after >= 0.0 and AiParkour.try_dodge_jump(ai):
		return
	ai._tick_stuck_and_jump(delta, busy)

	# —— 2. 体术命中确认（困难及以上：第三拳命中后取消成技能）——
	ai._combo_landed = ai.fighter.combo_count > ai._combo_seen
	ai._combo_seen = ai.fighter.combo_count
	if st == FighterAI.STATE_ATTACK and ai.difficulty >= 2 and ai._combo_landed and ai._special_cancel():
		ai.combo_left = 0
		ai._after_combo_timer = 0.0
		return

	# —— 3. 威胁感知与闪避（最高优先级）——
	if ai._try_evade(busy):
		return
	if not busy and not ai._tick_no_domain and ai.difficulty >= 2 and ai._try_domain_exit(delta):
		return

	if not busy and ai.difficulty >= 2:
		if st == FighterAI.STATE_JUMP and AiParkour.try_wall_return(ai, delta):
			return
		if not ai._peeling and ai._try_pad_escape(delta, recovered):
			return
		if AiParkour.approaching_wall(ai):
			ai.combo_left = 0
			ai._after_combo_timer = 0.0
			_move(ai, delta)
			return

	# —— 3.5 宗师及以上：抓对手闪避无敌尾帧，提前甩 Q/E 抓落地 ——
	if not escaping and ai.difficulty >= FighterAI.DIFF_MASTER and ai._try_punish_dodge_end():
		return
	if ai.difficulty >= 3 and st == FighterAI.STATE_JUMP and ai._try_jump_dodge():
		return

	# —— 4. 不受思考间隔限制的连携：闪避反击 / 连段续打 ——
	# 命中后仍按控制器的取消窗口和连段间隔出拳，不缩短前摇，不给低档抢帧。
	var chain: bool = ai.difficulty >= 3 and st == FighterAI.STATE_ATTACK and ai.combo_left > 0 and ai.fighter.attack_hit_done \
			and ai._op.hitstun_timer > 0.0 and ai.fighter._can_cancel_into(FighterAI.STATE_ATTACK)
	if (not busy or chain) and not escaping:
		if not busy and ai._counter_window > 0.0:
			if ai._dist_flat < 4.2:
				ai._counter_window = 0.0
				var melee_p: float = AiPersona.f(ai.style, "counter_melee_prob", 0.75) * (0.45 if AiPersona.is_low_hp_kite(ai) else 1.0)
				if randf() < melee_p:
					ai._start_combo(randi_range(3, 4) if ai.style == CombatIds.CHAR_CHATGPT and ai.difficulty >= 1 else randi_range(2, 3))
				else:
					ai.think_timer = 0.0
			elif ai.style == CombatIds.CHAR_CLAUDE and ai._dist_flat <= ai._e_range.y:
				ai._counter_window = 0.0
				ai.think_timer = 0.0
		if ai._continue_combo(delta):
			return
	if ai._after_combo_timer > 0.0:
		ai._after_combo_timer -= delta
		if ai._after_combo_timer <= 0.0 and not busy:
			ai._post_combo_rhythm()

	# —— 5. 决策 ——
	if not busy and ai.pause_timer <= 0.0 and ai.think_timer <= 0.0:
		ai.think_timer = FighterAI.THINK_INTERVAL[ai.difficulty] * randf_range(0.85, 1.2)
		ai._decide()
		st = ai.fighter.state_name
		busy = _busy(st)

	# —— 6. 贴脸过久强制拉开（按角色人格与低血风筝阈值动态调节；残血斩杀阶段不后撤）——
	var low_kite: bool = AiPersona.is_low_hp_kite(ai)
	var close_dist: float = AiPersona.f(ai.style, "close_retreat_dist", 2.1) + (0.65 if low_kite else 0.0)
	var close_mul: float = AiPersona.f(ai.style, "close_limit_mul", 1.0) * (0.65 if low_kite else 1.0)
	if not busy and ai.combo_left <= 0 and ai.pause_timer <= 0.0 and ai._dist_flat < close_dist \
			and not escaping and not ai._peeling and not ai._opponent_execute():
		ai._close_time += delta
		if ai._close_time > FighterAI.CLOSE_LIMIT[ai.difficulty] * close_mul:
			ai._close_time = 0.0
			ai._start_backslide()
	else:
		ai._close_time = maxf(0.0, ai._close_time - delta * 1.5)

	# —— 7. 朝向与移动 ——
	# 超大场远距（arena_r > 40m 且 _dist_flat > 24m）：节流前冲闪避赶路，快速跨过空旷地带而非原地踏步。
	if (not busy and ai._giant_far_engage() and ai.difficulty >= 1 and ai._clock >= ai._giant_dash_at and ai._dodge_lock <= 0.0
			and ai.fighter.is_on_floor() and ai.pause_timer <= 0.0 and ai._obstacle_strafe_timer <= 0.0
			and not ai._enemy_closed_barrier_active() and not AiDomain.holding_enemy_edge(ai) and not ai._cornered()):
		if ai._find_needed_pickup() == null:
			var dash_dir: Vector3 = (ai._dir + ai._side * ai.strafe_dir * 0.14).normalized()
			if ai._dash_path_clear(dash_dir) and ai.fighter.try_dodge(dash_dir):
				ai._giant_dash_at = ai._clock + 2.4
				ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
				return
	if not busy:
		_move(ai, delta)

static func _move(ai: FighterAI, delta: float) -> void:
	if ai._dist_flat > 0.05:
		ai.fighter.rotation.y = lerp_angle(ai.fighter.rotation.y, atan2(-ai._dir.x, -ai._dir.z), minf(1.0, delta * FighterAI.TURN_SPEED[ai.difficulty]))
	ai._apply_movement(delta, false)

static func tick_dummy(ai: FighterAI, delta: float, auto_dodge: bool) -> void:
	ai.fighter.wish_dir = Vector3.ZERO
	if ai.fighter.hitstun_timer > 0.0 or _busy(ai.fighter.state_name):
		return
	ai.fighter.velocity.x = 0.0
	ai.fighter.velocity.z = 0.0
	if ai._dist_flat > 0.05:
		ai.fighter.rotation.y = lerp_angle(ai.fighter.rotation.y, atan2(-ai._dir.x, -ai._dir.z), minf(1.0, delta * FighterAI.TURN_SPEED[ai.difficulty]))
	if auto_dodge:
		ai.scan_timer -= delta
		if ai.scan_timer <= 0.0:
			_scan_projectiles(ai)
		var incoming: bool = ai._threat_id != 0 and ai._threat_tti <= 0.22 and is_instance_id_valid(ai._threat_id)
		var reach: float = FighterAI.REACH_HEAVY if ai._op.attack_step == 4 else FighterAI.REACH_LIGHT
		if incoming or (ai._op.state_name == FighterAI.STATE_ATTACK and not ai._op.attack_hit_done \
				and ai._dist <= reach + 0.8 and not bool(ai._query_shot_sight(true).blocked)):
			var side: Vector3 = ai._side * ai.strafe_dir
			if incoming and side.dot(ai._threat_lat) < 0.0:
				side = -side
			if ai._cornered() and side.dot(ai._center_dir()) < 0.0:
				side = -side
			if ai.fighter.try_dodge(side):
				ai.strafe_dir = -ai.strafe_dir
				ai.scan_timer = 0.0
				return
	if ai.fighter.is_on_floor():
		ai._play(FighterAI.ANIM_IDLE, 0.14, 1.0)

static func tick_timers(ai: FighterAI, delta: float) -> void:
	ai._clock += delta
	ai._domain_kite_timer = maxf(0.0, ai._domain_kite_timer - delta)
	ai.think_timer -= delta
	ai.strafe_timer -= delta
	ai.scan_timer -= delta
	ai.pause_timer = maxf(0.0, ai.pause_timer - delta)
	ai.slide_timer = maxf(0.0, ai.slide_timer - delta)
	ai._dodge_lock = maxf(0.0, ai._dodge_lock - delta)
	ai._counter_window = maxf(0.0, ai._counter_window - delta)
	ai._obstacle_strafe_timer = maxf(0.0, ai._obstacle_strafe_timer - delta)
	if ai.strafe_timer <= 0.0 and ai._obstacle_strafe_timer <= 0.0:
		var strafe_mul: float = AiPersona.f(ai.style, "strafe_interval_mul", 1.0) * (0.78 if AiPersona.is_low_hp_kite(ai) else 1.0)
		ai.strafe_timer = maxf(0.45, randf_range(0.9, 2.2) * strafe_mul)
		ai.strafe_dir = -1.0 if randf() < 0.5 else 1.0
		if ai._cornered():
			ai.strafe_dir = 1.0 if ai._side.dot(ai._center_dir()) > 0.0 else -1.0

static func update_geometry(ai: FighterAI) -> void:
	var to_op: Vector3 = ai._op.global_position - ai.fighter.global_position
	ai._dist_flat = sqrt(to_op.x * to_op.x + to_op.z * to_op.z)
	ai._dist = ai._dist_flat if to_op.y == 0.0 else to_op.length()
	if ai._dist_flat > 0.05:
		ai._dir = Vector3(to_op.x, 0.0, to_op.z) / ai._dist_flat
	else:
		var fwd: Vector3 = -ai.fighter.global_transform.basis.z
		ai._dir = Vector3(fwd.x, 0.0, fwd.z).normalized()
		if ai._dir.length_squared() < 0.01:
			ai._dir = Vector3.FORWARD
	ai._side = Vector3(-ai._dir.z, 0.0, ai._dir.x)

static func try_domain_exit(ai: FighterAI, delta: float) -> bool:
	if not ai._opponent_domain_active() or ai._clash_active():
		return false
	if not AiDomain.active_closed(ai.fighter):
		return AiDomain.try_evacuate(ai, delta)
	# 封闭结界只在展开瞬间捕获。后来被推入圈内的人可就近退回圈外，囚禁者仍在圈内反打。
	if ai.difficulty < 2 or ai._enemy_closed_barrier_active() or ai._obstacle_strafe_timer > 0.0:
		return false
	var outward: Vector3 = ai.fighter.global_position - ai._domain_center_world()
	outward.y = 0.0
	var dist: float = outward.length()
	var gap: float = ai._enemy_domain_radius() - dist
	if gap < 0.0 or gap > 3.5 or dist < 0.01:
		return false
	# 与开放领域共用本轮对顶意愿。决定保留大招时，满能量也能撤出未捕获的结界。
	if (not ai._domain_roll_done or ai._domain_roll_pass) and ai._can_cast(CombatIds.SLOT_F):
		return false
	outward /= dist
	var travel: Vector3 = outward * (gap + 0.35)
	var end: Vector3 = ai.fighter.global_position + travel
	var limit: float = ai._arena_radius() - GameState.CHAR_FOOTPRINT * 0.5
	if end.x * end.x + end.z * end.z > limit * limit:
		return false
	if ai.fighter.test_move(ai.fighter.global_transform, travel):
		ai._begin_obstacle_strafe(NO_HINT)
		return false
	ai.combo_left = 0
	ai.slide_timer = 0.0
	ai.pause_timer = 0.0
	ai._counter_window = 0.0
	ai._after_combo_timer = 0.0
	ai._apply_movement(delta, false, outward)
	return true
