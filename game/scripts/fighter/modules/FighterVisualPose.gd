extends RefCounted
## 测量实际速度和转向，用弹簧驱动模型根节点。姿态只写入 model_root，不改变碰撞体。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HitPose = preload("res://scripts/fighter/modules/HitReactionPose.gd")
const LANDING_SQUASH_TIME := 0.12
const MIN_STRETCH := -0.055
const MAX_STRETCH := 0.045

# 角度均为模型局部弧度。原片已有手势与步幅，根节点只补重心和朝向。
# stride 依次为满速前倾、转向增益、着地压缩。DeepSeek 在名册中的 ID 为 whale。
const STYLES := {
	CombatIds.CHAR_CHATGPT: { # 指挥，抬胸、指向、定住
		"idle_rate": 0.82, "poise": Vector3(0.012, -0.060, 0.012),
		"stride": Vector3(0.068, 0.93, 0.86), "hang": Vector3(0.035, -0.062, 0.018),
		"guard": Vector3(-0.047, 0.105, -0.018), "intro": "Skill_Q",
		"win": Vector3(0.042, -0.145, 0.023), "win_rate": 0.90,
	},
	CombatIds.CHAR_CLAUDE: { # 术士，侧身展开、缓收
		"idle_rate": 0.73, "poise": Vector3(0.002, 0.095, -0.020),
		"stride": Vector3(0.054, 0.78, 0.72), "hang": Vector3(0.054, 0.10, -0.035),
		"guard": Vector3(-0.032, -0.162, 0.025), "intro": "Domain_Pose",
		"win": Vector3(0.020, 0.205, -0.040), "win_rate": 0.74,
	},
	CombatIds.CHAR_GEMINI: { # 轻盈腾身，偏轴起落
		"idle_rate": 1.09, "poise": Vector3(-0.022, 0.055, 0.032),
		"stride": Vector3(0.104, 1.22, 0.79), "hang": Vector3(-0.058, 0.155, 0.085),
		"guard": Vector3(-0.082, 0.185, 0.045), "intro": "Skill_E",
		"win": Vector3(-0.026, 0.092, 0.068), "win_rate": 1.12,
	},
	CombatIds.CHAR_WHALE: { # 低重心蓄力，转肩回望
		"idle_rate": 0.94, "poise": Vector3(-0.036, -0.105, -0.025),
		"stride": Vector3(0.088, 1.06, 1.00), "hang": Vector3(-0.030, -0.115, -0.060),
		"guard": Vector3(-0.105, -0.110, -0.035), "intro": "Skill_R",
		"win": Vector3(0.062, -0.215, -0.055), "win_rate": 1.02,
	},
}

static func style_for(char_id: String) -> Dictionary:
	if char_id == "deepseek":
		return STYLES[CombatIds.CHAR_WHALE]
	return STYLES.get(char_id, STYLES[CombatIds.CHAR_CHATGPT])

# 这里仅采样开场的重心曲线。物理暂停时由回合时钟推进，跳过倒计时也能精确归零。
static func intro_pose(fighter: FighterController, progress: float) -> void:
	if not is_instance_valid(fighter.model_root) or fighter.is_dead or not is_finite(progress):
		return
	var style := style_for(fighter.char_id)
	var guard: Vector3 = style.guard
	var open: Vector3 = style.win
	var gather := smoothstep(0.0, 0.18, progress) * (1.0 - smoothstep(0.18, 0.38, progress))
	var reveal := smoothstep(0.16, 0.43, progress) * (1.0 - smoothstep(0.47, 0.77, progress))
	var settle := smoothstep(0.50, 0.74, progress) * (1.0 - smoothstep(0.76, 1.0, progress))
	var angles := guard * (gather + 0.72 * settle) + open * reveal
	var lift := -0.012 * gather
	match fighter.char_id:
		CombatIds.CHAR_GEMINI:
			angles.z += 0.085 * (reveal - settle)
			lift += 0.065 * reveal
		CombatIds.CHAR_CLAUDE:
			lift += 0.030 * reveal
		CombatIds.CHAR_WHALE, "deepseek":
			angles.y += 0.14 * (gather - settle)
		_:
			angles.x -= 0.070 * settle
	fighter.model_root.transform = Transform3D(Basis.from_euler(angles), Vector3.UP * lift)

static func victory_pose(fighter: FighterController) -> void:
	if fighter.is_dead or fighter.state_name != "victory" or not is_instance_valid(fighter.model_root):
		return
	# Victory 自带逐角色循环。保留站姿偏角，不需要在结算页继续驱动物理或挂循环 Tween。
	var angles: Vector3 = style_for(fighter.char_id).win
	fighter.model_root.transform = Transform3D(Basis.from_euler(angles), Vector3.ZERO)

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
	if not is_finite(dt) or dt <= 0.0 or not flat.is_finite() or not is_finite(fighter.rotation.y):
		fighter.measured_accel = Vector3.ZERO
		fighter.yaw_velocity = 0.0
		return
	if not fighter.prev_flat_vel.is_finite():
		fighter.prev_flat_vel = flat
	if not is_finite(fighter.prev_yaw):
		fighter.prev_yaw = fighter.rotation.y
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
	if not is_finite(dt) or dt <= 0.0 or not is_finite(frequency) or frequency <= 0.0 or not is_finite(damping):
		return Vector2(value, vel)
	# 临界阻尼时 sin(ωt)/ω 的极限为 t，避免慢帧和快速取消时出现 0/0。
	damping = clampf(damping, 0.0, 1.0)
	var decay: float = frequency * damping
	var omega: float = frequency * sqrt(1.0 - damping * damping)
	var offset: float = value - target
	var envelope: float = exp(-decay * dt)
	var c: float = cos(omega * dt)
	var s: float = sin(omega * dt) / omega if omega > 0.00001 else dt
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
	var style := style_for(fighter.char_id)
	var stride: Vector3 = style.stride
	var to_local_space: Basis = fighter.global_basis.transposed()
	var moving: bool = fighter.state_name in ["idle", "run", "guard", "block"]
	# 远端只同步动作片和位置，未必会把 state_name 置为 jump。
	var in_air: bool = fighter.state_name == "jump" or (moving and fighter.anim_cur in ["Jump_Rise", "Jump_Air", "Wall_Jump"]
			and fighter.landing_timer <= 0.0)
	moving = moving and not in_air
	var braking: bool = moving and (fighter.brake_timer > 0.0 or fighter._coast_left > 0.0)
	var target_pitch: float = 0.0
	var target_roll: float = 0.0
	var target_yaw: float = 0.0
	var target_y: float = 0.0
	var target_stretch: float = 0.0
	var pose_limits: Dictionary = {}
	var hit_pose_key: String = HitPose.resolve_active_key(fighter)
	if not is_finite(fighter._breath_phase):
		fighter._breath_phase = 0.0
	# 两个 1.6s 的原片循环构成一次深呼吸，重心比肩部晚半拍。
	fighter._breath_phase = fposmod(fighter._breath_phase + dt * (PI / 1.6) * float(style.idle_rate), TAU)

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
	elif moving or in_air:
		# 本地 -Z 向前，+X 向右。匀速横移也有侧倾，压弯随转速和跑速共同变化。
		var local_v: Vector3 = (to_local_space * Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
				/ maxf(fighter.move_speed, 1.0)).limit_length(1.25)
		var accel: Vector3 = (to_local_space * fighter.measured_accel / 38.0).limit_length(1.25)
		var speed: float = local_v.length()
		var bank: float = clampf(fighter.yaw_velocity * 0.014, -0.096, 0.096) * smoothstep(0.08, 0.85, speed)
		var weight: float = 1.0 if moving else 0.40
		var forward_lean := stride.x if local_v.z < 0.0 else 0.045
		target_pitch = (local_v.z * forward_lean + accel.z * 0.05) * weight
		target_roll = clampf(bank * stride.y - local_v.x * 0.06 - accel.x * 0.035, -0.14, 0.14) * weight
		if in_air:
			# 按竖直速度连续衔接腾起、滞空与预备落地。二段跳直接从当前姿态回到上升段。
			var ascent := smoothstep(0.0, fighter.jump_velocity, fighter.velocity.y)
			var fall := smoothstep(0.0, 12.0, -fighter.velocity.y)
			var hang := 1.0 - ascent - fall
			var air_pose: Vector3 = style.hang
			target_pitch += air_pose.x * hang + 0.035 * ascent - 0.074 * fall
			target_roll += air_pose.z * hang
			target_yaw = air_pose.y * (hang + 0.35 * ascent)
			target_y = 0.018 * hang
			target_stretch = 0.014 * ascent - 0.012 * fall
			if fighter.parkour != null and fighter.parkour.get_recommended_anim() == "Wall_Jump":
				# 蹬墙起跳：前段利落收膝蓄势偏转，中后段向上舒展切入滞空弧线。
				var wj_p: float = clampf(1.0 - fighter.parkour._wall_jump_anim_timer / 0.34, 0.0, 1.0)
				var tuck: float = smoothstep(0.0, 0.16, wj_p) * (1.0 - smoothstep(0.22, 0.58, wj_p))
				var extend: float = smoothstep(0.18, 0.44, wj_p) * (1.0 - smoothstep(0.64, 1.0, wj_p))
				var twist_sign: float = 1.0 if (fighter.parkour.wall_jump_count % 2 == 1) else -1.0
				target_pitch += -0.115 * tuck + 0.062 * extend
				target_yaw += twist_sign * (0.165 * tuck - 0.045 * extend)
				target_roll += -twist_sign * (0.085 * tuck + 0.045 * extend)
				target_y += 0.032 * tuck + 0.022 * extend
				target_stretch += -0.024 * tuck + 0.028 * extend
		else:
			var still := 1.0 - smoothstep(0.02, 0.36, speed)
			var guard := smoothstep(0.0, 0.16, fighter.shield_timer)
			if fighter.state_name in ["guard", "block"]:
				guard = 1.0
			var poise: Vector3 = style.poise
			var brace: Vector3 = style.guard
			var stance := poise.lerp(brace, guard) * still
			var breath := sin(fighter._breath_phase) * still * (1.0 - guard * 0.64)
			target_y = breath * 0.004 - still * guard * 0.013
			target_stretch = breath * 0.005 - still * guard * 0.016
			target_pitch += stance.x - breath * 0.008
			target_yaw = stance.y + cos(fighter._breath_phase) * still * poise.y * 0.22
			target_roll += stance.z + breath * poise.z * 0.24
	elif fighter.state_name == "climb":
		# 贴墙抓握滑降：触墙首瞬压重心卸力，随后自然撑墙前倾并随横移顺势偏肩。
		var slide_ratio: float = clampf(
			(fighter.parkour.wall_slide_speed / ParkourController.WALL_SLIDE_MAX_SPEED) if fighter.parkour != null else 0.5,
			0.0, 1.0
		)
		var grip_time: float = fighter.parkour.wall_grip_time if fighter.parkour != null else 0.2
		var catch_settle: float = 1.0 - smoothstep(0.0, 0.14, grip_time)
		var local_slide: Vector3 = to_local_space * Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
		var lat: float = clampf(local_slide.x / maxf(ParkourController.WALL_SLIDE_LATERAL_SPEED, 1.0), -1.0, 1.0)
		var grip_tension: float = sin(fighter._breath_phase * 2.2) * 0.007
		var poise_bias: Vector3 = style.poise
		target_pitch = -0.155 - 0.045 * slide_ratio - 0.028 * catch_settle + poise_bias.x * 0.35
		target_yaw = 0.095 - lat * 0.075 + poise_bias.y * 0.25
		target_roll = -0.062 - lat * 0.058 + poise_bias.z * 0.35
		target_y = -0.044 - 0.018 * catch_settle + grip_tension
		target_stretch = -0.030 - 0.010 * slide_ratio - 0.014 * catch_settle
	elif fighter.state_name == "mantle":
		var mp: float = clampf(
			(fighter.parkour.mantle_elapsed / maxf(fighter.parkour.mantle_duration, 0.01)) if fighter.parkour != null else 0.5,
			0.0, 1.0
		)
		var pull: float = 1.0 - smoothstep(0.35, 0.82, mp)
		target_pitch = -0.20 * pull - 0.07 * (1.0 - pull)
		target_y = 0.034 * pull + 0.010 * (1.0 - pull)
		target_stretch = -0.012 * (1.0 - smoothstep(0.0, 0.35, mp)) + 0.022 * smoothstep(0.25, 0.72, mp)
	elif fighter.state_name == "dodge":
		var p: float = clampf(fighter.dodge_elapsed / maxf(fighter.dodge_duration, 0.01), 0.0, 1.0)
		var dash: Vector3 = to_local_space * fighter.dodge_dir
		var drive: float = 1.0 - smoothstep(0.42, 1.0, p)
		target_pitch = -0.03 + 0.11 * dash.z * drive
		target_roll = -dash.x * 0.105 * drive
		target_yaw = -dash.x * 0.075 * drive
		var airborne := not fighter.is_on_floor() or fighter.takeoff_timer > 0.0
		target_y = (0.016 if airborne else -0.023) * drive
		target_stretch = (-0.014 if airborne else -0.04) * drive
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
	elif not hit_pose_key.is_empty():
		var local_hit: Vector3 = to_local_space * fighter.hit_direction
		var p: float = HitPose.resolve_progress(fighter, hit_pose_key)
		var lean_scale: float = 1.0
		if not fighter.last_hit_kind.is_empty():
			lean_scale = float(Feel.get_hit_kind_profile(fighter.last_hit_kind).get("lean", 1.0))
		elif fighter._skeleton_rig != null:
			var kind: String = str(fighter._skeleton_rig.get("_hit_kind"))
			if not kind.is_empty():
				lean_scale = float(Feel.get_hit_kind_profile(kind).get("lean", 1.0))
		var single_kd: bool = fighter.state_name == "hit" and not bool(fighter.get_meta(&"is_knockdown", false))
		var hit_pose: Dictionary = HitPose.compute_body_pose(hit_pose_key, local_hit, p,
				not fighter.is_on_floor(), fighter._breath_phase, lean_scale, single_kd)
		var h_angles: Vector3 = hit_pose["angles"]
		var h_offset: Vector3 = hit_pose["offset"]
		target_pitch = h_angles.x
		target_yaw = h_angles.y
		target_roll = h_angles.z
		target_y = h_offset.y
		target_stretch = float(hit_pose["stretch"])
		pose_limits = hit_pose

	if moving and fighter.landing_timer > 0.0:
		var absorb: float = fighter.landing_impact * stride.z * smoothstep(0.08, FighterController.LANDING_TIME, fighter.landing_timer)
		target_pitch -= 0.075 * absorb
		target_y -= 0.017 * absorb
		target_roll += absorb * float(style.poise.z)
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

	var damping: float = float(pose_limits["damping"]) if pose_limits.has("damping") else (
			0.62 if braking else (0.86 if in_air or fighter.state_name == "dodge" else (0.82 if fighter.state_name in ["climb", "mantle"] else 0.76)))
	apply_body_pose(fighter, Vector3(target_pitch, target_yaw, target_roll), target_y, target_stretch, damping, dt, pose_limits)

static func apply_body_pose(fighter: FighterController, angles: Vector3, lift: float,
		stretch: float, damping: float, dt: float, pose_limits: Dictionary = {}) -> void:
	if not is_instance_valid(fighter.model_root) or fighter.is_dead or fighter.state_name in ["ko", "victory"]:
		return
	var frequency: float = float(pose_limits.get("frequency",
			24.0 if fighter.state_name in ["attack", "cast", "hit", "dodge"] else 18.0))
	if not pose_limits.has("frequency"):
		if fighter.state_name == "climb" or fighter.state_name == "mantle":
			frequency = 22.0
		elif fighter.state_name == "jump" or fighter.takeoff_timer > 0.0 and fighter.state_name in ["idle", "run"]:
			frequency = 23.0
	var pitch_lim: float = float(pose_limits.get("pitch_limit", 0.45))
	var roll_lim: float = float(pose_limits.get("roll_limit", 0.34))
	var y_min: float = float(pose_limits.get("y_min", -0.08))
	var y_max: float = float(pose_limits.get("y_max", 0.32))
	var result: Vector2 = spring_step(fighter.spring_pitch, fighter.spring_pitch_vel, angles.x, frequency, damping, dt)
	fighter.spring_pitch = clampf(result.x, -pitch_lim, pitch_lim)
	fighter.spring_pitch_vel = result.y
	result = spring_step(fighter.spring_roll, fighter.spring_roll_vel, angles.z, frequency, damping, dt)
	fighter.spring_roll = clampf(result.x, -roll_lim, roll_lim)
	fighter.spring_roll_vel = result.y
	result = spring_step(fighter.spring_yaw, fighter.spring_yaw_vel, angles.y, frequency, 0.78, dt)
	fighter.spring_yaw = clampf(result.x, -0.85, 0.85)
	fighter.spring_yaw_vel = result.y
	result = spring_step(fighter.spring_y, fighter.spring_y_vel, lift, 22.0, damping, dt)
	fighter.spring_y = clampf(result.x, y_min, y_max)
	fighter.spring_y_vel = result.y
	result = spring_step(fighter.spring_stretch, fighter.spring_stretch_vel, stretch, 27.0, 0.80, dt)
	fighter.spring_stretch = clampf(result.x, MIN_STRETCH, MAX_STRETCH)
	fighter.spring_stretch_vel = result.y

	# 跳跃和着地直接控制接触帧的比例，避免和受击弹簧相乘后过度压扁。
	var shape: float = fighter.spring_stretch
	var travel := fighter.state_name in ["idle", "run", "jump"]
	if travel and fighter.takeoff_timer > 0.0:
		var rise := smoothstep(0.0, 0.045, FighterController.TAKEOFF_TIME - fighter.takeoff_timer)
		shape = lerpf(shape, MAX_STRETCH, rise * smoothstep(0.025, 0.14, fighter.takeoff_timer))
	elif travel and fighter.landing_timer > FighterController.LANDING_TIME - LANDING_SQUASH_TIME:
		var age: float = FighterController.LANDING_TIME - fighter.landing_timer
		# on_landed 已按 15 m/s 归一化。保留全量程，不能在扬尘阈值 5.5 m/s 就压满。
		var stride: Vector3 = style_for(fighter.char_id).stride
		var impact := sqrt(clampf(fighter.landing_impact, 0.0, 1.0)) * stride.z
		var rebound := smoothstep(0.04, 0.085, age) * (1.0 - smoothstep(0.085, LANDING_SQUASH_TIME, age))
		shape = lerpf(MIN_STRETCH * impact, shape, smoothstep(0.015, 0.082, age)) + 0.014 * impact * rebound
	shape = clampf(shape, MIN_STRETCH, MAX_STRETCH)
	var width: float = 1.0 - shape * (2.0 / 3.0)
	var tilt: Basis = Basis.from_euler(Vector3(fighter.spring_pitch, fighter.spring_yaw, fighter.spring_roll))
	var cur_origin: Vector3 = fighter.model_root.transform.origin
	var target_off: Vector3 = pose_limits.get("offset", Vector3.ZERO)
	var xz_alpha: float = 1.0 - exp(-22.0 * dt)
	var off_x: float = lerpf(cur_origin.x if is_finite(cur_origin.x) else 0.0, target_off.x, xz_alpha)
	var off_z: float = lerpf(cur_origin.z if is_finite(cur_origin.z) else 0.0, target_off.z, xz_alpha)
	if absf(off_x) < 0.0005 and is_zero_approx(target_off.x):
		off_x = 0.0
	if absf(off_z) < 0.0005 and is_zero_approx(target_off.z):
		off_z = 0.0
	var pose: Transform3D = Transform3D(tilt * Basis.from_scale(Vector3(width, 1.0 + shape, width)),
			Vector3(off_x, fighter.spring_y, off_z))
	if pose.is_finite():
		fighter.model_root.transform = pose
	else:
		reset_visual_pose(fighter)
