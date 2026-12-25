extends CharacterBody3D
class_name FighterController
## 流畅 3D 格斗角色控制器：体术 4 连击（拳/拳/勾拳/高鞭腿）、闪避无敌帧、残影、四大招牌技能与局域网同步！

signal hp_changed(hp: float, max_hp: float)
signal mp_changed(mp: float, max_mp: float)
signal ult_changed(ult: float, max_ult: float)
signal combo_changed(combo: int)
signal state_badge_changed(text: String, color: Color)
signal defeated(fighter: FighterController)

@export var fighter_slot: int = 0  # 0=P1 1=P2
@export var char_id: String = "whale"
@export var is_local_player: bool = true
@export var is_ai: bool = false

var max_hp: float = 1100.0
var hp: float = 1100.0
var max_mp: float = 100.0
var mp: float = 100.0
var ult: float = 35.0
var max_ult: float = 100.0

var move_speed: float = 8.4
var jump_velocity: float = 10.6
var gravity: float = 28.0
var jumps_left: int = 2

var model_root: Node3D = null
var anim_player: AnimationPlayer = null
var arena_ref: Node = null
var opponent: FighterController = null

# 状态与计时器
var is_dead: bool = false
var state_name: String = "idle"  # idle, run, jump, dodge, attack, cast, hit, ko, victory
var state_timer: float = 0.0
var anim_cur: String = ""
var invuln_timer: float = 0.0
var hitstun_timer: float = 0.0
var silence_timer: float = 0.0     # 被 Claude「封禁」大字命中 -> 封技沉默!
var overload_timer: float = 0.0    # 被 GPT「算力碾压」领域困住 -> 信息过载极度减速!
var shield_timer: float = 0.0      # Claude 宪法护盾
var deep_think_timer: float = 0.0  # DeepSeek R1 深度思考增伤
var dodge_dir: Vector3 = Vector3.ZERO
var attack_step: int = 0
var attack_combo_window: float = 0.0
var attack_hit_done: bool = false
var combo_count: int = 0
var combo_decay: float = 0.0
var flash_timer: float = 0.0
var ghost_timer: float = 0.0
var orbit_orbs: Array[MeshInstance3D] = []
var orbit_timer: float = 0.0
var orbit_fire_timer: float = 0.0

var cooldowns := {"Q": 0.0, "E": 0.0, "R": 0.0, "F": 0.0}
var char_info: Dictionary = {}
var shield_mesh: MeshInstance3D = null
var think_ring: MeshInstance3D = null
var silence_label: Label3D = null
var aim_dir_override: Vector3 = Vector3.ZERO

# 局域网插值目标
var net_target_pos: Vector3 = Vector3.ZERO
var net_target_yaw: float = 0.0
var net_sync_timer: float = 0.0

# 相机（仅本地玩家）
var cam_yaw: float = 0.0
var cam_pitch: float = -0.22
var lock_on: bool = true

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	add_child(col)

func setup_fighter(id: String, slot: int, local: bool, ai: bool, arena: Node) -> void:
	char_id = id
	fighter_slot = slot
	is_local_player = local
	is_ai = ai
	arena_ref = arena
	char_info = GameState.get_char(id)
	max_hp = float(char_info["max_hp"])
	hp = max_hp
	mp = max_mp
	ult = 100.0 if GameState.mode == GameState.GameMode.TRAINING else 35.0
	move_speed = float(char_info["move_speed"])

	if model_root != null:
		model_root.queue_free()
	model_root = Node3D.new()
	add_child(model_root)

	var path: String = char_info["model"]
	if ResourceLoader.exists(path):
		var sc: PackedScene = load(path)
		var inst := sc.instantiate()
		model_root.add_child(inst)
		anim_player = _find_anim_player(inst)
		if anim_player != null:
			_configure_loop_anims()
			_play_anim("Idle", 0.05)

	# 脚底角色光圈（清晰分辨敌我与站位比例！）
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 0.85
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var base_c: Color = char_info["color"]
	rm.albedo_color = Color(base_c.r, base_c.g, base_c.b, 0.75)
	ring.mesh = tm
	ring.position.y = 0.06
	ring.material_override = rm
	add_child(ring)

	# 护盾球体（隐藏备用）
	shield_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.25
	sm.height = 2.5
	var shmat := StandardMaterial3D.new()
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shmat.albedo_color = Color(1.0, 0.36, 0.28, 0.28)
	shmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shield_mesh.mesh = sm
	shield_mesh.position.y = 0.95
	shield_mesh.material_override = shmat
	shield_mesh.visible = false
	add_child(shield_mesh)

	# DeepSeek R1 深度思考光环
	think_ring = MeshInstance3D.new()
	var trm := TorusMesh.new()
	trm.inner_radius = 1.0
	trm.outer_radius = 1.15
	var tmat := StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.albedo_color = Color(0.28, 0.92, 1.0)
	think_ring.mesh = trm
	think_ring.position.y = 1.05
	think_ring.material_override = tmat
	think_ring.visible = false
	add_child(think_ring)

	# 头顶状态标（「封禁中！」「信息过载！」）
	silence_label = Label3D.new()
	silence_label.text = ""
	silence_label.font_size = 56
	silence_label.outline_size = 12
	silence_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	silence_label.position = Vector3(0, 2.38, 0)
	silence_label.modulate = Color(1.0, 0.16, 0.22)
	add_child(silence_label)

	net_target_pos = global_position
	net_target_yaw = rotation.y
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _find_anim_player(c)
		if f != null:
			return f
	return null

func _configure_loop_anims() -> void:
	for an in anim_player.get_animation_list():
		if an in ["Idle", "Run", "Jump_Air", "Victory"]:
			var a := anim_player.get_animation(an)
			if a: a.loop_mode = Animation.LOOP_LINEAR

func _play_anim(aname: String, blend: float = 0.12, speed_s: float = 1.0) -> void:
	if anim_player == null:
		return
	var target := aname
	if not anim_player.has_animation(target):
		# 模糊匹配导出前缀
		for k in anim_player.get_animation_list():
			if k.contains(aname):
				target = k
				break
	if not anim_player.has_animation(target):
		return
	if anim_cur != target or not anim_player.is_playing():
		anim_cur = target
		anim_player.play(target, blend, speed_s)
	else:
		anim_player.speed_scale = speed_s

func _physics_process(delta: float) -> void:
	if is_dead:
		if not is_on_floor():
			velocity.y -= gravity * delta
			move_and_slide()
		return

	# 冷却与资源恢复
	for k in cooldowns.keys():
		if cooldowns[k] > 0.0:
			cooldowns[k] = maxf(0.0, cooldowns[k] - delta)
	var training := GameState.mode == GameState.GameMode.TRAINING
	if training:
		mp = max_mp
		ult = max_ult
		for k in cooldowns.keys():
			cooldowns[k] = minf(cooldowns[k], 0.2)
	else:
		mp = minf(max_mp, mp + delta * 11.5)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)

	invuln_timer = maxf(0.0, invuln_timer - delta)
	silence_timer = maxf(0.0, silence_timer - delta)
	overload_timer = maxf(0.0, overload_timer - delta)
	shield_timer = maxf(0.0, shield_timer - delta)
	deep_think_timer = maxf(0.0, deep_think_timer - delta)
	flash_timer = maxf(0.0, flash_timer - delta)
	if attack_combo_window > 0.0:
		attack_combo_window -= delta
		if attack_combo_window <= 0.0:
			attack_step = 0
	if combo_decay > 0.0:
		combo_decay -= delta
		if combo_decay <= 0.0:
			combo_count = 0
			combo_changed.emit(0)

	# 视觉状态同步
	if shield_mesh:
		shield_mesh.visible = shield_timer > 0.0
		shield_mesh.rotation.y += delta * 2.5
	if think_ring:
		think_ring.visible = deep_think_timer > 0.0
		think_ring.rotation.x += delta * 4.0
		think_ring.rotation.y += delta * 5.2
	if silence_label:
		if silence_timer > 0.0:
			silence_label.text = "【封禁中 %.1fs】" % silence_timer
			silence_label.modulate = Color(1.0, 0.16, 0.22)
		elif overload_timer > 0.0:
			silence_label.text = "信息过载！"
			silence_label.modulate = Color(0.45, 0.90, 1.0)
		elif deep_think_timer > 0.0:
			silence_label.text = "R1 深度思考 ×1.65"
			silence_label.modulate = Color(0.32, 0.92, 1.0)
		else:
			silence_label.text = ""

	# GPT R 技能环绕光球自动攻击
	if orbit_timer > 0.0:
		_update_orbit_orbs(delta)

	# 远端局域网玩家：平滑插值同步！
	if NetworkManager.is_lan_active() and not is_local_player:
		global_position = global_position.lerp(net_target_pos, minf(1.0, delta * 18.0))
		rotation.y = lerp_angle(rotation.y, net_target_yaw, minf(1.0, delta * 18.0))
		_update_procedural_body_lean(delta)
		return

	# 重力
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		jumps_left = 2

	# 处理硬直
	if hitstun_timer > 0.0:
		hitstun_timer -= delta
		velocity.x = lerpf(velocity.x, 0.0, delta * 5.5)
		velocity.z = lerpf(velocity.z, 0.0, delta * 5.5)
		move_and_slide()
		_clamp_to_arena()
		_broadcast_net_state(delta)
		return

	# 闪避无敌帧冲刺
	if state_name == "dodge":
		state_timer -= delta
		ghost_timer -= delta
		if ghost_timer <= 0.0 and arena_ref:
			ghost_timer = 0.05
			arena_ref.spawn_afterimage(self, char_info["color"])
		velocity.x = dodge_dir.x * (move_speed * 2.45)
		velocity.z = dodge_dir.z * (move_speed * 2.45)
		if state_timer <= 0.0:
			state_name = "idle"
		move_and_slide()
		_clamp_to_arena()
		_update_procedural_body_lean(delta)
		_broadcast_net_state(delta)
		return

	# 攻击或施法动作窗口
	if state_name == "attack":
		state_timer -= delta
		velocity.x = lerpf(velocity.x, 0.0, delta * 8.0)
		velocity.z = lerpf(velocity.z, 0.0, delta * 8.0)
		if not attack_hit_done and state_timer <= 0.22:
			attack_hit_done = true
			_resolve_melee_hit()
		if state_timer <= 0.0:
			state_name = "idle"
		move_and_slide()
		_clamp_to_arena()
		_update_procedural_body_lean(delta)
		_broadcast_net_state(delta)
		return

	if state_name == "cast":
		state_timer -= delta
		velocity.x = lerpf(velocity.x, 0.0, delta * 7.0)
		velocity.z = lerpf(velocity.z, 0.0, delta * 7.0)
		if state_timer <= 0.0:
			state_name = "idle"
		move_and_slide()
		_clamp_to_arena()
		_update_procedural_body_lean(delta)
		_broadcast_net_state(delta)
		return

	# 本地玩家输入
	if is_local_player and not is_ai:
		_handle_player_input(delta)

	move_and_slide()
	_clamp_to_arena()
	_update_procedural_body_lean(delta)
	_broadcast_net_state(delta)

func _handle_player_input(delta: float) -> void:
	if Input.is_action_just_pressed("lock_toggle"):
		lock_on = not lock_on

	var in_vec := Vector2.ZERO
	if Input.is_action_pressed("move_forward"): in_vec.y -= 1.0
	if Input.is_action_pressed("move_back"):    in_vec.y += 1.0
	if Input.is_action_pressed("move_left"):    in_vec.x -= 1.0
	if Input.is_action_pressed("move_right"):   in_vec.x += 1.0
	in_vec = in_vec.normalized()

	var spd_mul := 0.32 if overload_timer > 0.0 else 1.0
	if arena_ref and arena_ref.has_method("get_cam_basis"):
		var basis: Basis = arena_ref.get_cam_basis()
		var fwd := Vector3(basis.z.x, 0.0, basis.z.z).normalized()
		var right := Vector3(basis.x.x, 0.0, basis.x.z).normalized()
		var move_dir := (fwd * in_vec.y + right * in_vec.x)
		if move_dir.length_squared() > 0.01:
			move_dir = move_dir.normalized()
			velocity.x = lerpf(velocity.x, move_dir.x * move_speed * spd_mul, minf(1.0, delta * 14.0))
			velocity.z = lerpf(velocity.z, move_dir.z * move_speed * spd_mul, minf(1.0, delta * 14.0))
			var target_yaw := atan2(-move_dir.x, -move_dir.z)
			if lock_on and opponent and is_instance_valid(opponent):
				var to_op := opponent.global_position - global_position
				target_yaw = atan2(-to_op.x, -to_op.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, minf(1.0, delta * 14.0))
			if is_on_floor():
				_play_anim("Run", 0.10, 1.35 * spd_mul)
		else:
			velocity.x = lerpf(velocity.x, 0.0, minf(1.0, delta * 14.0))
			velocity.z = lerpf(velocity.z, 0.0, minf(1.0, delta * 14.0))
			if lock_on and opponent and is_instance_valid(opponent):
				var to_op := opponent.global_position - global_position
				rotation.y = lerp_angle(rotation.y, atan2(-to_op.x, -to_op.z), minf(1.0, delta * 10.0))
			if is_on_floor():
				_play_anim("Idle", 0.14, 1.0)

	if not is_on_floor():
		_play_anim("Jump_Air", 0.12, 1.0)

	if Input.is_action_just_pressed("jump") and jumps_left > 0 and overload_timer <= 0.0:
		velocity.y = jump_velocity
		jumps_left -= 1
		AudioManager.play("whoosh_light", -4.0)

	if Input.is_action_just_pressed("dodge"):
		try_dodge(Vector3(velocity.x, 0, velocity.z))
	elif Input.is_action_just_pressed("attack"):
		try_attack()
	elif Input.is_action_just_pressed("skill_q"):
		try_skill("Q")
	elif Input.is_action_just_pressed("skill_e"):
		try_skill("E")
	elif Input.is_action_just_pressed("skill_r"):
		try_skill("R")
	elif Input.is_action_just_pressed("skill_f"):
		try_skill("F")

func _update_procedural_body_lean(delta: float) -> void:
	if model_root == null:
		return
	var t_now := Time.get_ticks_msec() * 0.001
	var flat_v := Vector3(velocity.x, 0, velocity.z)
	var spd_ratio := clampf(flat_v.length() / maxf(move_speed, 1.0), 0.0, 1.8)
	var local_v := global_transform.basis.inverse() * flat_v

	var target_pitch := clampf(-local_v.z * 0.028, -0.26, 0.26)
	var target_roll := clampf(local_v.x * 0.028, -0.22, 0.22)
	var target_yaw := 0.0
	var target_y := 0.0
	var target_scale := Vector3.ONE

	if state_name == "dodge":
		target_pitch = -0.42
		target_yaw = 0.0
		target_scale = Vector3(0.92, 0.90, 1.18)
	elif state_name == "attack":
		# 体术 4 连击全身极具爆发力的动作编排（绝不僵硬、绝不撕裂裙摆！）
		match attack_step:
			1:  # 左直拳突刺
				var p := clampf(1.0 - state_timer / 0.28, 0.0, 1.0)
				var kick := sin(p * PI)
				target_pitch = -0.26 * kick
				target_yaw = -0.42 * kick
				target_scale = Vector3(1.0 - 0.05 * kick, 1.0 - 0.03 * kick, 1.0 + 0.08 * kick)
			2:  # 右重直拳拧腰
				var p := clampf(1.0 - state_timer / 0.32, 0.0, 1.0)
				var kick := sin(p * PI)
				target_pitch = -0.32 * kick
				target_yaw = 0.50 * kick
				target_scale = Vector3(1.0 - 0.06 * kick, 1.0 - 0.04 * kick, 1.0 + 0.10 * kick)
			3:  # 宽摆勾拳横扫
				var p := clampf(1.0 - state_timer / 0.36, 0.0, 1.0)
				var kick := sin(p * PI)
				target_pitch = -0.20 * kick
				target_yaw = (1.15 * p - 0.55)
				target_roll = -0.24 * kick
			4:  # 终结高鞭腿 / 360° 凌空旋风飞踢！
				var p := clampf(1.0 - state_timer / 0.44, 0.0, 1.0)
				target_yaw = p * TAU
				target_pitch = -0.28 * sin(p * PI)
				target_roll = 0.34 * sin(p * PI)
				target_y = 0.52 * sin(p * PI)
	elif state_name == "cast":
		var p := clampf(1.0 - state_timer / 0.48, 0.0, 1.0)
		target_pitch = lerpf(0.22, -0.28, p)
		target_y = 0.32 * sin(p * PI)
		target_scale = Vector3(1.05, 0.96, 1.05) if p < 0.4 else Vector3(0.96, 1.06, 0.96)
	elif hitstun_timer > 0.0:
		target_pitch = 0.34
		target_roll = sin(t_now * 45.0) * 0.14
	elif spd_ratio > 0.15 and is_on_floor():
		# 灵动轻快的奔跑步伐弹跳
		target_y = absf(sin(t_now * 12.5)) * 0.11 * minf(spd_ratio, 1.2)
		target_pitch += -0.10 * minf(spd_ratio, 1.2)
		target_roll += sin(t_now * 6.25) * 0.05
	else:
		# 呼吸待机微动（永远活灵活现！）
		target_y = sin(t_now * 2.8) * 0.032
		target_scale = Vector3(1.0, 1.0 + sin(t_now * 2.8) * 0.015, 1.0)

	if flash_timer > 0.0:
		target_scale = Vector3(1.12, 0.91, 1.12)

	model_root.rotation.x = lerpf(model_root.rotation.x, target_pitch, minf(1.0, delta * 18.0))
	model_root.rotation.z = lerpf(model_root.rotation.z, target_roll, minf(1.0, delta * 18.0))
	model_root.rotation.y = target_yaw if (state_name == "attack" and attack_step == 4) else lerp_angle(model_root.rotation.y, target_yaw, minf(1.0, delta * 18.0))
	model_root.position.y = lerpf(model_root.position.y, target_y, minf(1.0, delta * 18.0))
	model_root.scale = model_root.scale.lerp(target_scale, minf(1.0, delta * 18.0))

func get_aim_direction() -> Vector3:
	if aim_dir_override.length_squared() > 0.01:
		return aim_dir_override.normalized()
	if opponent != null and is_instance_valid(opponent):
		var to_op := (opponent.global_position + Vector3(0, 1.0, 0)) - (global_position + Vector3(0, 1.1, 0))
		return to_op.normalized()
	return (-global_transform.basis.z).normalized()

func try_dodge(dir_hint: Vector3) -> bool:
	if is_dead or hitstun_timer > 0.0 or state_name == "dodge":
		return false
	if dir_hint.length_squared() < 0.1:
		dir_hint = -global_transform.basis.z
	dodge_dir = Vector3(dir_hint.x, 0.0, dir_hint.z).normalized()
	rotation.y = atan2(-dodge_dir.x, -dodge_dir.z)
	state_name = "dodge"
	state_timer = 0.28
	invuln_timer = 0.34
	ghost_timer = 0.0
	_play_anim("Dodge", 0.05, 1.55)
	AudioManager.play("dodge", -1.0)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "dodge", global_position, rotation.y, Vector3.ZERO)
	return true

func try_attack() -> bool:
	if is_dead or hitstun_timer > 0.0 or state_name in ["dodge", "attack", "cast"]:
		return false
	if opponent and is_instance_valid(opponent):
		var to_op := opponent.global_position - global_position
		if to_op.length() < 12.0:
			rotation.y = atan2(-to_op.x, -to_op.z)

	# 体术 4 段连击：左直拳 -> 右重直 -> 宽摆勾拳 -> 高鞭腿 / 回旋踢终结!
	attack_step = (attack_step % 4) + 1
	attack_combo_window = 0.95
	attack_hit_done = false
	state_name = "attack"
	var clip := "Punch_Jab"
	var lunge := 4.5
	var dur := 0.30
	match attack_step:
		1:
			clip = "Punch_Jab"; dur = 0.28; lunge = 4.2
			AudioManager.play("whoosh_light", -1.5)
		2:
			clip = "Punch_Cross"; dur = 0.32; lunge = 5.4
			AudioManager.play("whoosh_light", 0.0)
		3:
			clip = "Punch_Hook"; dur = 0.36; lunge = 6.2
			AudioManager.play("whoosh_heavy", -1.0)
		4:
			clip = "Kick_Roundhouse" if char_id != "gemini" else "Kick_Spinning"
			dur = 0.44; lunge = 8.0
			AudioManager.play("whoosh_heavy", 1.5)

	state_timer = dur
	var fwd := -global_transform.basis.z
	velocity.x = fwd.x * lunge
	velocity.z = fwd.z * lunge
	if attack_step == 4:
		velocity.y = maxf(velocity.y, 4.2)
	_play_anim(clip, 0.04, 1.35)
	if arena_ref and arena_ref.has_method("spawn_slash_arc"):
		arena_ref.spawn_slash_arc(global_position + Vector3(0, 1.05, 0) + fwd * 1.15, rotation.y, char_info["accent"], attack_step >= 3)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "attack_%d" % attack_step, global_position, rotation.y, Vector3.ZERO)
	return true

func _resolve_melee_hit() -> void:
	if opponent == null or not is_instance_valid(opponent) or opponent.is_dead:
		return
	var reach := 3.45 if attack_step == 4 else 2.85
	var dist := global_position.distance_to(opponent.global_position)
	if dist <= reach and opponent.invuln_timer <= 0.0:
		var fwd := -global_transform.basis.z
		var dmg := 42.0 if attack_step == 1 else (54.0 if attack_step == 2 else (68.0 if attack_step == 3 else 98.0))
		if deep_think_timer > 0.0:
			dmg *= 1.3
		var kb := fwd * (4.5 if attack_step < 3 else (7.5 if attack_step == 3 else 13.5)) + Vector3(0, 1.0 if attack_step < 4 else 5.2, 0)
		opponent.take_hit(dmg, kb, attack_step >= 3, self, 0.0)
		ult = minf(max_ult, ult + (7.5 if attack_step < 4 else 14.0))
		mp = minf(max_mp, mp + 6.0)
		combo_count += 1
		combo_decay = 3.2
		combo_changed.emit(combo_count)
		AudioManager.play("hit_heavy" if attack_step >= 3 else "hit_light", 1.0)
		if arena_ref:
			arena_ref.spawn_fx_burst(opponent.global_position + Vector3(0, 1.05, 0), char_info["accent"], 12 if attack_step == 4 else 7, 0.34, 0.35)
			arena_ref.add_screen_shake(0.35 if attack_step == 4 else 0.14)
			if attack_step >= 3:
				arena_ref.trigger_hitstop(0.055 if attack_step == 4 else 0.03)

func try_skill(slot: String) -> bool:
	if is_dead or hitstun_timer > 0.0 or silence_timer > 0.0 or state_name in ["dodge", "cast"]:
		return false
	var sdata: Dictionary = char_info["skills"].get(slot, {})
	if sdata.is_empty():
		return false
	if cooldowns.get(slot, 0.0) > 0.0:
		return false
	var cost := float(sdata.get("cost", 0.0))
	var ult_req := float(sdata.get("ult_req", 0.0))
	if ult_req > 0.0 and ult < ult_req:
		return false
	if mp < cost:
		return false

	mp -= cost
	if ult_req > 0.0:
		ult = 0.0
	else:
		ult = minf(max_ult, ult + float(sdata.get("ult", 10.0)))
	cooldowns[slot] = float(sdata.get("cd", 3.0))

	var aim := get_aim_direction()
	var flat_aim := Vector3(aim.x, 0.0, aim.z).normalized()
	if flat_aim.length_squared() > 0.01:
		rotation.y = atan2(-flat_aim.x, -flat_aim.z)

	_execute_skill(slot, aim)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_skill_event", slot, global_position, rotation.y, aim)
	return true

func _execute_skill(slot: String, aim: Vector3) -> void:
	var dmg_mul := 1.0
	if deep_think_timer > 0.0 and slot != "E":
		dmg_mul = 1.65
		deep_think_timer = 0.0

	var spawn_pos := global_position + Vector3(0, 1.25, 0) + aim * 1.5
	state_name = "cast"
	state_timer = 0.38 if slot != "F" else 0.62

	match char_id:
		"whale":
			if slot == "Q":
				_play_anim("Cast_Forward", 0.05, 1.5)
				AudioManager.play("whoosh_light", 0.5)
				for i in range(-1, 2):
					var d := aim.rotated(Vector3.UP, deg_to_rad(i * 7.5))
					_spawn_proj("orb", spawn_pos, d, 29.0, 52.0 * dmg_mul, 0.72, 2.2, 5.5, 1.2, 0.0, false, Color(0.22, 0.85, 1.0))
			elif slot == "E":
				_play_anim("Domain_Pose", 0.08, 1.3)
				AudioManager.play("buff", 1.5)
				deep_think_timer = 4.5
				mp = minf(max_mp, mp + 32.0)
				if arena_ref: arena_ref.spawn_shockwave(global_position + Vector3(0, 0.2, 0), Color(0.25, 0.90, 1.0), 4.5)
			elif slot == "R":
				_play_anim("Cast_Forward", 0.05, 1.4)
				AudioManager.play("impact_whale", -2.0)
				if opponent and is_instance_valid(opponent):
					var center := opponent.global_position
					if arena_ref:
						arena_ref.spawn_shockwave(center + Vector3(0, 0.2, 0), Color(0.18, 0.72, 1.0), 7.5)
						arena_ref.spawn_fx_burst(center + Vector3(0, 0.9, 0), Color(0.32, 0.88, 1.0), 22, 0.52, 0.65)
					if opponent.invuln_timer <= 0.0:
						var pull := (global_position - opponent.global_position).normalized() * 9.0 + Vector3(0, 4.5, 0)
						opponent.take_hit(92.0 * dmg_mul, pull, true, self, 0.0)
			elif slot == "F":
				# 【招牌大招】巨型发光蓝鲸 (2.9× 人物大!) 瞄准发射!
				_play_anim("Cast_Forward", 0.04, 1.05)
				AudioManager.play("skill_whale", 3.5)
				var w_pos := global_position + Vector3(0, 2.0, 0) + aim * 3.1
				_spawn_proj("giant_whale", w_pos, aim, 23.0, 275.0 * dmg_mul, 2.45, 3.0, 18.0, 8.5, 0.0, true, Color(0.25, 0.86, 1.0), 2.4)
				if arena_ref:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.22, 0.85, 1.0), 8.0)
					arena_ref.add_screen_shake(0.45)

		"claude":
			if slot == "Q":
				_play_anim("Punch_Cross", 0.05, 1.45)
				AudioManager.play("whoosh_heavy", 0.5)
				for i in [-1, 1]:
					var d := aim.rotated(Vector3.UP, deg_to_rad(i * 4.0))
					_spawn_proj("blade", spawn_pos + Vector3(0, i * 0.15, 0), d, 32.0, 62.0 * dmg_mul, 0.9, 2.0, 6.5, 1.0, 0.0, false, Color(1.0, 0.42, 0.30))
			elif slot == "E":
				_play_anim("Domain_Pose", 0.06, 1.4)
				AudioManager.play("shield", 2.0)
				shield_timer = 3.2
				if arena_ref: arena_ref.spawn_shockwave(global_position + Vector3(0, 0.5, 0), Color(1.0, 0.35, 0.25), 5.0)
				if opponent and is_instance_valid(opponent) and global_position.distance_to(opponent.global_position) < 5.5:
					opponent.take_hit(55.0, (opponent.global_position - global_position).normalized() * 14.0 + Vector3(0, 3.0, 0), true, self, 0.0)
			elif slot == "R":
				_play_anim("Cast_Forward", 0.05, 1.4)
				AudioManager.play("skill_fengjin", -3.0)
				if arena_ref:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.5, 0), Color(1.0, 0.15, 0.20), 8.5)
					arena_ref.spawn_fx_burst(spawn_pos, Color(1.0, 0.22, 0.22), 20, 0.45, 0.5)
				if opponent and is_instance_valid(opponent) and global_position.distance_to(opponent.global_position) < 9.5 and opponent.invuln_timer <= 0.0:
					opponent.take_hit(108.0 * dmg_mul, (opponent.global_position - global_position).normalized() * 18.0 + Vector3(0, 5.0, 0), true, self, 1.0)
			elif slot == "F":
				# 【招牌大招】巨型 3D 立体「封禁」双字向前发射（与巨鲸同大 + 沉默封技 3 秒！）
				_play_anim("Cast_Forward", 0.04, 1.0)
				AudioManager.play("skill_fengjin", 3.5)
				var fj_pos := global_position + Vector3(0, 2.0, 0) + aim * 3.0
				_spawn_proj("fengjin", fj_pos, aim, 24.5, 255.0 * dmg_mul, 2.55, 3.0, 20.0, 6.5, 3.0, true, Color(1.0, 0.12, 0.16), 2.2)
				if arena_ref:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(1.0, 0.10, 0.16), 8.2)
					arena_ref.add_screen_shake(0.50)

		"chatgpt":
			if slot == "Q":
				_play_anim("Cast_Forward", 0.05, 1.5)
				AudioManager.play("whoosh_light", 1.0)
				_spawn_proj("orb", spawn_pos, aim, 28.0, 88.0 * dmg_mul, 0.85, 2.5, 7.0, 2.0, 0.0, false, Color(0.86, 0.94, 1.0), 4.5)
			elif slot == "E":
				_play_anim("Dodge", 0.04, 1.7)
				AudioManager.play("dodge", 2.0)
				state_name = "dodge"
				state_timer = 0.36
				invuln_timer = 0.42
				dodge_dir = Vector3(aim.x, 0.0, aim.z).normalized()
				if arena_ref: arena_ref.spawn_fx_burst(global_position + Vector3(0, 1.0, 0), Color(0.85, 0.95, 1.0), 18, 0.42, 0.5)
			elif slot == "R":
				_play_anim("Domain_Pose", 0.06, 1.3)
				AudioManager.play("shield", 1.5)
				_spawn_orbit_orbs()
			elif slot == "F":
				# 【招牌大招】算力碾压 — 五条悟「无量空处」黑洞星空领域展开！
				_play_anim("Domain_Pose", 0.05, 0.95)
				AudioManager.play("skill_domain", 4.0)
				state_timer = 0.9
				invuln_timer = 1.1
				if arena_ref and arena_ref.has_method("activate_domain"):
					arena_ref.activate_domain(self, global_position)

		"gemini":
			if slot == "Q":
				_play_anim("Cast_Forward", 0.05, 1.7)
				AudioManager.play("skill_star", 1.5)
				# 5 颗紫蓝渐变四角星扇形连射!
				for i in range(-2, 3):
					var d := aim.rotated(Vector3.UP, deg_to_rad(i * 6.5))
					_spawn_proj("gemini_star", spawn_pos + Vector3(0, abs(i)*0.08, 0), d, 31.0, 38.0 * dmg_mul, 0.65, 2.2, 4.0, 0.8, 0.0, false, Color(0.76, 0.42, 1.0), 2.8)
			elif slot == "E":
				_play_anim("Dodge", 0.04, 1.9)
				AudioManager.play("skill_star", 0.5)
				if arena_ref: arena_ref.spawn_fx_burst(global_position + Vector3(0, 1.0, 0), Color(0.78, 0.42, 1.0), 18, 0.45, 0.5)
				if opponent and is_instance_valid(opponent):
					var side := (opponent.global_position - global_position).normalized().cross(Vector3.UP)
					var dest := opponent.global_position + side * 3.8 + (global_position - opponent.global_position).normalized() * 1.5
					var flat := Vector2(dest.x, dest.z)
					if flat.length() > GameState.ARENA_RADIUS - 1.5:
						flat = flat.normalized() * (GameState.ARENA_RADIUS - 1.5)
					global_position = Vector3(flat.x, 0.2, flat.y)
				if arena_ref: arena_ref.spawn_fx_burst(global_position + Vector3(0, 1.0, 0), Color(0.92, 0.52, 1.0), 22, 0.48, 0.55)
			elif slot == "R":
				_play_anim("Domain_Pose", 0.05, 1.4)
				AudioManager.play("skill_supernova", 0.5)
				if arena_ref and opponent and is_instance_valid(opponent):
					arena_ref.spawn_star_rain(self, opponent.global_position, 11, 36.0 * dmg_mul)
			elif slot == "F":
				# 【招牌大招】超新星群 — 倾泻 18 颗紫蓝渐变巨型四角星风暴向前轰炸!
				_play_anim("Cast_Forward", 0.04, 1.05)
				AudioManager.play("skill_supernova", 3.5)
				if arena_ref:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.78, 0.42, 1.0), 7.5)
					arena_ref.spawn_gemini_supernova(self, aim, 18, 34.0 * dmg_mul)

func _spawn_proj(type: String, pos: Vector3, dir: Vector3, spd: float, dmg: float, rad: float, life: float, kb: float, ku: float, sil: float, pierce: bool, col: Color, homing: float = 0.0) -> void:
	if arena_ref == null or not arena_ref.has_method("spawn_projectile"):
		return
	arena_ref.spawn_projectile({
		"type": type, "owner": self, "arena": arena_ref, "pos": pos, "dir": dir,
		"speed": spd, "damage": dmg, "radius": rad, "life": life, "knockback": kb,
		"knockup": ku, "silence": sil, "pierce": pierce, "color": col,
		"homing_target": opponent if homing > 0.0 else null, "homing_strength": homing,
	})

func _spawn_orbit_orbs() -> void:
	for o in orbit_orbs:
		if is_instance_valid(o): o.queue_free()
	orbit_orbs.clear()
	orbit_timer = 5.0
	orbit_fire_timer = 0.4
	for i in range(4):
		var m := MeshInstance3D.new()
		var sp := SphereMesh.new(); sp.radius = 0.30; sp.height = 0.60
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.86, 0.96, 1.0)
		m.mesh = sp; m.material_override = mat
		add_child(m)
		orbit_orbs.append(m)

func _update_orbit_orbs(delta: float) -> void:
	orbit_timer -= delta
	orbit_fire_timer -= delta
	for i in range(orbit_orbs.size()):
		var o := orbit_orbs[i]
		if not is_instance_valid(o): continue
		var ang: float = Time.get_ticks_msec() * 0.004 + i * TAU / max(orbit_orbs.size(), 1)
		o.position = Vector3(cos(ang) * 1.65, 1.25 + sin(ang * 2.0) * 0.25, sin(ang) * 1.65)
	if orbit_fire_timer <= 0.0 and opponent and is_instance_valid(opponent) and not opponent.is_dead:
		orbit_fire_timer = 0.85
		var dir := get_aim_direction()
		_spawn_proj("orb", global_position + Vector3(0, 1.4, 0) + dir * 1.4, dir, 27.0, 34.0, 0.6, 2.2, 3.0, 0.8, 0.0, false, Color(0.82, 0.94, 1.0), 5.0)
	if orbit_timer <= 0.0:
		for o in orbit_orbs:
			if is_instance_valid(o): o.queue_free()
		orbit_orbs.clear()

func take_hit(amount: float, impulse: Vector3, heavy: bool, attacker: Node, silence_dur: float = 0.0) -> void:
	if is_dead:
		return
	var final_dmg := amount * (0.25 if shield_timer > 0.0 else 1.0)
	hp = maxf(0.0, hp - final_dmg)
	ult = minf(max_ult, ult + final_dmg * 0.09)
	if silence_dur > 0.0:
		silence_timer = maxf(silence_timer, silence_dur)
		state_badge_changed.emit("封禁中！", Color(1.0, 0.16, 0.22))
	flash_timer = 0.14
	if arena_ref and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 2.05, 0), int(round(final_dmg)), heavy, silence_dur > 0.0)
	hp_changed.emit(hp, max_hp)

	if shield_timer <= 0.0:
		velocity = impulse
		hitstun_timer = 0.42 if heavy else 0.18
		state_name = "hit"
		_play_anim("Hit_Heavy" if heavy else "Hit_Light", 0.04, 1.25)

	if hp <= 0.0:
		is_dead = true
		state_name = "ko"
		_play_anim("KO_Death", 0.08, 1.0)
		AudioManager.play("ko", 3.0)
		defeated.emit(self)

func apply_overload(dur: float) -> void:
	overload_timer = maxf(overload_timer, dur)
	state_badge_changed.emit("信息过载！", Color(0.45, 0.90, 1.0))

func play_victory() -> void:
	state_name = "victory"
	_play_anim("Victory", 0.12, 1.0)

func _clamp_to_arena() -> void:
	var max_r := GameState.ARENA_RADIUS - 0.85
	var flat := Vector2(global_position.x, global_position.z)
	if flat.length() > max_r:
		flat = flat.normalized() * max_r
		global_position.x = flat.x
		global_position.z = flat.y

func _broadcast_net_state(delta: float) -> void:
	if not NetworkManager.is_lan_active() or not is_local_player or NetworkManager.remote_peer_id == 0:
		return
	net_sync_timer += delta
	if net_sync_timer >= 0.033:  # 30Hz 丝滑局域网状态同步!
		net_sync_timer = 0.0
		rpc_id(NetworkManager.remote_peer_id, "_rpc_sync_state", global_position, rotation.y, anim_cur, hp, mp, ult)

@rpc("any_peer", "unreliable_ordered")
func _rpc_sync_state(pos: Vector3, yaw: float, anim: String, rhp: float, rmp: float, rult: float) -> void:
	net_target_pos = pos
	net_target_yaw = yaw
	if anim != "" and anim != anim_cur:
		_play_anim(anim, 0.08, 1.0)
	if absf(rhp - hp) > 1.0:
		hp = rhp
		hp_changed.emit(hp, max_hp)
	mp = rmp
	ult = rult

@rpc("any_peer", "reliable")
func _rpc_anim_event(ev: String, pos: Vector3, yaw: float, _extra: Vector3) -> void:
	global_position = pos
	rotation.y = yaw
	if ev == "dodge":
		_play_anim("Dodge", 0.05, 1.55)
		AudioManager.play("dodge", -1.0)
	elif ev.begins_with("attack_"):
		attack_step = int(ev.split("_")[1])
		var clip := "Punch_Jab" if attack_step == 1 else ("Punch_Cross" if attack_step == 2 else ("Punch_Hook" if attack_step == 3 else "Kick_Roundhouse"))
		_play_anim(clip, 0.04, 1.35)
		AudioManager.play("whoosh_heavy" if attack_step >= 3 else "whoosh_light", 0.0)

@rpc("any_peer", "reliable")
func _rpc_skill_event(slot: String, pos: Vector3, yaw: float, aim: Vector3) -> void:
	global_position = pos
	rotation.y = yaw
	_execute_skill(slot, aim)
