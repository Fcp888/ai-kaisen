extends RefCounted
## AI 视线判定、技能施放与瞄准、体术连段节奏、魔王光环与镜影档案加载。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const Habits = preload("res://scripts/ai/PlayerHabitTracker.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiTactics = preload("res://scripts/ai/modules/AiTactics.gd")
const EMPTY: Dictionary = {}
const BLOCKED: Dictionary = {"blocked": true}

# ═══════════════════════ 掩体视线感知 ═══════════════════════
## 与 FighterController 的真实判定共用 ObstacleSight。近战 / 瞬发 R 与弹道的高度不同，
## 尤其是俯射屋顶时不能互借结果。同一物理帧内换目标或瞬移也必须重新检测。
static func query_shot_sight(ai: FighterAI, melee: bool = false) -> Dictionary:
	if not is_instance_valid(ai.fighter) or not ai.fighter.is_inside_tree() or not is_instance_valid(ai._op) or not ai._valid_enemy(ai._op):
		return BLOCKED
	var origin: Vector3 = ai.fighter.global_position
	var target: Vector3 = ai._op.global_position
	if not origin.is_finite():
		return BLOCKED
	var frame: int = Engine.get_physics_frames()
	var target_id: int = ai._op.get_instance_id()
	if frame != ai._sight_cache_frame or target_id != ai._sight_target_id or origin != ai._sight_from or target != ai._sight_to:
		ai._sight_cache_frame = frame
		ai._sight_from = origin
		ai._sight_to = target
		ai._sight_cache.clear()
		if target_id != ai._sight_target_id:
			ai._sight_target_id = target_id
			ai._sight_excludes.resize(2)
			ai._sight_excludes[0] = ai.fighter.get_rid()
			ai._sight_excludes[1] = ai._op.get_rid()
	elif ai._sight_cache.has(melee):
		return ai._sight_cache[melee]
	var world: World3D = ai.fighter.get_world_3d()
	if world == null or world.direct_space_state == null:
		return BLOCKED
	var from: Vector3 = origin + Vector3.UP * (1.05 if melee else 1.25)
	var to: Vector3 = target + Vector3.UP * (1.05 if melee else 1.0)
	var result: Dictionary = ObstacleSight.evaluate_shot(world, from, to, ai._sight_excludes)
	ai._sight_cache[melee] = result
	return result

static func has_attack_lane(ai: FighterAI, melee: bool) -> bool:
	var sight: Dictionary = query_shot_sight(ai, melee)
	if sight.get("blocked", false):
		# 脱围中顺手点射被挡，继续走原出口，不用绕射线的横移覆盖撤离方向。
		if ai._breakaway.is_zero_approx():
			begin_obstacle_strafe(ai, sight)
		return false
	ai._obstacle_strafe_timer = 0.0
	return true

## 中心射线的命中点与目标共线，不能反推左右。实测两侧短程移动空间并锁定一段时间，
## 不让同一决策里的多个技能或下一帧的随机游走重置绕行。
static func begin_obstacle_strafe(ai: FighterAI, sight: Dictionary) -> void:
	if ai._obstacle_strafe_timer > 0.0 or not is_instance_valid(ai.fighter) or not ai.fighter.is_inside_tree():
		return
	var inward: float = ai._side.dot(ai._center_dir())
	var hint: int = int(sight.get("clear_side", 0))
	# ObstacleSight 以 UP × forward 为正，本类以 forward × UP 为正。
	var side: float = -signf(float(hint)) if hint != 0 else ai.strafe_dir
	if ai._cornered() and absf(inward) > 0.15:
		side = signf(inward)
	var step: Vector3 = ai._side * side * GameState.CHAR_FOOTPRINT
	if ai.fighter.test_move(ai.fighter.global_transform, step) and not ai.fighter.test_move(ai.fighter.global_transform, -step):
		side = -side
	ai._obstacle_strafe_side = side
	ai.strafe_dir = side
	ai._obstacle_strafe_timer = 0.55
	ai.strafe_timer = maxf(ai.strafe_timer, 0.80)

static func arena_radius(ai: FighterAI) -> float:
	if ai._tick_radius > 0.0:
		return ai._tick_radius
	# 优先取场景的实际半径，再回退到建场参数与当前场地模式。
	if ai.fighter != null and is_instance_valid(ai.fighter) and is_instance_valid(ai.fighter.arena_ref):
		var arena: Node = ai.fighter.arena_ref
		if arena.has_method("get_arena_radius"):
			var helper_r: float = float(arena.get_arena_radius())
			if is_finite(helper_r) and helper_r > 0.0:
				return helper_r
		var builder: Variant = arena.get("arena_builder")
		if builder != null and is_instance_valid(builder):
			var built_r: float = float(builder.get("arena_radius"))
			if is_finite(built_r) and built_r > 0.0:
				return built_r
	return maxf(1.0, GameState.get_active_arena_radius())

# ═══════════════════════ 技能可用性与释放 ═══════════════════════
static func skill_ready(ai: FighterAI, slot: String) -> bool:
	if not is_instance_valid(ai.fighter) or ai.fighter.silence_timer > 0.0 or ai.fighter.hitstun_timer > 0.0:
		return false
	var cd: float = float(ai.fighter.cooldowns.get(slot, 0.0))
	if not is_finite(cd) or cd > 0.0 or not is_finite(ai.fighter.mp) or not is_finite(ai.fighter.ult):
		return false
	var skills: Dictionary = ai.fighter.char_info.get("skills", EMPTY)
	var sdata: Dictionary = skills.get(slot, EMPTY)
	if sdata.is_empty():
		return false
	if ai.fighter.mp < float(sdata.get("cost", 0.0)):
		return false
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	return ult_req <= 0.0 or ai.fighter.ult >= ult_req

static func can_cast(ai: FighterAI, slot: String) -> bool:
	if not skill_ready(ai, slot):
		return false
	if slot == CombatIds.SLOT_F:
		var arena: Node = ai.fighter.arena_ref
		if not is_instance_valid(arena) or ai._clash_active():
			return false
		# 对顶取决于是否身陷敌方领域，与当前锁定目标（4P 中可能是第三人）的距离无关。
		if arena.has_method("is_domain_active") and arena.is_domain_active():
			return ai._domain_affects_me(arena)
		return ai._dist_flat <= AiDomain.cast_range(ai)
	# 直接读取控制器记录。前摇被打断退款时 last_cast_slot 会一并回滚。
	if slot == ai.fighter.last_cast_slot and ai._enemy_domain_id() == CombatIds.CHAR_CLAUDE:
		return false
	return true

## 控制器在 try_skill 内锁定瞄准。仅本次调用覆盖方向，包括失败路径。
static func cast(ai: FighterAI, slot: String, aim: Vector3 = Vector3.ZERO, prop: StaticBody3D = null) -> bool:
	if not aim.is_finite() or not is_instance_valid(ai._op) or not ai._valid_enemy(ai._op) \
			or not can_cast(ai, slot) or not ai.fighter._can_cancel_into("skill"):
		return false
	if is_instance_valid(prop):
		# 主动引爆时，第一处命中必须是所选道具，不能借用对手所在方向的视线。
		var start: Vector3 = ai.fighter.global_position + Vector3.UP * 1.25
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start, prop.global_position + Vector3.UP * 1.45, CombatIds.LAYER_WORLD)
		if ai.fighter.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != prop:
			return false
	elif ai._slot_needs_sight(slot):
		if not has_attack_lane(ai, slot == CombatIds.SLOT_R):
			return false
		# 对手露头但预判落点进墙时，改瞄当前可见位置。
		if slot != CombatIds.SLOT_R and not aim.is_zero_approx():
			var start: Vector3 = ai.fighter.global_position + Vector3.UP * 1.25
			var target: Vector3 = ai._op.global_position + Vector3.UP
			var predicted: Vector3 = start + aim.normalized() * start.distance_to(target)
			if predicted.distance_squared_to(target) > ObstacleSight.BODY_WIDTH * ObstacleSight.BODY_WIDTH:
				# has_attack_lane 已按帧、敌人及双方坐标刷新缓存，预判点另用 Vector3 作键。
				if not ai._sight_cache.has(predicted):
					ai._sight_cache[predicted] = ObstacleSight.evaluate_shot(ai.fighter.get_world_3d(), start, predicted, ai._sight_excludes).blocked
				if bool(ai._sight_cache[predicted]):
					aim = (target - start).normalized()
	elif slot == CombatIds.SLOT_E and ai._mobility_e:
		if not _travel_clear(ai, aim, true):
			return false
	var previous: Vector3 = ai.fighter.aim_dir_override
	ai.fighter.aim_dir_override = aim
	var ok: bool = ai.fighter.try_skill(slot)
	ai.fighter.aim_dir_override = previous if previous.is_finite() else Vector3.ZERO
	if ok:
		ai.think_timer = maxf(ai.think_timer, 0.18)
	return ok

static func dash_path_clear(ai: FighterAI, direction: Vector3) -> bool:
	return _travel_clear(ai, direction, false)

## 普通闪避 0.32s、龙翼 0.36s，按各自的速度曲线积分估算全程，再检查实体掩体。
static func _travel_clear(ai: FighterAI, direction: Vector3, surge: bool) -> bool:
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if not flat.is_finite() or flat.is_zero_approx():
		return false
	var distance_scale: float = 0.61 if surge and ai.difficulty >= 2 else 0.55
	var travel: Vector3 = flat.normalized() * (ai.fighter.move_speed * distance_scale)
	if ai.difficulty >= 2 and not ai._tick_no_domain and not _domain_path_clear(ai, travel):
		return false
	# 退闪与对手距离无关。进攻时允许在贴到目标后停下。
	if travel.dot(ai._dir) > 0.0:
		travel = travel.limit_length(ai._dist_flat)
	if not ai.fighter.test_move(ai.fighter.global_transform, travel):
		return true
	if surge:
		begin_obstacle_strafe(ai, EMPTY)
	return false

## 圈外允许平行绕行和向外突进。检查整段到真实圆心的最近点，不能只看终点（弦会切进圈内）。
static func _domain_path_clear(ai: FighterAI, travel: Vector3) -> bool:
	if ai._clash_active():
		return true
	var hostile: bool = ai._opponent_domain_active()
	if not hostile and (not AiDomain.own_open_active(ai) or ai._opponent_execute()):
		return true
	var rel: Vector3 = ai.fighter.global_position - ai._domain_center_world()
	rel.y = 0.0
	var radius: float = ai._enemy_domain_radius()
	if not hostile:
		return (rel + travel).length_squared() <= maxf(radius * radius, rel.length_squared())
	if ai._enemy_closed_barrier_active():
		var wall: float = maxf(0.5, radius - 0.8)
		return (rel + travel).length_squared() < wall * wall
	var radial: float = rel.dot(travel)
	var dist_sq: float = rel.length_squared()
	if dist_sq <= radius * radius or radial >= 0.0:
		return true
	var t: float = clampf(-radial / travel.length_squared(), 0.0, 1.0)
	var safe: float = radius + GameState.CHAR_FOOTPRINT * 0.5
	return (rel + travel * t).length_squared() >= minf(safe * safe, dist_sq)

## 按弹体速度预判对手走位并带一点人类误差
static func aim_at_opponent(ai: FighterAI, proj_speed: float) -> Vector3:
	var from: Vector3 = ai.fighter.global_position + Vector3(0, 1.1, 0)
	var to: Vector3 = ai._op.global_position + Vector3(0, 1.0, 0)
	var lead: float = FighterAI.AIM_LEAD[ai.difficulty]
	if lead > 0.0 and proj_speed > 1.0:
		var t: float = from.distance_to(to) / proj_speed
		to += Vector3(ai._op.velocity.x, 0.0, ai._op.velocity.z) * t * lead
		if ai.difficulty >= 2 and AiTactics.launched(ai._op):
			# 只外推可见的低重力滞空段，窗口结束后不再猜下落轨迹。
			var hang: float = minf(ai._op.hitstun_timer, t + 0.18)
			to.y += clampf((ai._op.velocity.y - 0.5 * ai._op.gravity * 0.42 * hang) * hang, -1.6, 2.0) * lead
		elif ai.difficulty >= 3 and ai._op.state_name == FighterAI.STATE_JUMP and not ai._op.is_on_floor():
			# 闪转跳后只外推眼前的短弧线，不猜下一次二段跳或空闪。
			var arc: float = minf(t, 0.18)
			to.y += clampf((ai._op.velocity.y - 0.5 * ai._op.gravity * arc) * arc, -0.8, 1.25)
	if ai._mirroring_player() and (ai._dist_flat < 6.0 or ai._opponent_locked() or ai._op.dodge_recovery_timer > 0.0):
		# 对手面向我方时，其左侧是我方的右侧。后闪沿射线向远处偏移。
		var anticipation: float = clampf(ai._dist_flat / maxf(proj_speed, 1.0) * 5.0, 0.0, 1.0)
		to += (ai._side * ai._dodge_bias.x + ai._dir * ai._dodge_bias.y) * anticipation
	var d: Vector3 = to - from
	if d.length_squared() < 0.01:
		return Vector3.ZERO
	d = d.normalized()
	var err: float = deg_to_rad(FighterAI.AIM_ERROR_DEG[ai.difficulty])
	if err > 0.0:
		d = d.rotated(Vector3.UP, randf_range(-err, err))
	return d

## 水平预判方向（突进类技能用）
static func aim_flat(ai: FighterAI) -> Vector3:
	var to: Vector3 = ai._op.global_position - ai.fighter.global_position
	to.y = 0.0
	var lead: float = FighterAI.AIM_LEAD[ai.difficulty]
	if lead > 0.0:
		var t: float = to.length() / maxf(ai.fighter.move_speed * 2.45, 1.0)
		to += Vector3(ai._op.velocity.x, 0.0, ai._op.velocity.z) * t * lead
	return to.normalized() if to.length_squared() > 0.01 else Vector3.ZERO

# ═══════════════════════ 空闪反击与体术连段 ═══════════════════════
static func try_jump_dodge(ai: FighterAI) -> bool:
	# 防御地闪跳起后，只有对手仍在收招、落点能进体术距离时才花一次空闪追击。
	if ai._counter_window <= 0.0 or ai._dodge_lock > 0.0 or ai.fighter.air_dashes_left <= 0 or ai.fighter.is_on_floor() \
			or ai.fighter.overload_timer > 0.0 or ai.fighter.takeoff_timer > 0.0 or not ai._breakaway.is_zero_approx():
		return false
	if ai._dist_flat < 4.5 or ai._dist_flat > ai.fighter.move_speed * 0.54 + FighterAI.REACH_LIGHT \
			or absf(ai._op.global_position.y - ai.fighter.global_position.y) > 1.8 or not ai._opponent_recovering():
		return false
	if (ai._threat_id != 0 and ai._threat_tti < 0.4) or ai._cornered() \
			or not dash_path_clear(ai, ai._dir) or not ai.fighter.try_dodge(ai._dir):
		return false
	ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
	ai._counter_window = ai.fighter.dodge_duration + 0.16
	ai.fighter.wish_dir = Vector3.ZERO
	return true

static func start_combo(ai: FighterAI, hits: int) -> void:
	if absf(ai._op.global_position.y - ai.fighter.global_position.y) > 1.8 \
			or AiTactics.separated_by_domain(ai) or not has_attack_lane(ai, true):
		ai.combo_left = 0
		return
	ai.combo_left = maxi(1, hits)
	ai.combo_gap = 0.0
	ai.combo_timeout = 1.1

## 续打连段：够得着 + 对手不在无敌帧才出拳，够不着就继续贴近
static func continue_combo(ai: FighterAI, delta: float) -> bool:
	if ai.combo_left <= 0:
		return false
	ai.combo_timeout -= delta
	if ai.combo_timeout <= 0.0:
		ai.combo_left = 0
		return false
	ai.combo_gap -= delta
	if ai.combo_gap > 0.0:
		return false
	if ai._dist > ai._next_reach() + FighterAI.ENGAGE_MARGIN:
		if not ai._tick_no_domain and AiTactics.separated_by_domain(ai):
			ai.combo_left = 0
		return false
	if ai._op.invuln_timer > 0.08:
		ai.combo_left = 0
		return false
	# 贴近出拳前确认视线：被柱子/小掩体彻底隔开时不隔柱空挥，转侧移绕出掩体再打。
	if not has_attack_lane(ai, true):
		ai.combo_left = 0
		ai.combo_timeout = 0.0
		return false
	if not ai.fighter.try_attack():
		return false
	ai.combo_left -= 1
	ai.combo_gap = randf_range(FighterAI.COMBO_GAP_MIN[ai.difficulty], FighterAI.COMBO_GAP_MAX[ai.difficulty])
	ai.combo_timeout = 0.9
	if ai.combo_left == 0:
		ai._after_combo_timer = ai.fighter.state_timer + 0.03
	return true

## 连段收尾：后撤滑步（急停卸力）或原地停顿一拍
static func post_combo_rhythm(ai: FighterAI) -> void:
	if ai._peeling or not ai._breakaway.is_zero_approx() or ai._opponent_execute():
		ai.pause_timer = 0.0
		return
	var p: float = FighterAI.SLIDE_AFTER_COMBO[ai.difficulty]
	if ai.style == CombatIds.CHAR_WHALE:
		p += 0.25
	if ai._cornered():
		p = 0.0
	if randf() < p:
		start_backslide(ai)
	else:
		ai.pause_timer = randf_range(FighterAI.PAUSE_MIN[ai.difficulty], FighterAI.PAUSE_MAX[ai.difficulty])

static func start_backslide(ai: FighterAI) -> void:
	if ai._peeling or not ai._breakaway.is_zero_approx() or ai._opponent_execute():
		ai.slide_timer = 0.0
		ai.move_mode = FighterAI.MOVE_APPROACH if ai._breakaway.is_zero_approx() else FighterAI.MOVE_RETREAT
		return
	if ai._enemy_closed_barrier_active():
		# 封闭结界内无退路：绝不往结界墙后撤撞墙，改为近身反打起手或直接压回战斗距离。
		ai.slide_timer = 0.0
		ai.move_mode = FighterAI.MOVE_APPROACH
		if ai._dist_flat < 4.0 and ai.fighter.silence_timer <= 0.0:
			start_combo(ai, randi_range(1, maxi(1, mini(2, ai._combo_cap))))
		return
	ai.slide_timer = randf_range(0.20, 0.30)
	ai.move_mode = FighterAI.MOVE_SLIDE
	var away: Vector3 = ai._center_dir() if ai._cornered() else -ai._dir
	ai.slide_dir = (away + ai._side * randf_range(-0.55, 0.55)).normalized()
	ai._spawn_dust()

static func on_recovered_from_hit(ai: FighterAI) -> void:
	if ai._opponent_execute():
		if ai._dist_flat < 4.2:
			start_combo(ai, randi_range(2, 3))
		return
	if ai._dist_flat > 4.5:
		return
	if ai.difficulty >= 2 and ai._opponent_recovering():
		start_combo(ai, randi_range(2, 3))
		return
	if randf() < FighterAI.SLIDE_AFTER_HIT[ai.difficulty]:
		start_backslide(ai)

# ═══════════════════════ 魔王光环 / 镜影习惯档案 ═══════════════════════
# 联机镜像也需要相同的血量上限，否则客机收到的权威血量会被基础上限截断。
static func set_boss_stats(actor: FighterController, enabled: bool) -> void:
	if not is_instance_valid(actor) or not actor.is_ai or actor.max_hp <= 0.0:
		return
	if actor.has_meta(FighterAI.BOSS_META) == enabled:
		return
	var fraction: float = clampf(actor.hp / actor.max_hp, 0.0, 1.0)
	if enabled:
		actor.set_meta(FighterAI.BOSS_META, Vector2(actor.max_hp, actor.move_speed))
		actor.max_hp *= 1.22
		actor.move_speed *= 1.12
	else:
		var base: Vector2 = actor.get_meta(FighterAI.BOSS_META)
		actor.remove_meta(FighterAI.BOSS_META)
		actor.max_hp = base.x
		actor.move_speed = base.y
	actor.hp = fraction * actor.max_hp
	actor.hp_changed.emit(actor.hp, actor.max_hp)

## 魔王 Boss 光环：冷却时长缩短 15%（等价恢复速率 1/0.85），非训练模式回蓝 +20%
static func apply_boss_aura(ai: FighterAI, dt: float) -> void:
	if dt <= 0.0:
		return
	var cd_rate: float = 1.0
	if ai.fighter._is_domain_debuff_live(CombatIds.CHAR_CLAUDE):
		cd_rate *= 0.58
	if ai.fighter.domain_buff_id == CombatIds.CHAR_GEMINI:
		cd_rate *= 1.60
	var extra_tick: float = dt * (1.0 / FighterAI.BOSS_CD_TIME_MUL - 1.0) * cd_rate
	for key: String in ai.fighter.cooldowns:
		ai.fighter.cooldowns[key] = maxf(0.0, float(ai.fighter.cooldowns[key]) - extra_tick)
	if GameState.mode != GameState.GameMode.TRAINING:
		var mp_regen: float = 26.0 if ai.fighter.domain_buff_id == CombatIds.CHAR_WHALE else 11.5
		ai.fighter.mp = minf(ai.fighter.max_mp, ai.fighter.mp + dt * mp_regen * FighterAI.BOSS_MP_REGEN_BONUS)

static func load_local_profile(ai: FighterAI) -> void:
	ai._dodge_bias = Vector2.ZERO
	ai._finisher = 0
	ai._domain_hp = -1.0
	ai._spacing_offset = 0.0
	ai._opening_profile = {}
	if ai.difficulty != FighterAI.DIFF_MIRROR or GameState.mode != GameState.GameMode.VS_AI:
		return
	var data: Dictionary = Habits.load_profile()
	ai._opening_profile = data
	ai._spacing_offset = clampf(Habits.spacing_bias(data), -1.0, 1.0) * 0.8
	# 两个中性样本抑制首局过拟合。收尾样本不足或并列时保留宗师节奏。
	var total: float = data.dodge_left_count + data.dodge_right_count + data.dodge_back_count
	if total >= 3.0:
		ai._dodge_bias = (Vector2(data.dodge_left_count - data.dodge_right_count, data.dodge_back_count) / (total + 2.0)).limit_length(0.8)
	var hist: Array = data.combo_len_hist
	var peak: int = hist.max()
	if peak >= 2 and hist.count(peak) == 1:
		ai._finisher = hist.find(peak) + 1
	if data.domain_count >= 2.0:
		ai._domain_hp = data.domain_hp_sum / data.domain_count
