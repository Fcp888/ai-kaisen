extends RefCounted
## 测量实际速度和转向，用弹簧驱动模型根节点。姿态只写入 model_root，不改变碰撞体。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const LANDING_SQUASH_TIME := 0.12
const MIN_STRETCH := -0.055
const MAX_STRETCH := 0.045

# 结算和回合介绍期间物理帧可能暂停，不能等下一帧再回正。
static func reset_visual_pose(fighter: FighterController) -> void:
	if is_instance_valid(fighter.model_root):
		fighter.model_root.transform = Transform3D.IDENTITY
	fighter._breath_phase = float(fighter.fighter_slot) * 1.37
	fighter._coast_left = 0.0
	fighter._coast_velocity = Vector3.ZERO
	fighter.spring_pitch = 0.0
	fighter.spring_pitch_vel = 0.0
	fighter.spring_roll = 0.0
	fighter.spring_roll_vel = 0.0
	fighter.spring_y = 0.0
	fighter.spring_y_vel = 0.0
	fighter.spring_stretch = 0.0
	fighter.spring_stretch_vel = 0.0
	fighter.spring_yaw = 0.0
	fighter.spring_yaw_vel = 0.0
	fighter.takeoff_timer = 0.0
	fighter.landing_timer = 0.0
	fighter.landing_impact = 0.0
	fighter.dodge_recovery_timer = 0.0

static func measure_motion(fighter: FighterController, dt: float) -> void:
	var flat: Vector3 = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	# AI 和联机镜像不走玩家的制动分支。只记录收步姿态，不写制动计时或速度。
	if fighter.is_ai or not fighter.is_local_player:
		fighter._coast_left = maxf(0.0, fighter._coast_left - dt)
		if fighter.anim_cur != "Idle":
			fighter._coast_left = 0.0
		elif (fighter._coast_left <= 0.0 and fighter.prev_flat_vel.length() > 4.2
				and fighter.prev_flat_vel.length() - flat.length() > 12.0 * dt):
			fighter._coast_velocity = fighter.prev_flat_vel
			fighter._coast_left = fighter.brake_duration
	fighter.measured_accel = (flat - fighter.prev_flat_vel) / dt
	fighter.yaw_velocity = wrapf(fighter.rotation.y - fighter.prev_yaw, -PI, PI) / dt
	fighter.prev_flat_vel = flat
	fighter.prev_yaw = fighter.rotation.y

static func spring_step(value: float, vel: float, target: float, frequency: float, damping: float, dt: float) -> Vector2:
	if not is_finite(value) or not is_finite(vel) or not is_finite(target):
		return Vector2.ZERO
	# 欠阻尼弹簧的解析解。低帧率、顿帧和慢放下都按实际 dt 推进。
	var decay: float = frequency * damping
	var omega: float = frequency * sqrt(1.0 - damping * damping)
	var offset: float = value - target
	var envelope: float = exp(-decay * dt)
	var c: float = cos(omega * dt)
	var s: float = sin(omega * dt) / omega
	return Vector2(
		target + envelope * (offset * c + (vel + decay * offset) * s),
		envelope * (vel * c - (decay * vel + frequency * frequency * offset) * s)
	)

static func brake_strength(fighter: FighterController, speed: float) -> float:
	# 闪避自身已有收势，尾速触发的刹车只补少量惯性。
	var weight: float = 1.0 - 0.7 * smoothstep(0.0, 0.10, fighter.dodge_recovery_timer)
	return clampf(speed / maxf(fighter.move_speed, 1.0), 0.0, 1.05) * weight

static func update_procedural_body_lean(fighter: FighterController, dt: float) -> void:
	if not is_instance_valid(fighter.model_root) or fighter.is_dead or fighter.state_name in ["ko", "victory"]:
		return
	if not is_finite(dt) or dt <= 0.0:
		return
	var to_local_space: Basis = fighter.global_basis.transposed()
	var moving: bool = fighter.state_name in ["idle", "run"]
	var braking: bool = moving and (fighter.brake_timer > 0.0 or fighter._coast_left > 0.0)
	var target_pitch: float = 0.0
	var target_roll: float = 0.0
	var target_yaw: float = 0.0
	var target_y: float = 0.0
	var target_stretch: float = 0.0
	fighter._breath_phase = fposmod(fighter._breath_phase + dt * 1.85, TAU)

	if braking:
		# 刹车瞬间沿原速度前弓，隔离反向加速度，压低重心后才向反方向卸力。
		var left: float = fighter.brake_timer if fighter.brake_timer > 0.0 else fighter._coast_left
		var motion: Vector3 = fighter.brake_dir * fighter.brake_speed if fighter.brake_timer > 0.0 else fighter._coast_velocity
		var direction: Vector3 = to_local_space * fighter._unit_or(motion, Vector3.FORWARD)
		var strength: float = brake_strength(fighter, motion.length())
		var q: float = clampf(1.0 - left / maxf(fighter.brake_duration, 0.01), 0.0, 1.0)
		var release: float = smoothstep(0.38, 0.72, q)
		var bow: float = smoothstep(0.0, 0.20, q) * (1.0 - release)
		var rebound: float = release * (1.0 - smoothstep(0.72, 1.0, q))
		var lean: float = (0.035 * (1.0 - release) + 0.075 * bow - 0.035 * rebound) * strength
		target_pitch = direction.z * lean - absf(direction.x) * bow * 0.022 * strength
		target_roll = -direction.x * lean * 0.68
		target_y = -0.015 * bow * strength
		target_stretch = (-0.04 * bow + 0.008 * rebound) * strength
		if fighter.brake_timer > 0.0 and q > 0.42 and not fighter.brake_dust_done:
			fighter.brake_dust_done = true
			fighter._spawn_dust(fighter.global_position + Vector3(0, 0.06, 0), fighter._character_accent(), 0.85)
	elif moving or fighter.state_name == "jump":
		# 本地 -Z 向前，+X 向右。匀速横移也有侧倾，压弯随转速和跑速共同变化。
		var local_v: Vector3 = (to_local_space * Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
				/ maxf(fighter.move_speed, 1.0)).limit_length(1.25)
		var accel: Vector3 = (to_local_space * fighter.measured_accel / 38.0).limit_length(1.25)
		var speed: float = local_v.length()
		var bank: float = clampf(fighter.yaw_velocity * 0.013, -0.08, 0.08) * smoothstep(0.08, 0.85, speed)
		var weight: float = 1.0 if moving else 0.40
		target_pitch = (local_v.z * 0.045 + accel.z * 0.05) * weight
		target_roll = clampf(bank - local_v.x * 0.06 - accel.x * 0.035, -0.13, 0.13) * weight
		if moving and speed < 0.25:
			# 原跑步动画已有脚步起伏，额外呼吸只在静止时渐入。
			var breath: float = sin(fighter._breath_phase) * (1.0 - smoothstep(0.0, 0.25, speed))
			target_y = breath * 0.003
			target_stretch = breath * 0.004
			target_pitch -= breath * 0.006
	elif fighter.state_name == "dodge":
		var p: float = clampf(fighter.dodge_elapsed / maxf(fighter.dodge_duration, 0.01), 0.0, 1.0)
		var dash: Vector3 = to_local_space * fighter.dodge_dir
		var drive: float = 1.0 - smoothstep(0.42, 1.0, p)
		target_pitch = -0.03 + 0.11 * dash.z * drive
		target_roll = -dash.x * 0.105 * drive
		target_yaw = -dash.x * 0.075 * drive
		target_y = -0.023 * drive
		target_stretch = -0.04 * drive
	elif fighter.state_name == "attack":
		var p: float = clampf(fighter.attack_elapsed / maxf(fighter.attack_duration, 0.01), 0.0, 1.0)
		# 弹簧有滞后，送肩和拧腰需略早于拳脚伸直。各段尾部均连续回到零。
		var wind: float = smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.14, 0.30, p))
		var strike: float = smoothstep(0.14, 0.32, p) * (1.0 - smoothstep(0.42, 0.90, p))
		target_stretch = -0.045 * wind + 0.025 * strike
		match fighter.attack_step:
			1:
				target_pitch = 0.09 * wind - 0.21 * strike
				target_yaw = 0.24 * wind - 0.32 * strike
			2:
				target_pitch = 0.12 * wind - 0.26 * strike
				target_yaw = -0.31 * wind + 0.40 * strike
				target_y = -0.035 * wind
			3:
				target_pitch = 0.08 * wind - 0.20 * strike
				target_yaw = -0.60 * wind + 0.72 * strike
				target_roll = -0.11 * wind + 0.16 * strike
			4:
				var turn: float = smoothstep(0.24, 0.65, p)
				var lift: float = sin(turn * PI)
				var settle: float = smoothstep(0.56, 0.72, p) * (1.0 - smoothstep(0.72, 1.0, p))
				# 原片已转胯，根节点仅随出腿小幅摆动。Gemini 自带旋踢。
				if fighter.char_id != CombatIds.CHAR_GEMINI:
					target_yaw = 0.22 * strike
				target_pitch = 0.10 * wind - 0.19 * lift - 0.09 * settle
				target_roll = 0.21 * lift
				target_y = -0.055 * wind + 0.10 * lift - 0.045 * settle
				target_stretch = -0.045 * wind + 0.03 * lift - 0.04 * settle
	elif fighter.state_name == "cast":
		if not fighter.cast_fired:
			var charge: float = smoothstep(0.0, maxf(fighter.cast_release_at, 0.01), fighter.cast_elapsed)
			target_pitch = 0.07 * charge
			target_y = (0.055 if fighter.cast_slot == CombatIds.SLOT_F else 0.02) * charge
			target_stretch = -0.02 * charge
			target_yaw = -0.09 * charge
		else:
			var q: float = clampf((fighter.cast_elapsed - fighter.cast_release_at)
					/ maxf(fighter.cast_duration - fighter.cast_release_at, 0.01), 0.0, 1.0)
			var follow: float = 1.0 - smoothstep(0.08, 0.67, q)
			var recoil: float = smoothstep(0.27, 0.65, q) * (1.0 - smoothstep(0.65, 1.0, q))
			target_pitch = -0.12 * follow + 0.035 * recoil
			target_y = (0.045 if fighter.cast_slot == CombatIds.SLOT_F else 0.02) * (1.0 - smoothstep(0.0, 1.0, q))
			target_stretch = 0.018 * follow
			target_yaw = 0.11 * follow
	elif fighter.hitstun_timer > 0.0:
		var local_hit: Vector3 = to_local_space * fighter.hit_direction
		var p: float = 1.0 - clampf(fighter.hitstun_timer / maxf(fighter.hitstun_duration, 0.01), 0.0, 1.0)
		# 受击持续后仰幅度按 hit_kind 差异化：重击/挑空/冲击波更大幅度，弹幕/灼烧轻微。
		var lean_scale: float = 1.0
		if fighter._skeleton_rig != null:
			var kind: String = str(fighter._skeleton_rig.get("_hit_kind"))
			if not kind.is_empty():
				lean_scale = float(Feel.get_hit_kind_profile(kind).get("lean", 1.0))
		var recoil: float = (0.20 if fighter.hitstun_duration > 0.3 else 0.145) * lean_scale * (1.0 - smoothstep(0.04, 0.85, p))
		target_pitch = (0.5 if local_hit.is_zero_approx() else local_hit.z) * recoil
		target_roll = -local_hit.x * recoil
		target_yaw = local_hit.x * recoil * 0.52
		target_stretch = -0.045 * lean_scale * (1.0 - p)

	if moving and fighter.landing_timer > 0.0:
		var absorb: float = fighter.landing_impact * smoothstep(0.08, FighterController.LANDING_TIME, fighter.landing_timer)
		target_pitch -= 0.05 * absorb
		target_y -= 0.012 * absorb
	if moving and fighter.dodge_recovery_timer > 0.0:
		var dash: Vector3 = to_local_space * fighter.dodge_dir
		var release: float = smoothstep(0.0, 0.22, fighter.dodge_recovery_timer)
		target_yaw += dash.x * 0.065 * release
		target_roll += dash.x * 0.045 * release
		target_pitch -= dash.z * 0.03 * release
	if fighter.lock_on and fighter.state_name in ["idle", "run", "jump", "dodge"] and is_instance_valid(fighter.opponent):
		var to_op: Vector3 = fighter.opponent.global_position - fighter.global_position
		if Vector2(to_op.x, to_op.z).length_squared() > 0.04:
			var rel_ang: float = wrapf(atan2(-to_op.x, -to_op.z) - fighter.rotation.y, -PI, PI)
			target_yaw += clampf(rel_ang * 0.45, -0.28, 0.28)

	var damping: float = 0.62 if braking else 0.76
	apply_body_pose(fighter, Vector3(target_pitch, target_yaw, target_roll), target_y, target_stretch, damping, dt)

static func apply_body_pose(fighter: FighterController, angles: Vector3, lift: float,
		stretch: float, damping: float, dt: float) -> void:
	var frequency: float = 24.0 if fighter.state_name in ["attack", "cast", "hit", "dodge"] else 18.0
	var result: Vector2 = spring_step(fighter.spring_pitch, fighter.spring_pitch_vel, angles.x, frequency, damping, dt)
	fighter.spring_pitch = clampf(result.x, -0.45, 0.45)
	fighter.spring_pitch_vel = result.y
	result = spring_step(fighter.spring_roll, fighter.spring_roll_vel, angles.z, frequency, damping, dt)
	fighter.spring_roll = clampf(result.x, -0.34, 0.34)
	fighter.spring_roll_vel = result.y
	result = spring_step(fighter.spring_yaw, fighter.spring_yaw_vel, angles.y, frequency, 0.78, dt)
	fighter.spring_yaw = result.x
	fighter.spring_yaw_vel = result.y
	result = spring_step(fighter.spring_y, fighter.spring_y_vel, lift, 22.0, damping, dt)
	fighter.spring_y = clampf(result.x, -0.08, 0.32)
	fighter.spring_y_vel = result.y
	result = spring_step(fighter.spring_stretch, fighter.spring_stretch_vel, stretch, 27.0, 0.80, dt)
	fighter.spring_stretch = clampf(result.x, MIN_STRETCH, MAX_STRETCH)
	fighter.spring_stretch_vel = result.y

	# 跳跃和着地直接控制接触帧的比例，避免和受击弹簧相乘后过度压扁。
	var shape: float = fighter.spring_stretch
	if fighter.takeoff_timer > 0.0 and fighter.state_name in ["idle", "run", "jump"]:
		shape = lerpf(shape, MAX_STRETCH, smoothstep(0.04, FighterController.TAKEOFF_TIME - 0.02, fighter.takeoff_timer))
	elif fighter.landing_timer > FighterController.LANDING_TIME - LANDING_SQUASH_TIME:
		var age: float = FighterController.LANDING_TIME - fighter.landing_timer
		var impact: float = minf(1.0, fighter.landing_impact * 15.0 / 5.5)
		var rebound: float = smoothstep(0.045, 0.09, age) * (1.0 - smoothstep(0.09, LANDING_SQUASH_TIME, age))
		shape = lerpf(MIN_STRETCH * impact, shape, smoothstep(0.0, 0.09, age)) + 0.006 * impact * rebound
	shape = clampf(shape, MIN_STRETCH, MAX_STRETCH)
	var width: float = 1.0 - shape * (2.0 / 3.0)
	var tilt: Basis = Basis.from_euler(Vector3(fighter.spring_pitch, fighter.spring_yaw, fighter.spring_roll))
	var pose: Transform3D = Transform3D(tilt * Basis.from_scale(Vector3(width, 1.0 + shape, width)),
			Vector3.UP * fighter.spring_y)
	if pose.is_finite():
		fighter.model_root.transform = pose
	else:
		reset_visual_pose(fighter)
