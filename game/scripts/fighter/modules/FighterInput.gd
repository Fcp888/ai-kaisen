extends RefCounted
## 键盘和触屏共用动作缓冲。这里只排队和消费，取消窗口和空中配额由控制器判定。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const INPUT_BUFFER_WINDOW: float = 0.22
const INPUT_PRIORITY: Dictionary = {
	"skill_f": 0, "dodge": 1, "jump": 2, "skill_e": 3, "skill_r": 4, "skill_q": 5, "attack": 6,
}

static func expire_buffer(fighter: FighterController, dt: float) -> void:
	for i in range(fighter.input_buffer.size() - 1, -1, -1):
		var entry: Dictionary = fighter.input_buffer[i]
		entry["ttl"] = float(entry["ttl"]) - dt
		if float(entry["ttl"]) <= 0.0:
			fighter.input_buffer.remove_at(i)

static func action_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)

static func action_just_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)

static func handle_player_input(fighter: FighterController, _dt: float) -> void:
	if KeybindManager.is_rebind_open or (fighter.arena_ref != null
			and fighter.arena_ref.has_method("is_match_running") and not fighter.arena_ref.is_match_running()):
		fighter.wish_dir = Vector3.ZERO
		return
	if action_just_pressed("lock_toggle"):
		fighter._handle_lock_toggle_input()
	fighter.wish_dir = read_wish_direction(fighter)
	var dodge_hint: Vector3 = fighter.wish_dir
	if dodge_hint.length_squared() < 0.01:
		dodge_hint = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	if action_just_pressed("jump"):
		fighter._parkour_jump_edge = true
		# 闪避状态下 step_traversal 被排除，跑酷不会接管这次跳跃：必须直接入缓冲，避免蹬墙宽限期内吞键。
		if fighter.parkour == null or not fighter.parkour.is_busy() or fighter.state_name == "dodge":
			buffer_action(fighter, "jump", Vector3.ZERO)
	if action_just_pressed("dodge"):
		buffer_action(fighter, "dodge", dodge_hint)
	if action_just_pressed("attack"):
		buffer_action(fighter, "attack", Vector3.ZERO)
	if action_just_pressed("skill_q"):
		buffer_action(fighter, "skill_q", Vector3.ZERO)
	if action_just_pressed("skill_e"):
		buffer_action(fighter, "skill_e", Vector3.ZERO)
	if action_just_pressed("skill_r"):
		buffer_action(fighter, "skill_r", Vector3.ZERO)
	if action_just_pressed("skill_f"):
		buffer_action(fighter, "skill_f", Vector3.ZERO)

static func trigger_virtual_action(fighter: FighterController, action: String) -> void:
	if (not fighter.is_local_player or fighter.is_ai or fighter.is_dead
			or fighter.state_name == "victory" or KeybindManager.is_rebind_open):
		return
	if (fighter.arena_ref != null and fighter.arena_ref.has_method("is_match_running")
			and not fighter.arena_ref.is_match_running()):
		return
	match action:
		"lock_toggle":
			fighter._handle_lock_toggle_input()
		"jump":
			fighter._parkour_jump_edge = true
			fighter._virtual_jump_pending = true
			# 与键盘路径一致：闪避中跑酷不会接管跳跃，直接入缓冲避免吞键。
			if fighter.parkour == null or not fighter.parkour.is_busy() or fighter.state_name == "dodge":
				buffer_action(fighter, "jump", Vector3.ZERO)
		"dodge":
			var dodge_hint: Vector3 = fighter.wish_dir
			if dodge_hint.length_squared() < 0.01:
				dodge_hint = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
			buffer_action(fighter, "dodge", dodge_hint)
		"attack", "skill_q", "skill_e", "skill_r", "skill_f":
			buffer_action(fighter, action, Vector3.ZERO)

static func read_wish_direction(fighter: FighterController) -> Vector3:
	if KeybindManager.is_rebind_open:
		return Vector3.ZERO
	var kb_vec: Vector2 = Vector2.ZERO
	if action_pressed("move_forward"):
		kb_vec.y -= 1.0
	if action_pressed("move_back"):
		kb_vec.y += 1.0
	if action_pressed("move_left"):
		kb_vec.x -= 1.0
	if action_pressed("move_right"):
		kb_vec.x += 1.0
	var in_vec: Vector2 = Vector2.ZERO
	if kb_vec.length_squared() > 0.0:
		in_vec = kb_vec.normalized()
	elif fighter.virtual_move_vec.length() > 0.14:
		in_vec = fighter.virtual_move_vec.limit_length(1.0)
	if in_vec.length_squared() < 0.0001:
		return Vector3.ZERO
	if fighter.arena_ref != null and fighter.arena_ref.has_method("get_cam_basis"):
		var cam_basis: Basis = fighter.arena_ref.get_cam_basis()
		var fwd: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
		var right: Vector3 = Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
		return (fwd * in_vec.y + right * in_vec.x).limit_length(1.0)
	return Vector3(in_vec.x, 0.0, in_vec.y).limit_length(1.0)

static func buffer_action(fighter: FighterController, action: String, dir_hint: Vector3) -> void:
	for entry in fighter.input_buffer:
		if str(entry["action"]) == action:
			entry["ttl"] = INPUT_BUFFER_WINDOW
			entry["dir"] = dir_hint
			return
	fighter.input_buffer.append({"action": action, "dir": dir_hint, "ttl": INPUT_BUFFER_WINDOW})
	if fighter.input_buffer.size() > 8:
		fighter.input_buffer.pop_front()

static func consume_input_buffer(fighter: FighterController) -> bool:
	# 按优先级排序消费：skill_f > dodge > jump > skill_e/r/q > attack，杜绝动作衔接掉键。
	if fighter.input_buffer.is_empty():
		return false
	var order: Array[int] = []
	for i in range(fighter.input_buffer.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var pa: int = int(INPUT_PRIORITY.get(str(fighter.input_buffer[a]["action"]), 99))
		var pb: int = int(INPUT_PRIORITY.get(str(fighter.input_buffer[b]["action"]), 99))
		if pa != pb:
			return pa < pb
		return a < b)
	for idx in order:
		if idx >= fighter.input_buffer.size():
			continue
		var entry: Dictionary = fighter.input_buffer[idx]
		var action: String = str(entry["action"])
		var buffered_dir: Vector3 = entry.get("dir", Vector3.ZERO)
		var succeeded: bool = false
		match action:
			"jump":
				if fighter._can_jump():
					fighter._perform_jump()
					succeeded = true
			"dodge":
				succeeded = fighter.try_dodge(buffered_dir)
			"attack":
				succeeded = fighter.try_attack()
			"skill_q":
				succeeded = fighter.try_skill(CombatIds.SLOT_Q)
			"skill_e":
				succeeded = fighter.try_skill(CombatIds.SLOT_E)
			"skill_r":
				succeeded = fighter.try_skill(CombatIds.SLOT_R)
			"skill_f":
				succeeded = fighter.try_skill(CombatIds.SLOT_F)
		if succeeded:
			# 领域扣费可能同步 KO 并清空整个缓冲。
			fighter.input_buffer.erase(entry)
			return true
	return false
