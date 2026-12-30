extends RefCounted
## 键盘和触屏共用动作缓冲。这里只排队和消费，取消窗口和空中配额由控制器判定。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const INPUT_BUFFER_WINDOW: float = 0.22
const INPUT_PRIORITY: Dictionary = {
	"skill_f": 0, "dodge": 1, "jump": 2, "skill_e": 3, "skill_r": 4, "skill_q": 5, "attack": 6,
}

static func expire_buffer(fighter: FighterController, dt: float) -> void:
	var queue := fighter.input_buffer
	var i := queue.size()
	while i > 0:
		i -= 1
		var entry: Dictionary = queue[i]
		# 触屏事件在物理步前到达，键盘在本步过期检查后才采样。两者都从首次可消费时计时。
		if entry.erase("fresh"):
			continue
		var remaining := float(entry["ttl"]) - dt
		if remaining > 0.0:
			entry["ttl"] = remaining
		else:
			queue.remove_at(i)

static func action_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)

static func action_just_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)

static func _input_blocked(fighter: FighterController) -> bool:
	if KeybindManager.is_rebind_open or fighter.is_dead or fighter.state_name == "victory":
		return true
	var arena := fighter.arena_ref
	if arena is ArenaMain:
		return not arena.is_match_running()
	return is_instance_valid(arena) and arena.has_method("is_match_running") and not arena.is_match_running()

static func handle_player_input(fighter: FighterController, _dt: float) -> void:
	if _input_blocked(fighter):
		fighter.wish_dir = Vector3.ZERO
		fighter._parkour_jump_edge = false
		fighter._virtual_jump_pending = false
		fighter.input_buffer.clear()
		return
	if action_just_pressed("lock_toggle"):
		fighter._handle_lock_toggle_input()
	fighter.wish_dir = read_wish_direction(fighter)
	for action: String in INPUT_PRIORITY:
		if action_just_pressed(action):
			_queue_press(fighter, action, false)

static func trigger_virtual_action(fighter: FighterController, action: String) -> void:
	if not fighter.is_local_player or fighter.is_ai or _input_blocked(fighter):
		return
	if action == "lock_toggle":
		fighter._handle_lock_toggle_input()
	elif INPUT_PRIORITY.has(action):
		_queue_press(fighter, action, true)

static func _queue_press(fighter: FighterController, action: String, touch: bool) -> void:
	var hint := Vector3.ZERO
	if action == "jump":
		fighter._parkour_jump_edge = true
		if touch:
			fighter._virtual_jump_pending = true
	elif action == "dodge":
		# 摇杆和按钮可能在同一物理步之间先后触发，此时 wish_dir 仍是上一帧的方向。
		hint = read_wish_direction(fighter) if touch else fighter.wish_dir
		if hint.length_squared() < 0.01:
			hint = Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
	_enqueue(fighter, action, hint, touch)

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
	elif fighter.virtual_move_vec.length_squared() > 0.14 * 0.14:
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
	_enqueue(fighter, action, dir_hint, false)

static func _enqueue(fighter: FighterController, action: String, dir_hint: Vector3, touch: bool) -> void:
	var priority := int(INPUT_PRIORITY.get(action, -1))
	if priority < 0:
		return
	# 每种动作最多一条。只在按下时有序插入，帧首、帧尾消费无需建索引数组或排序。
	var queue := fighter.input_buffer
	var i := 0
	while i < queue.size():
		var entry: Dictionary = queue[i]
		if entry["action"] == action:
			entry["ttl"] = INPUT_BUFFER_WINDOW
			entry["dir"] = dir_hint
			if touch:
				entry["fresh"] = true
			return
		if int(INPUT_PRIORITY[entry["action"]]) > priority:
			break
		i += 1
	var press := {"action": action, "dir": dir_hint, "ttl": INPUT_BUFFER_WINDOW}
	if touch:
		press["fresh"] = true
	queue.insert(i, press)

static func consume_input_buffer(fighter: FighterController) -> bool:
	var queue := fighter.input_buffer
	if queue.is_empty() or fighter.hitstun_timer > 0.0:
		return false
	if (fighter.state_name == "cast" and not fighter.cast_fired
			or fighter.state_name == "attack" and not fighter.attack_hit_done):
		return false
	# 高优先级动作暂不可用时继续尝试，保留未成功的按键直到过期。
	var idx := 0
	while idx < queue.size():
		var entry: Dictionary = queue[idx]
		var succeeded: bool = false
		match entry["action"]:
			"jump":
				var parkour := fighter.parkour
				# 只有本帧确实会执行的蹬墙才接管按键。翻越期间留到登台，出招/闪避中按普通取消处理。
				if (is_instance_valid(parkour) and fighter.state_name != "dodge"
						and fighter.state_name != "attack" and fighter.state_name != "cast" and parkour.is_busy()):
					succeeded = fighter._parkour_jump_edge and not parkour.is_mantling and fighter.overload_timer <= 0.0
				elif fighter._can_jump():
					fighter._parkour_jump_edge = false
					fighter._perform_jump()
					succeeded = true
			"dodge":
				succeeded = fighter.try_dodge(entry["dir"])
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
			if idx < queue.size() and is_same(queue[idx], entry):
				queue.remove_at(idx)
			else:
				queue.erase(entry)
			return true
		idx += 1
	return false
