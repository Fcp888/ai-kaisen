extends RefCounted
## 攀爬期间交还速度控制权。追高、脱困和风柱借力沿用角色的跳跃与闪避配额。

static func is_busy(fighter: FighterController) -> bool:
	if fighter == null or not is_instance_valid(fighter):
		return false
	var pk: ParkourController = fighter.parkour
	if not is_instance_valid(pk):
		return false
	return pk.is_climbing or pk.is_mantling

static func tick_parkour_traversal(ai: FighterAI) -> void:
	ai.combo_left = 0
	ai.pause_timer = 0.0
	ai.slide_timer = 0.0
	ai._want_moving = false
	ai._stuck_timer = 0.0
	ai._stuck_pos = ai.fighter.global_position
	ai.think_timer = maxf(ai.think_timer, 0.10)
	var pk: ParkourController = ai.fighter.parkour
	if is_instance_valid(pk) and pk.is_climbing:
		var wn: Vector3 = pk.wall_normal
		var into := Vector3(-wn.x, 0.0, -wn.z).normalized()
		var to_op := Vector3(ai._dir.x, 0.0, ai._dir.z).normalized()
		if into.length_squared() < 0.01:
			into = -to_op if to_op.length_squared() > 0.01 else Vector3.FORWARD
		# wish_dir 指向墙内（ParkourController 据此持续攀岩与横向微调），绝不朝外触发松手下墙。
		ai.fighter.wish_dir = to_op if to_op.dot(into) > 0.45 else into
	else:
		ai.fighter.wish_dir = Vector3.ZERO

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
	if not cancel_dodge and ai.fighter.state_name not in [FighterAI.STATE_IDLE, FighterAI.STATE_RUN, FighterAI.STATE_JUMP, FighterAI.STATE_HIT]:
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
	var offset := ai.fighter.global_position - ai._stuck_pos
	if Vector2(offset.x, offset.z).length() >= 0.6 or ai._clash_active():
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
	ai._begin_obstacle_strafe({})
	if not ai._enemy_closed_barrier_active():
		request_jump(ai)

static func high_target(ai: FighterAI) -> bool:
	return ai._op.global_position.y - ai.fighter.global_position.y > 1.8 \
			and (ai._op.is_on_floor() or ai._op.state_name in [FighterAI.STATE_CLIMB, FighterAI.STATE_MANTLE])

# 只追稳固高台，不追普通跳跃的瞬时高度。输入走控制器的跳跃缓冲和空闪配额。
static func pursue_height(ai: FighterAI) -> void:
	if ai.fighter.overload_timer > 0.0 \
			or ai.fighter.state_name not in [FighterAI.STATE_IDLE, FighterAI.STATE_RUN, FighterAI.STATE_JUMP]:
		return
	var rise := ai._op.global_position.y - ai.fighter.global_position.y
	if ai.fighter.is_on_floor():
		if rise > 1.8 and request_jump(ai):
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
	if not ai.fighter.is_on_floor() or ai.fighter.velocity.y > 0.0 or ai._clock >= ai._pad_until \
			or (is_instance_valid(ai._escape_pad) and (ai._escape_pad.is_queued_for_deletion() or not ai._escape_pad.is_inside_tree())):
		ai._escape_pad = null
	if not is_instance_valid(ai._escape_pad):
		if ai._clock < ai._pad_ready_at or not ai.fighter.is_on_floor() or ai.fighter.velocity.y > 0.0:
			return false
		if not is_instance_valid(ai.fighter.arena_ref):
			return false
		var builder := ai.fighter.arena_ref.get("arena_builder") as ArenaBuilder
		if not is_instance_valid(builder):
			return false
		var pos: Vector3 = ai.fighter.global_position
		var surrounded: bool = not ai._breakaway.is_zero_approx()
		var low_recovery: bool = recovered and ai.fighter.hp < ai.fighter.max_hp * 0.35
		var pursue: bool = not surrounded and high_target(ai) and ai._dist_flat > 5.5
		if not surrounded and not low_recovery and not pursue and Vector2(pos.x, pos.z).length() <= ai._arena_radius() - 3.5:
			return false
		if ai._clash_active() or ai._opponent_domain_active() or ai._opponent_execute():
			return false
		ai._pad_ready_at = ai._clock + 0.25
		var best_sq: float = 9.0 * 9.0 if pursue else 6.5 * 6.5
		for pad in builder.get_updraft_pads():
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

	var direction := ai._escape_pad.global_position - ai.fighter.global_position
	direction.y = 0.0
	if not direction.is_finite() or direction.length_squared() < 0.25 \
			or (not ai._breakaway.is_zero_approx() and direction.dot(ai._breakaway) <= 0.0):
		ai._escape_pad = null
		return false
	var speed := ai.fighter.move_speed * FighterAI.SPEED_MUL[ai.difficulty]
	if ai.fighter.overload_timer > 0.0:
		speed *= 0.32
	var target := direction.normalized() * speed
	ai._want_moving = true
	ai.fighter.wish_dir = direction.normalized()
	var blend := minf(1.0, delta * 14.0)
	ai.fighter.velocity.x = lerpf(ai.fighter.velocity.x, target.x, blend)
	ai.fighter.velocity.z = lerpf(ai.fighter.velocity.z, target.z, blend)
	ai._play(FighterAI.ANIM_RUN, 0.12, 1.3 * speed / maxf(ai.fighter.move_speed, 1.0))
	return true
