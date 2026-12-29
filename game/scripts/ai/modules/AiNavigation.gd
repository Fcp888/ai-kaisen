extends RefCounted
## 根据追击、领域、障碍和队友位置计算移动，统一写入水平速度与跑酷输入。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")

# 场地外墙和偏心结界共用软限速。逐渐把外向速度转为切向，避免越过单一阈值时来回翻向。
static func steer_inside_circle(ai: FighterAI, dir: Vector3, center: Vector3, radius: float) -> Vector3:
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var rel := ai.fighter.global_position - center
	rel.y = 0.0
	var dist := rel.length()
	var gap := radius - dist
	if gap >= 5.0 or dist < 0.01 or flat.is_zero_approx():
		return flat
	var radial := rel / dist
	var limit := clampf((gap - 2.0) / 3.0, -0.75, 1.0)
	if flat.dot(radial) <= limit:
		return flat
	var tangent := Vector3(-radial.z, 0.0, radial.x)
	var lateral := flat.dot(tangent)
	var side := signf(lateral) if absf(lateral) > 0.12 else ai.strafe_dir
	return radial * limit + tangent * side * sqrt(maxf(0.0, 1.0 - limit * limit))

static func steer_off_wall(ai: FighterAI, dir: Vector3) -> Vector3:
	return steer_inside_circle(ai, dir, Vector3.ZERO, ai._arena_radius() - GameState.CHAR_FOOTPRINT * 0.5)

static func spread_from_ally(ai: FighterAI, want: Vector3) -> Vector3:
	if GameState.match_format != GameState.MatchFormat.TEAM_2V2 or not ai.fighter.arena_ref.has_method("get_fighters"):
		return want
	for cand in ai.fighter.arena_ref.get_fighters():
		var ally: FighterController = cand as FighterController
		if not ai._live_other(ally) or not GameState.are_allies(ally.team_id, ai.fighter.team_id, GameState.match_format):
			continue
		var gap: Vector3 = ai.fighter.global_position - ally.global_position
		var spacing: float = 4.8 if ai.difficulty >= 2 else 1.5
		if absf(gap.y) > 2.0 or gap.length_squared() >= spacing * spacing:
			return want
		var lateral: float = gap.dot(ai._side)
		if absf(lateral) < 0.15:
			lateral = 1.0 if ai.fighter.fighter_slot > ally.fighter_slot else -1.0
		var weight: float = (1.15 if ai.difficulty >= 2 else 0.28) * (1.0 - gap.length() / spacing)
		return want + ai._side * signf(lateral) * want.length() * weight
	return want

static func apply_movement(ai: FighterAI, delta: float, busy: bool, evac_dir: Vector3) -> void:
	if busy:
		ai._want_moving = false
		ai.fighter.wish_dir = Vector3.ZERO
		return
	var spd: float = ai.fighter.move_speed * FighterAI.SPEED_MUL[ai.difficulty]
	if ai.fighter.overload_timer > 0.0:
		spd *= 0.32
	var accel: float = 10.0
	var want: Vector3 = Vector3.ZERO
	var anim: String = FighterAI.ANIM_IDLE

	var enemy_domain: String = ai._enemy_domain_id()
	var closed_inside: bool = ai._enemy_closed_barrier_active()
	var hold_edge: bool = AiDomain.holding_enemy_edge(ai)
	var own_open: bool = AiDomain.own_open_active(ai)
	var closing: bool = AiDomain.approaching_cast(ai)
	var escaping: bool = not ai._breakaway.is_zero_approx() and not ai._clash_active()
	var executing: bool = ai._opponent_execute()
	if ai._high_target() and ai._dist_flat < 10.5 and ai._obstacle_strafe_timer <= 0.0:
		ai._pursuit_until = ai._clock + 0.65
	var pursuing: bool = ai._clock < ai._pursuit_until and not closed_inside and evac_dir.is_zero_approx() \
			and ai.slide_timer <= 0.0 and not ai._clash_active() and not hold_edge and not escaping and ai._dist_flat < 12.0
	var spacing: bool = (ai.difficulty >= 3 and enemy_domain != "" and ai.fighter.domain_buff_id == ""
			and not ai._skill_ready(CombatIds.SLOT_F) and not ai._clash_active() and not closed_inside)
	var press: bool = spacing and (ai._op.hp < ai._op.max_hp * 0.28 or ai.fighter.hp * ai._op.max_hp > ai._op.hp * ai.fighter.max_hp)
	var pk: Node3D = null
	if (evac_dir.is_zero_approx() and not pursuing and not executing and not press and not hold_edge and not closing
			and not ai._peeling and ai.move_mode != FighterAI.MOVE_SLIDE and ai.slide_timer <= 0.0
			and ai.combo_left <= 0 and ai.pause_timer <= 0.0 and (ai.difficulty >= 2 or enemy_domain != CombatIds.CHAR_WHALE)):
		pk = ai._find_needed_pickup()
	if not evac_dir.is_zero_approx():
		want = evac_dir * spd
		accel = 20.0
		ai.move_mode = FighterAI.MOVE_RETREAT
		anim = FighterAI.ANIM_RUN
	elif ai._obstacle_strafe_timer > 0.0 and not pursuing:
		# 残血追杀也不能隔墙顶住。绕行一路保持同侧，恢复射界后由 _has_attack_lane 解锁。
		want = (ai._side * ai._obstacle_strafe_side * 0.85 + ai._dir * 0.25).normalized() * spd
		accel = 18.0
		anim = FighterAI.ANIM_RUN
	elif escaping:
		# 风柱由跑酷模块接管。只向脱围路线上能先拿到的晶石微调，不能为捡球折返。
		var escape_dir: Vector3 = ai._breakaway
		if is_instance_valid(pk):
			var toward: Vector3 = pk.global_position - ai.fighter.global_position
			toward.y = 0.0
			if toward.normalized().dot(escape_dir) > 0.55:
				escape_dir = (escape_dir + toward.normalized()).normalized()
		want = escape_dir * spd
		accel = 18.0
		anim = FighterAI.ANIM_RUN
	elif pursuing:
		# 高台下先靠近可攀爬面，避免距离带把角色推出抓边范围。
		want = (ai._dir + ai._side * ai.strafe_dir * 0.12).normalized() * spd
		if ai._dist_flat < FighterAI.FACE_HUG:
			want = ai._side * ai.strafe_dir * spd
		anim = FighterAI.ANIM_RUN
	elif closing or (ai._peeling and ai._dist_flat > 4.0):
		# 不让常规距离带、残留后撤或沿途晶石挡住开阵与拆火路线。
		var flank: float = 0.32 if ai._peeling else 0.08
		want = (ai._dir + ai._side * ai.strafe_dir * flank).normalized() * spd
		accel = 16.0
		anim = FighterAI.ANIM_RUN
		ai.slide_timer = 0.0
		ai.move_mode = FighterAI.MOVE_APPROACH
	elif ai._expect_domain() and not ai._cornered() and ai._dist_flat < 9.0 and ai.combo_left <= 0 and ai.slide_timer <= 0.0:
		want = (-ai._dir + ai._side * ai.strafe_dir * 0.45).normalized() * spd
		anim = FighterAI.ANIM_RUN
	elif executing:
		ai.slide_timer = 0.0
		ai.move_mode = FighterAI.MOVE_APPROACH
		ai.pause_timer = 0.0
		want = (ai._dir + ai._side * ai.strafe_dir * 0.12).normalized() * spd
		accel = 24.0
		anim = FighterAI.ANIM_RUN
	elif not spacing and not closed_inside and ai._domain_kite_timer > 0.0 and enemy_domain != "" \
			and not ai._clash_active() and ai.move_mode != FighterAI.MOVE_SLIDE and ai.combo_left <= 0:
		var retreat := ai._center_dir() if ai._cornered() else -ai._dir
		var pace := 0.45 if enemy_domain == CombatIds.CHAR_WHALE else 0.85
		want = (retreat * 0.65 + ai._side * ai.strafe_dir).normalized() * spd * pace
		anim = FighterAI.ANIM_RUN
	elif pk != null:
		var to_pk: Vector3 = pk.global_position - ai.fighter.global_position
		to_pk.y = 0.0
		if ai._dist_flat < FighterAI.FACE_HUG:
			want = (-ai._dir + ai._side * ai.strafe_dir * 0.8).normalized() * spd * 0.9
		elif to_pk.length_squared() > 0.04:
			want = to_pk.normalized() * spd
		else:
			want = Vector3.ZERO
		anim = FighterAI.ANIM_RUN
	elif ai.move_mode == FighterAI.MOVE_SLIDE:
		if ai.slide_timer <= 0.0:
			finish_slide(ai)
			return
		want = ai.slide_dir * spd * 1.55
		accel = 24.0
		anim = FighterAI.ANIM_DODGE
	elif ai.combo_left > 0:
		want = (ai._dir + ai._side * ai.strafe_dir * 0.12).normalized() * spd
		anim = FighterAI.ANIM_RUN
	elif ai.pause_timer > 0.0 and not ai._giant_far_engage():
		want = Vector3.ZERO
	else:
		var bmin: float = ai._spacing.x
		var bmax: float = ai._spacing.y
		var weave := 0.0
		if ai._mirroring_player() and enemy_domain == "" and ai.fighter.domain_buff_id == "":
			var offset := ai._spacing_offset + ai._opening_counter_spacing_delta()
			bmin += offset
			bmax += offset
			weave = ai._opening_counter_strafe_boost()
		if closed_inside:
			# 封闭结界内：无处可逃也不顶结界墙，主动向对手压进或贴身游斗反打。
			if ai._dist_flat > bmin + 1.5:
				want = (ai._dir + ai._side * ai.strafe_dir * 0.22).normalized() * spd
			else:
				want = (ai._side * ai.strafe_dir * 0.75 + ai._dir * clampf((ai._dist_flat - bmin) * 0.45, -0.35, 0.5)).normalized() * spd * 0.9
			accel = 14.0
		# 对顶期间（clash）：地狱难度放弃距离带，直接抢攻推线压制
		elif ai._clash_active() and ai.difficulty >= 2:
			want = (ai._dir + ai._side * ai.strafe_dir * 0.15).normalized() * spd
		elif own_open and ai._dist_flat <= bmax + 3.0:
			# 在角色自身射程带的外侧横移压制，临近偏心边界时转为沿圈走。
			var adjust: float = clampf((ai._dist_flat - bmax) * 0.42, -0.85, 1.0)
			want = (ai._side * ai.strafe_dir + ai._dir * adjust).normalized() * spd
		elif spacing:
			# 血量占优或可收尾时斜向压进，否则在中距游走，受逼近才侧闪。
			var lateral := ai._side * ai.strafe_dir
			if press:
				want = (ai._dir + lateral * 0.35).normalized() * spd
			else:
				var gap := maxf(7.0, bmin)
				var steer := lateral + ai._dir * clampf((ai._dist_flat - gap) * 0.45, -0.85, 1.0)
				if ai._cornered() and steer.dot(ai._center_dir()) < 0.0:
					steer = ai._center_dir() + lateral * 0.65
				if ai._dist_flat < 5.5 and ai._clock >= ai._domain_dodge_at and ai._dodge_lock <= 0.0 and -ai._op.velocity.dot(ai._dir) > 2.5:
					if ai.fighter.try_dodge(steer.normalized()):
						ai._domain_dodge_at = ai._clock + 1.8
						ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
						return
				want = steer.normalized() * spd * (0.45 if enemy_domain == CombatIds.CHAR_WHALE else 0.85)
		elif enemy_domain == CombatIds.CHAR_CHATGPT and ai._dist_flat < 9.0:
			# 身处敌方「算力碾压」：拉大距离避开近战连段，等待领域结束
			var away2: Vector3 = ai._center_dir() if ai._cornered() else -ai._dir
			want = (away2 + ai._side * ai.strafe_dir * 0.45).normalized() * spd
		elif enemy_domain == CombatIds.CHAR_WHALE and not closed_inside:
			# 身处敌方「按量计费」：减少无意义乱跑绕圈（省血省蓝），稳守中距带
			var mid2: float = (bmin + bmax) * 0.5
			var radial2: float = clampf((ai._dist_flat - mid2) * 0.6, -0.8, 0.8)
			want = (ai._side * ai.strafe_dir * 0.3 + ai._dir * radial2).normalized() * spd * 0.8
		elif ai._giant_far_engage():
			# 超大场 >24m 且未去捡晶石：果断直线拉近距离，减少横向蛇形导致的推进效率损失。
			want = (ai._dir + ai._side * ai.strafe_dir * 0.12).normalized() * spd
			accel = 16.0
		elif ai._dist_flat > bmax:
			want = (ai._dir + ai._side * ai.strafe_dir * (0.28 + weave)).normalized() * spd
		elif ai._dist_flat < bmin:
			var away: Vector3 = -ai._dir
			want = (away + ai._side * ai.strafe_dir * (0.65 + weave)).normalized() * spd
		else:
			var mid: float = (bmin + bmax) * 0.5
			var radial: float = clampf((ai._dist_flat - mid) * 0.45, -0.6, 0.6)
			want = (ai._side * ai.strafe_dir * (1.0 + weave) + ai._dir * radial).normalized() * spd * 0.85
		anim = FighterAI.ANIM_RUN
		# 绝不贴到对手身上（防卡死）
		if ai._dist_flat < FighterAI.FACE_HUG:
			want = (-ai._dir + ai._side * ai.strafe_dir * 0.8).normalized() * spd * 0.9

	if want.length_squared() > 0.01 and not ai._clash_active():
		var want_len := want.length()
		if evac_dir.length_squared() > 0.001:
			want = evac_dir.normalized() * want_len
		else:
			if ai.slide_timer <= 0.0:
				want = spread_from_ally(ai, want)
			if own_open and not executing and ai._dist_flat < ai._spacing.y + 4.0:
				want = steer_inside_circle(ai, want, ai._domain_center_world(), ai._enemy_domain_radius())
			want = steer_off_wall(ai, ai._avoid_closed_wall(want).normalized()) * want_len
			if hold_edge:
				want = AiDomain.guard_enemy_edge(ai, want)
	if not want.is_finite():
		want = Vector3.ZERO
	ai._want_moving = want.length_squared() > 0.04
	ai.fighter.velocity.x = lerpf(ai.fighter.velocity.x, want.x, minf(1.0, delta * accel))
	ai.fighter.velocity.z = lerpf(ai.fighter.velocity.z, want.z, minf(1.0, delta * accel))
	# 写入 wish_dir 让 ParkourController 能探测可攀爬高台（立体舞台/超大场寻路追人）；逃逸/滑步/停滞时不抓墙。
	if (ai.fighter.is_on_floor() or pursuing) and ai._want_moving and ai.slide_timer <= 0.0 and evac_dir.length_squared() <= 0.001:
		var wflat := Vector3(want.x, 0.0, want.z)
		ai.fighter.wish_dir = wflat.normalized() if wflat.length_squared() > 0.001 else Vector3.ZERO
	else:
		ai.fighter.wish_dir = Vector3.ZERO
	if pursuing and ai._want_moving:
		ai._pursue_height()
	if ai.fighter.is_on_floor():
		if anim == FighterAI.ANIM_IDLE:
			ai._play(FighterAI.ANIM_IDLE, 0.14, 1.0)
		elif anim == FighterAI.ANIM_DODGE:
			ai._play(FighterAI.ANIM_DODGE, 0.06, 1.2)
		else:
			ai._play(FighterAI.ANIM_RUN, 0.12, 1.3 * spd / maxf(ai.fighter.move_speed, 1.0))

## 急停：速度清零 + 刹车尘环 + 短暂停顿
static func finish_slide(ai: FighterAI) -> void:
	ai.fighter.velocity.x = 0.0
	ai.fighter.velocity.z = 0.0
	ai.move_mode = FighterAI.MOVE_APPROACH
	ai.pause_timer = maxf(ai.pause_timer, randf_range(0.10, 0.22))
	ai._spawn_dust()
	ai._play(FighterAI.ANIM_IDLE, 0.08, 1.0)
