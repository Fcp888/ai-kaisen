extends RefCounted
## 贴墙和翻越由角色控制器接管。AI 只送方向和跳跃按键，离墙后再恢复空中转向。

const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const NO_HINT: Dictionary = {}
const REGRAB_WINDOW: float = 0.65
const APPROACH_RANGE: float = 10.5
const HEIGHT_GAP: float = 1.8

static func is_busy(fighter: FighterController) -> bool:
	if fighter == null or not is_instance_valid(fighter):
		return false
	var pk: ParkourController = fighter.parkour
	if not is_instance_valid(pk):
		return false
	return pk.is_wall_gripping() or pk.is_mantling or pk.is_edge_assist

static func tick_parkour_traversal(ai: FighterAI) -> void:
	ai.combo_left = 0
	ai.pause_timer = 0.0
	ai.slide_timer = 0.0
	ai._want_moving = false
	ai._stuck_timer = 0.0
	ai._stuck_pos = ai.fighter.global_position
	ai.think_timer = maxf(ai.think_timer, 0.10)
	var pk: ParkourController = ai.fighter.parkour
	ai.fighter.wish_dir = Vector3.ZERO
	if not is_instance_valid(pk) or pk.is_mantling or pk.is_edge_assist or not pk.is_wall_gripping():
		ai._pursuit_until = 0.0
		return
	var into: Vector3 = Vector3(-pk.wall_normal.x, 0.0, -pk.wall_normal.z).normalized()
	if not into.is_finite() or into.is_zero_approx():
		ai._pursuit_until = 0.0
		return
	if ai.difficulty < 2:
		ai.fighter.wish_dir = ai._dir if ai._dir.dot(into) > 0.45 else into
		return
	# 换敌、目标落地或需要脱围时松开摇杆，避免一直贴墙缓降。
	if not high_target(ai) or not _can_chase(ai) or into.dot(ai._dir) < 0.15 \
			or ai.fighter.is_on_floor() or ai.fighter.is_on_ceiling() or pk.stamina <= 0.5:
		ai._pursuit_until = 0.0
		return
	ai.fighter.wish_dir = (into + ai._dir * 0.35).normalized()
	ai._pursuit_until = ai._clock + REGRAB_WINDOW
	# 每次重新抓牢都留出探沿和反应时间。蹬墙独立于普通二段跳次数，按键只交给 step_traversal。
	if pk.wall_grip_time >= FighterAI.REACTION[ai.difficulty] and pk.grab_cooldown <= 0.0 \
			and not ai.fighter._virtual_jump_pending and ai.fighter._can_cancel_into(FighterAI.STATE_JUMP):
		ai.fighter._virtual_jump_pending = true
		ai._jump_at = maxf(ai._jump_at, ai._clock + ParkourController.WALL_REGRAB_COOLDOWN)

static func _can_chase(ai: FighterAI) -> bool:
	if ai._dist_flat >= 12.0 or ai.fighter.overload_timer > 0.0 or not ai._breakaway.is_zero_approx():
		return false
	return ai._tick_no_domain or (not ai._clash_active() and not ai._enemy_closed_barrier_active() \
			and not AiDomain.holding_enemy_edge(ai) and ai._enemy_domain_id() == "")

## 靠近高台或已经起跳时，优先交给原有追高寻路，避免被隔层出招和掩体侧移反复打断。
static func approaching_wall(ai: FighterAI) -> bool:
	return ai.difficulty >= 2 and ai._dist_flat < APPROACH_RANGE and ai.slide_timer <= 0.0 \
			and ai._obstacle_strafe_timer <= 0.0 and (ai._dist_flat < 5.5 or ai._clock < ai._pursuit_until) \
			and high_target(ai) and is_instance_valid(ai.fighter.parkour) and _can_chase(ai)

## 蹬离墙面时继续朝原墙转向，防止贴脸横移、二段跳或出招打断回贴。超过窗口就交回寻路。
static func try_wall_return(ai: FighterAI, delta: float) -> bool:
	var actor: FighterController = ai.fighter
	var pk: ParkourController = actor.parkour
	if ai.difficulty < 2 or actor.state_name != FighterAI.STATE_JUMP or ai._clock >= ai._pursuit_until \
			or not is_instance_valid(pk) or pk.wall_jump_count <= 0 or actor.is_on_floor():
		return false
	var into: Vector3 = Vector3(-pk.wall_normal.x, 0.0, -pk.wall_normal.z).normalized()
	# 脚底刚高于屋顶时可能还在墙外，继续向内越过台沿；目标已落到下层才放弃。
	if not into.is_finite() or into.dot(ai._dir) < 0.15 or actor.is_on_ceiling() or not _can_chase(ai) \
			or not is_instance_valid(ai._op) or not _stable_target(ai._op) or actor.global_position.y > ai._op.global_position.y + HEIGHT_GAP:
		ai._pursuit_until = 0.0
		return false
	actor.wish_dir = (into + ai._dir * 0.35).normalized()
	# 跟随 FighterLocomotion 的离墙弱转向和常规加速度，保留控制器给出的竖直速度。
	var accel: float = 22.0 if pk.wall_jump_steer_timer > 0.0 else 38.0
	var flat: Vector3 = Vector3(actor.velocity.x, 0.0, actor.velocity.z)
	flat = flat.move_toward(actor.wish_dir * actor.move_speed, accel * minf(delta, 0.04))
	actor.velocity.x = flat.x
	actor.velocity.z = flat.z
	ai._want_moving = true
	return true

## 只消费这次防御性闪避的跳取消意图。普通赶路、突进技能及空闪不自动浪费二段跳。
static func try_dodge_jump(ai: FighterAI) -> bool:
	if ai._dodge_jump_after < 0.0:
		return false
	if ai.fighter.state_name != FighterAI.STATE_DODGE or ai.difficulty < 2:
		ai._dodge_jump_after = -1.0
		return false
	if ai.fighter.dodge_elapsed < ai._dodge_jump_after:
		return false
	ai._dodge_jump_after = -1.0
	if not ai.fighter.is_on_floor() or ai.fighter._surge_pending or ai.fighter.overload_timer > 0.0:
		return false
	if ai._op.state_name == FighterAI.STATE_ATTACK and not ai._op.attack_hit_done and ai._dist < FighterAI.REACH_HEAVY:
		return false
	# 第二发已逼近则保住剩余无敌帧。
	if ai._threat_id != 0 and ai._threat_tti < 0.14 and is_instance_id_valid(ai._threat_id):
		return false
	return request_jump(ai, true)

static func request_jump(ai: FighterAI, cancel_dodge: bool = false) -> bool:
	if ai.fighter == null or not is_instance_valid(ai.fighter):
		return false
	if ai._clock < ai._jump_at or not ai.fighter._can_jump():
		return false
	var state: String = ai.fighter.state_name
	if not cancel_dodge and state != FighterAI.STATE_IDLE and state != FighterAI.STATE_RUN \
			and state != FighterAI.STATE_JUMP and state != FighterAI.STATE_HIT:
		return false
	var pk: ParkourController = ai.fighter.parkour
	ai.fighter._virtual_jump_pending = true
	if not is_instance_valid(pk) or not pk.is_busy():
		ai.fighter._buffer_action(FighterAI.STATE_JUMP, Vector3.ZERO)
	ai._jump_at = ai._clock + 0.7
	return true

static func tick_stuck_and_jump(ai: FighterAI, delta: float, busy: bool) -> void:
	if busy or not ai._want_moving or not ai.fighter.is_on_floor() or ai.pause_timer > 0.0 or ai.slide_timer > 0.0:
		ai._stuck_timer = 0.0
		return
	if ai._stuck_timer <= 0.0:
		ai._stuck_pos = ai.fighter.global_position
	ai._stuck_timer += delta
	if ai._stuck_timer < 0.45:
		return
	ai._stuck_timer = 0.0
	var offset: Vector3 = ai.fighter.global_position - ai._stuck_pos
	if offset.x * offset.x + offset.z * offset.z >= 0.36 or ai._clash_active():
		return
	# 只有实测无进展才尝试换边，避免站桩施法、原地连招或被击飞后误判。
	if ai._dist_flat < FighterAI.REACH_LIGHT and ai._obstacle_strafe_timer <= 0.0 and ai._dist <= FighterAI.REACH_LIGHT:
		return
	ai._pickup_target = null
	ai._pickup_scan_at = ai._clock + 1.5
	ai._escape_pad = null
	ai._pursuit_until = 0.0
	ai._obstacle_strafe_timer = 0.0
	ai.strafe_dir = -ai.strafe_dir
	ai._begin_obstacle_strafe(NO_HINT)
	if not ai._enemy_closed_barrier_active():
		request_jump(ai)

static func _stable_target(foe: FighterController) -> bool:
	return foe.is_on_floor() or foe.state_name == FighterAI.STATE_CLIMB or foe.state_name == FighterAI.STATE_MANTLE

static func high_target(ai: FighterAI) -> bool:
	return is_instance_valid(ai._op) and ai._op.global_position.y - ai.fighter.global_position.y > HEIGHT_GAP and _stable_target(ai._op)

# 只追稳固高台，不追普通跳跃的瞬时高度。输入走控制器的跳跃缓冲和空闪配额。
static func pursue_height(ai: FighterAI) -> void:
	var state: String = ai.fighter.state_name
	if ai.fighter.overload_timer > 0.0 or (state != FighterAI.STATE_IDLE and state != FighterAI.STATE_RUN and state != FighterAI.STATE_JUMP):
		return
	var rise: float = ai._op.global_position.y - ai.fighter.global_position.y
	if ai.difficulty >= 2 and rise > HEIGHT_GAP and ai._dist_flat < FighterAI.FACE_HUG:
		ai.fighter.wish_dir = ai._dir
	if ai.fighter.is_on_floor():
		if rise > HEIGHT_GAP and request_jump(ai):
			ai._jump_at = ai._clock + 0.28
		return
	if ai.difficulty < 2 or ai.fighter.state_name != FighterAI.STATE_JUMP or not ai._op.is_on_floor():
		return
	if rise > 0.85 and ai.fighter.velocity.y <= 1.2 and ai.fighter.velocity.y >= -4.0 and ai.fighter.jumps_left > 0:
		request_jump(ai)
	elif rise >= -1.5 and rise <= 0.85 and ai._dist_flat > 4.5 and ai.fighter.air_dashes_left > 0 \
			and ai._dodge_lock <= 0.0 and not ai._cornered() and ai._dash_path_clear(ai._dir):
		if ai.fighter.try_dodge(ai._dir):
			ai._dodge_lock = FighterAI.DODGE_LOCK[ai.difficulty]
			ai.fighter.wish_dir = Vector3.ZERO

# 只锁定一次目标，保持当前朝向，风柱自动起跳后立即恢复常规移动。
static func try_pad_escape(ai: FighterAI, delta: float, recovered: bool) -> bool:
	if not ai.fighter.is_on_floor() or ai.fighter.velocity.y > 0.0:
		ai._escape_pad = null
		return false
	if ai._clock >= ai._pad_until \
			or (is_instance_valid(ai._escape_pad) and (ai._escape_pad.is_queued_for_deletion() or not ai._escape_pad.is_inside_tree())):
		ai._escape_pad = null
	if not is_instance_valid(ai._escape_pad):
		if ai._clock < ai._pad_ready_at:
			return false
		if not is_instance_valid(ai.fighter.arena_ref):
			return false
		var pos: Vector3 = ai.fighter.global_position
		var surrounded: bool = not ai._breakaway.is_zero_approx()
		var low_recovery: bool = recovered and ai.fighter.hp < ai.fighter.max_hp * 0.35
		var pursue: bool = not surrounded and ai._dist_flat > 5.5 and high_target(ai)
		if not surrounded and not low_recovery and not pursue:
			var inner: float = ai._arena_radius() - 3.5
			if inner >= 0.0 and pos.x * pos.x + pos.z * pos.z <= inner * inner:
				return false
		if ai._clash_active() or ai._opponent_domain_active() or ai._opponent_execute():
			return false
		ai._pad_ready_at = ai._clock + 0.25
		var builder: ArenaBuilder = ai.fighter.arena_ref.get("arena_builder") as ArenaBuilder
		if not is_instance_valid(builder):
			return false
		var best_sq: float = 9.0 * 9.0 if pursue else 6.5 * 6.5
		for pad: StageProps.UpdraftPad in builder.jump_pads:
			if not is_instance_valid(pad) or pad.is_queued_for_deletion() or not pad.is_inside_tree():
				continue
			var offset: Vector3 = pad.global_position - pos
			var dist_sq: float = offset.length_squared()
			if not is_finite(dist_sq) or dist_sq > best_sq or absf(offset.y) > 1.0:
				continue
			if surrounded and offset.normalized().dot(ai._breakaway) < 0.45:
				continue
			if pursue and (offset.dot(ai._dir) < 0.5 \
					or sqrt(dist_sq) + pad.global_position.distance_to(ai._op.global_position) > ai._dist + 3.5):
				continue
			if not ai.fighter.test_move(ai.fighter.global_transform, Vector3(offset.x, 0.0, offset.z)):
				best_sq = dist_sq
				ai._escape_pad = pad
		if not is_instance_valid(ai._escape_pad):
			return false
		ai._pad_ready_at = ai._clock + 4.5
		ai._pad_until = ai._clock + (1.35 if pursue else 1.0)
		ai.combo_left = 0
		ai.slide_timer = 0.0
		ai.move_mode = FighterAI.MOVE_APPROACH
	elif ai._clash_active() or ai._opponent_domain_active() or ai._opponent_execute():
		ai._escape_pad = null
		return false

	var direction: Vector3 = ai._escape_pad.global_position - ai.fighter.global_position
	direction.y = 0.0
	if not direction.is_finite() or direction.length_squared() < 0.25 \
			or (not ai._breakaway.is_zero_approx() and direction.dot(ai._breakaway) <= 0.0):
		ai._escape_pad = null
		return false
	var speed: float = ai.fighter.move_speed * FighterAI.SPEED_MUL[ai.difficulty]
	if ai.fighter.overload_timer > 0.0:
		speed *= 0.32
	direction = direction.normalized()
	var target: Vector3 = direction * speed
	ai._want_moving = true
	ai.fighter.wish_dir = direction
	var blend: float = minf(1.0, delta * 14.0)
	ai.fighter.velocity.x = lerpf(ai.fighter.velocity.x, target.x, blend)
	ai.fighter.velocity.z = lerpf(ai.fighter.velocity.z, target.z, blend)
	ai._play(FighterAI.ANIM_RUN, 0.12, 1.3 * speed / maxf(ai.fighter.move_speed, 1.0))
	return true
