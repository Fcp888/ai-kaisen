extends RefCounted
## 移动、制动、闪避、落地与重力曲线。实际滑移和跑酷交接由控制器按物理帧顺序执行。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const CharacterFeelProfiles = preload("res://scripts/fighter/CharacterFeelProfiles.gd")

## 起跳接管（_perform_jump 入口调用）。从闪避取消进跳跃时：
## - 回收闪避无敌/收势残留（只回收闪避来源的无敌，不动出生保护、领域无敌等其他来源）；
## - 继承水平冲刺惯性但封顶 2 倍移速，手感丝滑且不会飞出场地。
static func begin_jump(fighter: FighterController) -> void:
	if fighter._dodge_invulnerable:
		fighter._dodge_invulnerable = false
		fighter.invuln_timer = 0.0
	fighter.dodge_elapsed = 0.0
	fighter.dodge_recovery_timer = 0.0
	var flat := Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	var cap := fighter.move_speed * 2.0
	if flat.length() > cap:
		flat = flat.normalized() * cap
	fighter.velocity.x = flat.x
	fighter.velocity.z = flat.z

static func update_locomotion(fighter: FighterController, dt: float) -> void:
	if fighter.hitstun_timer <= 0.0 and fighter.state_name == "hit":
		fighter.state_name = "idle"
	var loco: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["locomotion"] as Dictionary
	var flat: Vector3 = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	var spd_mul: float = (0.40 if fighter.overload_timer > 0.0 else 1.0) * float(loco.get("speed_mul", 1.0))
	if not fighter.domain_buff_id.is_empty():
		var buff_loco: Dictionary = CharacterFeelProfiles.of(fighter.domain_buff_id)["locomotion"] as Dictionary
		spd_mul *= float(buff_loco.get("domain_speed_mul", 1.0))

	if fighter.is_local_player and not fighter.is_ai:
		var old_speed: float = fighter.prev_flat_vel.length()
		var reversing: bool = false
		var to_op_flat: Vector3 = Vector3.ZERO
		if fighter.opponent != null and is_instance_valid(fighter.opponent):
			var raw_op: Vector3 = fighter.opponent.global_position - fighter.global_position
			raw_op.y = 0.0
			if raw_op.length_squared() > 0.01:
				to_op_flat = raw_op.normalized()

		if fighter.wish_dir.length_squared() > 0.01 and flat.length_squared() > 0.2:
			reversing = fighter.wish_dir.dot(flat.normalized()) < -0.35
		var brake_th: float = float(loco.get("brake_threshold", 4.2))
		if fighter.is_on_floor() and old_speed > brake_th and fighter.brake_timer <= 0.0:
			if fighter.wish_dir.length_squared() < 0.01 or reversing:
				start_brake(fighter, fighter.prev_flat_vel)

		if fighter.brake_timer > 0.0:
			var brake_div: float = maxf(0.10, float(loco.get("brake_decel_div", 0.22)))
			var brake_decel: float = maxf(22.0, fighter.brake_speed / brake_div)
			flat = flat.move_toward(Vector3.ZERO, brake_decel * dt)
			if fighter.wish_dir.length_squared() > 0.01 and not reversing:
				fighter.brake_timer = 0.0
		elif fighter.wish_dir.length_squared() > 0.01:
			if old_speed < 0.65 and fighter.start_dust_cooldown <= 0.0 and fighter.is_on_floor():
				fighter.start_dust_cooldown = 0.32
				var launch: Vector3 = fighter.global_basis.transposed() * fighter.wish_dir
				fighter.spring_pitch_vel += launch.z * 0.70
				fighter.spring_roll_vel -= launch.x * 0.45
				fighter.spring_stretch_vel -= 0.25
				fighter._spawn_dust(fighter.global_position + Vector3(0, 0.06, 0), fighter._character_accent(), 0.65)
			var target_vel: Vector3 = fighter.wish_dir * fighter.move_speed * spd_mul
			var accel_rate: float = float(loco.get("accel", 38.0))
			if not fighter.is_on_floor() and fighter.parkour != null and fighter.parkour.wall_jump_steer_timer > 0.0:
				accel_rate = float(loco.get("air_steer_accel", 22.0))
			flat = flat.move_toward(target_vel, accel_rate * spd_mul * dt)
		else:
			var decel_rate: float = float(loco.get("decel", 24.0))
			flat = flat.move_toward(Vector3.ZERO, decel_rate * dt)
		# 自由镜头下按移动方向转身，软锁只在出招时修正朝向。
		var facing: Vector3 = to_op_flat if fighter.lock_on else fighter.wish_dir
		if facing.length_squared() > 0.01:
			var turn_speed: float = float(loco.get("turn_speed", 15.0)) if fighter.wish_dir.length_squared() > 0.01 else float(loco.get("idle_turn_speed", 11.0))
			fighter.rotation.y = lerp_angle(fighter.rotation.y, atan2(-facing.x, -facing.z), minf(1.0, dt * turn_speed))
		fighter.velocity.x = flat.x
		fighter.velocity.z = flat.z

	# 起跳首帧仍读到上次滑移的地面标志，保留 Jump_Rise，不改移动状态。
	var launching: bool = fighter.takeoff_timer > 0.0 and fighter.velocity.y > 0.0
	if not fighter.is_on_floor():
		fighter.state_name = "jump"
		if fighter.velocity.y > 2.4:
			fighter._play_anim("Jump_Rise", 0.08, 1.1)
		else:
			fighter._play_anim("Jump_Air", 0.12, 1.0)
	else:
		var speed: float = flat.length()
		var running: bool = speed > FighterController.RUN_THRESHOLD
		fighter.state_name = "run" if running else "idle"
		if launching:
			return
		if fighter._should_play_landing(speed):
			fighter._play_anim("Jump_Land", 0.055, 1.25)
		elif fighter.is_ai:
			return
		elif running:
			fighter._play_anim("Run", 0.10, clampf(0.85 + speed / maxf(fighter.move_speed, 1.0) * 0.48, 0.8, 1.55) * spd_mul)
		else:
			fighter._play_anim("Idle", 0.14, 1.0)

static func start_brake(fighter: FighterController, from_velocity: Vector3) -> void:
	var loco: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["locomotion"] as Dictionary
	var brake_dur: float = float(loco.get("brake_duration", fighter.brake_duration))
	fighter.brake_duration = brake_dur
	fighter.brake_timer = brake_dur
	fighter.brake_speed = from_velocity.length()
	fighter.brake_dir = from_velocity.normalized()
	fighter.brake_dust_done = false
	var local_brake: Vector3 = fighter.global_basis.transposed() * fighter.brake_dir
	var strength: float = fighter._brake_strength(fighter.brake_speed)
	fighter.spring_pitch_vel += local_brake.z * 1.35 * strength
	fighter.spring_roll_vel -= local_brake.x * 0.85 * strength
	fighter.spring_y_vel -= 0.22 * strength
	fighter.spring_stretch_vel -= 0.38 * strength
	fighter._spawn_dust(fighter.global_position + Vector3(0, 0.07, 0), fighter._character_accent(), 1.35)

static func on_landed(fighter: FighterController, impact_speed: float) -> void:
	var loco: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["locomotion"] as Dictionary
	var landing_norm: float = maxf(6.0, float(loco.get("landing_norm", 15.0)))
	fighter.landing_impact = clampf(impact_speed / landing_norm, 0.18, 1.0)
	fighter.takeoff_timer = 0.0
	fighter.landing_timer = FighterController.LANDING_TIME
	fighter.spring_y_vel -= 0.30 * fighter.landing_impact
	fighter.spring_pitch_vel -= 0.55 * fighter.landing_impact
	if impact_speed >= 5.5:
		fighter._spawn_dust(fighter.global_position, Color(0.80, 0.86, 0.95), 1.6)
	else:
		fighter._spawn_dust(fighter.global_position + Vector3(0, 0.07, 0),
				fighter._character_accent(), 0.9 + fighter.landing_impact * 1.6)

static func current_gravity_scale(fighter: FighterController, dt: float) -> float:
	var loco: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["locomotion"] as Dictionary
	var grav_mul: float = float(loco.get("gravity_mul", 1.0))
	if fighter.state_name == "attack" and fighter.attack_step == 4 and fighter.attack_duration > 0.0:
		var p: float = clampf(fighter.attack_elapsed / fighter.attack_duration, 0.0, 1.0)
		if p >= 0.34 and p <= 0.60:
			fighter.velocity.y = move_toward(fighter.velocity.y, 0.0, 13.0 * dt)
			return 0.16 * grav_mul
	if fighter.state_name == "cast" and fighter.cast_slot == CombatIds.SLOT_F and not fighter.cast_fired:
		fighter.velocity.y = move_toward(fighter.velocity.y, 0.0, 12.0 * dt)
		return 0.20 * grav_mul
	# 丝滑空中重力曲线：按角色重力/滞空特性分化轻盈漂浮与厚重下坠。
	if not fighter.is_on_floor():
		# launch_air 空中挑飞低重力滞空：受击被挑空时短暂低重力 + 下坠限速防瞬间砸地，便于追击连段。
		if fighter.hitstun_timer > 0.0 and fighter.last_hit_kind == Feel.HIT_KIND_LAUNCH:
			fighter.velocity.y = maxf(fighter.velocity.y, -4.5)
			return 0.42
		if fighter.state_name == "dodge" and fighter.dodge_elapsed < 0.22:
			fighter.velocity.y = maxf(fighter.velocity.y, float(loco.get("air_dodge_min_vy", -1.2)))
			return float(loco.get("air_dodge_grav", 0.12))
		var air_atk_grav: float = float(loco.get("air_attack_grav", 0.24))
		if fighter.state_name == "attack":
			var ap: float = clampf(fighter.attack_elapsed / maxf(fighter.attack_duration, 0.01), 0.0, 1.0)
			if ap >= 0.24 and ap <= 0.62:
				fighter.velocity.y = maxf(fighter.velocity.y, -2.6)
				return air_atk_grav
		elif fighter.state_name == "cast":
			var in_window: bool = (fighter.cast_fired and fighter.cast_elapsed >= fighter.cast_release_at) or (
					not fighter.cast_fired and fighter.cast_elapsed >= fighter.cast_release_at * 0.5)
			if in_window:
				fighter.velocity.y = maxf(fighter.velocity.y, -2.6)
				return air_atk_grav
	return grav_mul

static func update_hit_motion(fighter: FighterController, dt: float) -> void:
	var weight: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["weight"] as Dictionary
	var hit_fric: float = float(weight.get("hit_friction", 18.0))
	fighter.state_name = "hit"
	fighter.state_timer = fighter.hitstun_timer
	fighter.velocity.x = move_toward(fighter.velocity.x, 0.0, hit_fric * dt)
	fighter.velocity.z = move_toward(fighter.velocity.z, 0.0, hit_fric * dt)

static func update_dodge(fighter: FighterController, dt: float) -> void:
	var loco: Dictionary = CharacterFeelProfiles.of(fighter.char_id)["locomotion"] as Dictionary
	fighter.dodge_elapsed += dt
	fighter.state_timer = maxf(0.0, fighter.dodge_duration - fighter.dodge_elapsed)
	var p: float = clampf(fighter.dodge_elapsed / maxf(fighter.dodge_duration, 0.01), 0.0, 1.0)
	var spd_start: float = float(loco.get("dodge_speed_start", 2.65))
	var spd_end: float = float(loco.get("dodge_speed_end", 0.72))
	var dash_speed: float = fighter.move_speed * lerpf(spd_start, spd_end, smoothstep(0.0, 1.0, p))
	fighter.velocity.x = fighter.dodge_dir.x * dash_speed
	fighter.velocity.z = fighter.dodge_dir.z * dash_speed
	fighter._play_dodge_anim(p)
	if p >= 1.0:
		fighter._surge_pending = false
		fighter.state_timer = 0.0
		fighter.dodge_recovery_timer = float(loco.get("dodge_recovery", 0.22))
		var side: float = fighter.dodge_dir.dot(fighter.global_basis.x)
		fighter.spring_roll_vel += side * 0.60
		fighter.spring_yaw_vel += side * 0.42
		var exit_mul: float = float(loco.get("dodge_exit_mul", 0.62))
		fighter.velocity.x = fighter.dodge_dir.x * fighter.move_speed * exit_mul
		fighter.velocity.z = fighter.dodge_dir.z * fighter.move_speed * exit_mul
		# 闪避结束时仍在空中：回到 jump 状态，下一帧由 _update_locomotion 继续空中动作，而非错误落地为 idle。
		fighter.state_name = "jump" if not fighter.is_on_floor() else "idle"

static func effective_arena_radius(fighter: FighterController) -> float:
	# 优先取实际构建舞台半径（超大场 arena_builder.arena_radius 约 53m），缺失时回退 GameState 动态半径接口。
	if is_instance_valid(fighter.arena_ref):
		if fighter.arena_ref.has_method("get_arena_radius"):
			var helper_r: float = float(fighter.arena_ref.call("get_arena_radius"))
			if helper_r > 0.0:
				return helper_r
		var builder: Variant = fighter.arena_ref.get("arena_builder")
		if builder != null and is_instance_valid(builder):
			var built_r: float = float(builder.get("arena_radius"))
			if built_r > 0.0:
				return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

static func clamp_to_arena(fighter: FighterController) -> void:
	var max_r: float = maxf(1.0, effective_arena_radius(fighter) - 0.85)
	var flat: Vector2 = Vector2(fighter.global_position.x, fighter.global_position.z)
	if flat.length() > max_r:
		flat = flat.normalized() * max_r
		fighter.global_position.x = flat.x
		fighter.global_position.z = flat.y
	if fighter.global_position.y < -3.5:
		fighter.global_position.y = 0.5
		fighter.velocity.y = 0.0
