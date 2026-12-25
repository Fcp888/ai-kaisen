extends Node
class_name FighterAI
## 多难度智能 AI 格斗决策器（懂距离、会绕侧、躲巨鲸/封禁、体术连段、抓破绽放领域和大招！）

var fighter: FighterController = null
var difficulty: int = 1  # 0=简单 1=标准 2=地狱
var think_timer: float = 0.0
var strafe_dir: float = 1.0
var strafe_timer: float = 0.0
var desired_action: String = "approach"

func setup(f: FighterController, diff: int) -> void:
	fighter = f
	difficulty = diff

func _physics_process(delta: float) -> void:
	if fighter == null or not fighter.is_ai or fighter.is_dead or fighter.opponent == null:
		return
	if fighter.hitstun_timer > 0.0 or fighter.state_name in ["dodge", "attack", "cast"]:
		return
	var arena := fighter.arena_ref
	if arena and arena.has_method("is_match_running") and not arena.is_match_running():
		return

	var op := fighter.opponent
	var to_op := op.global_position - fighter.global_position
	var flat := Vector3(to_op.x, 0.0, to_op.z)
	var dist := flat.length()
	var dir := flat.normalized() if dist > 0.01 else Vector3.FORWARD
	var side := dir.cross(Vector3.UP).normalized()

	# 始终面向对手
	fighter.rotation.y = lerp_angle(fighter.rotation.y, atan2(-dir.x, -dir.z), minf(1.0, delta * 12.0))

	think_timer -= delta
	strafe_timer -= delta
	if strafe_timer <= 0.0:
		strafe_timer = randf_range(0.9, 2.2)
		strafe_dir = -1.0 if randf() < 0.5 else 1.0

	var spd_mul := (0.32 if fighter.overload_timer > 0.0 else 1.0) * (0.76 if difficulty == 0 else (1.0 if difficulty == 1 else 1.12))

	# 1. 闪避来袭的巨型蓝鲸 / 封禁大字 / 紫星!
	if arena and arena.has_method("get_incoming_threat") and difficulty >= 1:
		var threat: Vector3 = arena.get_incoming_threat(fighter)
		if threat.length_squared() > 0.01:
			var dodge_chance := 0.45 if difficulty == 1 else 0.78
			if randf() < dodge_chance:
				fighter.try_dodge(threat)
				return

	# 2. 高频决策
	if think_timer <= 0.0:
		think_timer = 0.48 if difficulty == 0 else (0.28 if difficulty == 1 else 0.16)
		var r := randf()

		# 满能量优先放招牌大招！(巨鲸 / 封禁 / 算力碾压 / 超新星)
		if fighter.ult >= 100.0 and fighter.silence_timer <= 0.0 and dist < 24.0:
			if r < (0.45 if difficulty == 0 else 0.72):
				fighter.try_skill("F")
				return

		# 近身体术 4 连击
		if dist < 3.1:
			if r < (0.55 if difficulty == 0 else 0.78):
				fighter.try_attack()
				return
			elif r < 0.88 and fighter.char_id == "claude" and fighter.cooldowns["E"] <= 0.0:
				fighter.try_skill("E")
				return
			else:
				fighter.try_dodge(-dir + side * strafe_dir)
				return

		# 中远距释放招牌小技能
		if fighter.silence_timer <= 0.0:
			if dist > 4.5 and dist < 22.0 and fighter.cooldowns["Q"] <= 0.0 and fighter.mp >= 18.0 and r < (0.35 if difficulty == 0 else 0.58):
				fighter.try_skill("Q")
				return
			if dist > 3.5 and dist < 16.0 and fighter.cooldowns["R"] <= 0.0 and fighter.mp >= 28.0 and r < 0.34:
				fighter.try_skill("R")
				return
			if fighter.cooldowns["E"] <= 0.0 and fighter.mp >= 22.0 and r < 0.25:
				fighter.try_skill("E")
				return

		desired_action = "approach" if dist > 5.2 else ("strafe" if r < 0.55 else "approach")

	# 3. 移动控制
	var move_dir := Vector3.ZERO
	if desired_action == "approach":
		move_dir = (dir + side * strafe_dir * 0.28).normalized()
	elif desired_action == "strafe":
		move_dir = (side * strafe_dir + dir * 0.15).normalized()

	if move_dir.length_squared() > 0.01:
		fighter.velocity.x = lerpf(fighter.velocity.x, move_dir.x * fighter.move_speed * spd_mul, minf(1.0, delta * 10.0))
		fighter.velocity.z = lerpf(fighter.velocity.z, move_dir.z * fighter.move_speed * spd_mul, minf(1.0, delta * 10.0))
		if fighter.is_on_floor():
			fighter._play_anim("Run", 0.12, 1.3 * spd_mul)
	else:
		if fighter.is_on_floor():
			fighter._play_anim("Idle", 0.14, 1.0)
