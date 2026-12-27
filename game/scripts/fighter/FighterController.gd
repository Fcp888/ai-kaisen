extends CharacterBody3D
class_name FighterController
## 动漫格斗角色控制器：二阶弹簧体感、三相位连击、闪避取消与 0.18s 全动作输入缓冲。

signal hp_changed(hp: float, max_hp: float)
signal mp_changed(mp: float, max_mp: float)
signal ult_changed(ult: float, max_ult: float)
signal combo_changed(combo: int)
signal state_badge_changed(text: String, color: Color)
signal lock_changed(is_locked: bool)
signal defeated(fighter: FighterController)

@export var fighter_slot: int = 0
@export var char_id: String = "whale"
@export var is_local_player: bool = true
@export var is_ai: bool = false
var team_id: int = 0
var parkour: ParkourController = null
var _parkour_jump_edge: bool = false

var max_hp: float = 1100.0
var hp: float = 1100.0
var max_mp: float = 100.0
var mp: float = 100.0
var ult: float = 35.0
var _ult_was_full := false
var _domain_ready_guard := 0.0
var max_ult: float = 100.0

var move_speed: float = 8.4
var jump_velocity: float = 10.6
var gravity: float = 28.0
var jumps_left: int = 2

var model_root: Node3D = null
var anim_player: AnimationPlayer = null
var arena_ref: Node = null
var opponent: FighterController = null

var is_dead: bool = false
var state_name: String = "idle"
var state_timer: float = 0.0
var anim_cur: String = ""
var invuln_timer: float = 0.0
var _dodge_invulnerable := false
var _training_release_frame := -1
var _perfect_dodge_cd := 0.0
var hitstun_timer: float = 0.0
var silence_timer: float = 0.0
var overload_timer: float = 0.0
var status_popup_cooldown := 0.0
var shield_timer: float = 0.0
var _shield_feedback_cd: float = 0.0
var deep_think_timer: float = 0.0
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
var _body_collider: CollisionShape3D
var _surge_pending := false
var dodge_dir: Vector3 = Vector3.ZERO
var dodge_clip: String = "Dodge"
var attack_step: int = 0
var attack_combo_window: float = 0.0
var attack_hit_done: bool = false
var combo_count: int = 0
var max_combo_reached: int = 0
var total_damage_dealt: float = 0.0
var domains_cast_count: int = 0
var combo_decay: float = 0.0
var flash_timer: float = 0.0
var ghost_timer: float = 0.0
const GHOST_LIFE := 0.24
const GHOST_LIMIT := 3
var _ghosts: Array[MeshInstance3D] = []
var _ghost_next := 0
var _perfect_trail := 0.0
var orbit_orbs: Array[MeshInstance3D] = []
var orbit_timer: float = 0.0
var orbit_fire_timer: float = 0.0

# 领域标签由 ArenaMain 每帧刷新；本控制器只消费标签，不自行判断阵法范围。
var domain_buff_id: String = ""
var domain_debuff_id: String = ""
var last_cast_slot: String = ""
var domain_billing_acc: float = 0.0
var domain_status_text: String = ""

var cooldowns: Dictionary = {"Q": 0.0, "E": 0.0, "R": 0.0, "F": 0.0}
var char_info: Dictionary = {}
var _fighter_ring: MeshInstance3D
var shield_mesh: MeshInstance3D = null
var think_ring: MeshInstance3D = null
var silence_label: Label3D = null
var aim_dir_override: Vector3 = Vector3.ZERO

var net_target_pos: Vector3 = Vector3.ZERO
var net_target_yaw: float = 0.0
var net_sync_timer: float = 0.0

var cam_yaw: float = 0.0
var cam_pitch: float = -0.22
var lock_on: bool = true

# 六类输入共享 0.18s 缓冲；同类新输入刷新旧输入，避免一次按键被执行两次。
const INPUT_BUFFER_WINDOW: float = 0.18
var input_buffer: Array[Dictionary] = []
var wish_dir: Vector3 = Vector3.ZERO
# 360° 虚拟摇杆输入（x 左右、y 前后，长度 [0, 1]）；负 y 对应向前，与键盘 in_vec 约定一致。
var virtual_move_vec: Vector2 = Vector2.ZERO
var _virtual_jump_pending: bool = false

# 实测运动学量：加速度驱动俯仰， yaw 角速度 + 速度驱动压弯。
var prev_flat_vel: Vector3 = Vector3.ZERO
var measured_accel: Vector3 = Vector3.ZERO
var prev_yaw: float = 0.0
var yaw_velocity: float = 0.0

# 二阶弹簧状态（值 + 速度），不是逐帧 lerp 假弹簧。
var spring_pitch: float = 0.0
var spring_pitch_vel: float = 0.0
var spring_roll: float = 0.0
var spring_roll_vel: float = 0.0
var spring_y: float = 0.0
var spring_y_vel: float = 0.0
var spring_stretch: float = 0.0
var spring_stretch_vel: float = 0.0
var spring_yaw: float = 0.0
var spring_yaw_vel: float = 0.0

# 起步 / 刹车 / 起跳 / 落地 / 闪避收势。
var brake_timer: float = 0.0
var brake_duration: float = 0.28
var brake_speed: float = 0.0
var brake_dir: Vector3 = Vector3.ZERO
var brake_dust_done: bool = false
var takeoff_timer: float = 0.0
var landing_timer: float = 0.0
var _squash_left: float = 0.0
var _step_elapsed: float = 0.0
var _hit_light: OmniLight3D
var landing_impact: float = 0.0
var start_dust_cooldown: float = 0.0
var dodge_recovery_timer: float = 0.0

# 闪避冲刺。
var dodge_duration: float = 0.32
var dodge_elapsed: float = 0.0
var ghost_count: int = 0

# 体术：0~0.24 蓄势，0.24~0.52 爆发，0.52~1.0 余韵。
var attack_elapsed: float = 0.0
var attack_duration: float = 0.0
var attack_active_started: bool = false
var remote_action_only: bool = false

# 施法先存招，前摇结束才真正释放，保证大招起手可读。
var cast_slot: String = ""
var cast_aim: Vector3 = Vector3.FORWARD
var cast_elapsed: float = 0.0
var cast_duration: float = 0.0
var cast_release_at: float = 0.0
var cast_fired: bool = false
var hit_direction: Vector3 = Vector3.ZERO
var hitstun_duration: float = 0.0

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	add_child(col)
	_body_collider = col
	prev_yaw = rotation.y
	net_target_pos = global_position
	net_target_yaw = rotation.y

func setup_fighter(id: String, slot: int, local: bool, ai: bool, arena: Node) -> void:
	char_id = id
	fighter_slot = slot
	is_local_player = local
	is_ai = ai
	arena_ref = arena
	add_to_group("fighters")
	if parkour == null:
		parkour = ParkourController.new()
		add_child(parkour)
	parkour.setup(self)
	char_info = GameState.get_char(id)
	max_hp = float(char_info["max_hp"])
	hp = max_hp
	mp = max_mp
	ult = 100.0 if GameState.mode == GameState.GameMode.TRAINING else 35.0
	_ult_was_full = ult >= max_ult
	_domain_ready_guard = 0.0
	move_speed = float(char_info["move_speed"])

	for old_node in [model_root, _fighter_ring, shield_mesh, think_ring, silence_label]:
		if is_instance_valid(old_node):
			old_node.queue_free()
	anim_player = null
	anim_cur = ""
	model_root = Node3D.new()
	add_child(model_root)
	_reset_feel_state()

	var path: String = str(char_info["model"])
	if ResourceLoader.exists(path):
		var sc: PackedScene = load(path) as PackedScene
		if sc != null:
			var inst: Node = sc.instantiate()
			# Blender(-Y 前方) -> glTF export_yup(+Z 前方)；内部翻转 180° 使角色正脸、四肢与动作统一对齐 Godot -Z 前方约定
			model_root.add_child(inst)
			if inst is Node3D:
				(inst as Node3D).rotation.y = PI
			anim_player = _find_anim_player(inst)
			if anim_player != null:
				_configure_loop_anims()
				Cc0Anims.install_on(anim_player)
				_play_anim("Idle", 0.05)

	var ring: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 0.85
	var rm: StandardMaterial3D = StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var base_c: Color = char_info.get("color", Color.WHITE)
	rm.albedo_color = Color(base_c.r, base_c.g, base_c.b, 0.75)
	ring.mesh = tm
	ring.position.y = 0.06
	ring.material_override = rm
	_fighter_ring = ring
	add_child(ring)

	shield_mesh = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 1.25
	sm.height = 2.5
	var shmat: StandardMaterial3D = StandardMaterial3D.new()
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shmat.albedo_color = Color(1.0, 0.36, 0.28, 0.28)
	shmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shield_mesh.mesh = sm
	shield_mesh.position.y = 0.95
	shield_mesh.material_override = shmat
	shield_mesh.visible = false
	add_child(shield_mesh)

	think_ring = MeshInstance3D.new()
	var trm: TorusMesh = TorusMesh.new()
	trm.inner_radius = 1.0
	trm.outer_radius = 1.15
	var tmat: StandardMaterial3D = StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.albedo_color = Color(0.28, 0.92, 1.0)
	think_ring.mesh = trm
	think_ring.position.y = 1.05
	think_ring.material_override = tmat
	think_ring.visible = false
	add_child(think_ring)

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
	prev_yaw = rotation.y
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	lock_changed.emit(lock_on)

func reset_for_new_round(spawn_pos: Vector3, face_pos: Vector3) -> void:
	_training_release_frame = -1
	is_dead = false
	hp = max_hp
	mp = max_mp
	ult = 0.0
	_ult_was_full = false
	_domain_ready_guard = 0.0
	for slot in cooldowns:
		cooldowns[slot] = 0.0
	state_name = "idle"
	state_timer = 0.0
	invuln_timer = 0.0
	_dodge_invulnerable = false
	_perfect_dodge_cd = 0.0
	_perfect_trail = 0.0
	for ghost in _ghosts:
		ghost.hide()
	dodge_elapsed = 0.0
	dodge_dir = Vector3.ZERO
	_surge_pending = false
	ghost_timer = 0.0
	ghost_count = 0
	hitstun_timer = 0.0
	hitstun_duration = 0.0
	hit_direction = Vector3.ZERO
	silence_timer = 0.0
	overload_timer = 0.0
	status_popup_cooldown = 0.0
	shield_timer = 0.0
	_shield_feedback_cd = 0.0
	deep_think_timer = 0.0
	domain_buff_id = ""
	domain_debuff_id = ""
	domain_billing_acc = 0.0
	last_cast_slot = ""
	cast_slot = ""
	cast_elapsed = 0.0
	cast_fired = false
	remote_action_only = false
	attack_step = 0
	attack_combo_window = 0.0
	attack_elapsed = 0.0
	attack_active_started = false
	attack_hit_done = false
	combo_count = 0
	combo_decay = 0.0
	_clear_orbit_orbs()
	orbit_timer = 0.0
	orbit_fire_timer = 0.0
	_reset_feel_state()
	start_dust_cooldown = 0.0
	velocity = Vector3.ZERO
	wish_dir = Vector3.ZERO
	virtual_move_vec = Vector2.ZERO
	aim_dir_override = Vector3.ZERO
	jumps_left = 2
	_parkour_jump_edge = false
	_virtual_jump_pending = false
	if parkour != null:
		parkour.reset_for_new_round()
	global_position = spawn_pos
	var facing := face_pos - spawn_pos
	if not Vector2(facing.x, facing.z).is_zero_approx():
		rotation.y = atan2(-facing.x, -facing.z)
	prev_yaw = rotation.y
	net_target_pos = spawn_pos
	net_target_yaw = rotation.y
	reset_physics_interpolation()
	anim_cur = ""
	_play_anim("Idle", 0.0)
	_update_visual_status(0.0)
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	combo_changed.emit(0)

func _reset_feel_state() -> void:
	prev_flat_vel = Vector3.ZERO
	measured_accel = Vector3.ZERO
	yaw_velocity = 0.0
	spring_pitch = 0.0
	spring_pitch_vel = 0.0
	spring_roll = 0.0
	spring_roll_vel = 0.0
	spring_y = 0.0
	spring_y_vel = 0.0
	spring_stretch = 0.0
	spring_stretch_vel = 0.0
	spring_yaw = 0.0
	spring_yaw_vel = 0.0
	brake_timer = 0.0
	takeoff_timer = 0.0
	landing_timer = 0.0
	_squash_left = 0.0
	_step_elapsed = 0.0
	flash_timer = 0.0
	if is_instance_valid(_hit_light):
		_hit_light.visible = false
	dodge_recovery_timer = 0.0
	input_buffer.clear()

func set_lock_on(enabled: bool, play_sfx: bool = false) -> void:
	if lock_on == enabled:
		return
	lock_on = enabled
	if play_sfx:
		AudioManager.play("ui_click", -2.0)
	lock_changed.emit(lock_on)

func is_soft_locked() -> bool:
	return lock_on

func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n as AnimationPlayer
	for c in n.get_children():
		var found: AnimationPlayer = _find_anim_player(c)
		if found != null:
			return found
	return null

func _configure_loop_anims() -> void:
	if anim_player == null:
		return
	for an in anim_player.get_animation_list():
		var key: String = str(an)
		if key in ["Idle", "Run", "Jump_Air", "Victory"]:
			var animation: Animation = anim_player.get_animation(key)
			if animation != null:
				animation.loop_mode = Animation.LOOP_LINEAR

func _play_anim(aname: String, blend: float = 0.12, speed_s: float = 1.0) -> void:
	if anim_player == null:
		return
	var target: String = aname
	if aname == "Jump_Rise" and anim_player.has_animation("cc0/cc0_ninja_jump"):
		target = "cc0/cc0_ninja_jump"
	elif aname == "Jump_Land" and anim_player.has_animation("cc0/cc0_jump_land"):
		target = "cc0/cc0_jump_land"
	if not anim_player.has_animation(target):
		for k in anim_player.get_animation_list():
			var key: String = str(k)
			if key.contains(aname):
				target = key
				break
	if not anim_player.has_animation(target):
		return
	if anim_cur != target or not anim_player.is_playing():
		anim_cur = target
		anim_player.play(target, blend, speed_s)
	else:
		anim_player.speed_scale = speed_s

func is_training_dodge_frame() -> bool:
	return state_name == "dodge" or (_dodge_invulnerable and invuln_timer > 0.0)

func get_training_frame_state() -> int:
	if hitstun_timer > 0.0 or silence_timer > 0.0 or state_name == "hit":
		return 4
	# 普攻和施法只结算一次，命中停顿期间也只标记实际触发帧。
	if _training_release_frame == Engine.get_physics_frames() or is_training_dodge_frame():
		return 2
	if state_name == "attack":
		return 3 if attack_hit_done else 1
	if state_name == "cast":
		return 3 if cast_fired else 1
	return 0

func _physics_process(delta: float) -> void:
	var dt: float = minf(delta, 0.04)
	if dt <= 0.0:
		return
	if flash_timer > 0.0:
		flash_timer = maxf(0.0, flash_timer - dt)
		if is_instance_valid(_hit_light):
			_hit_light.light_energy *= flash_timer / (flash_timer + dt)
			_hit_light.visible = flash_timer > 0.0
	if is_dead:
		if not is_on_floor():
			velocity.y -= gravity * dt
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * dt)
		move_and_slide()
		_measure_motion(dt)
		_update_procedural_body_lean(dt)
		return

	_tick_timers(dt)
	_perfect_trail = maxf(0.0, _perfect_trail - dt)
	if _perfect_trail > 0.0 or (state_name == "dodge" and ghost_count < 4):
		ghost_timer -= dt
		if ghost_timer <= 0.0:
			_spawn_dodge_ghost()
	_update_visual_status(dt)
	if orbit_timer > 0.0:
		_update_orbit_orbs(dt)

	if NetworkManager.is_lan_active() and not is_local_player:
		_tick_remote_action(dt)
		var old_pos: Vector3 = global_position
		global_position = global_position.lerp(net_target_pos, minf(1.0, dt * 18.0))
		rotation.y = lerp_angle(rotation.y, net_target_yaw, minf(1.0, dt * 18.0))
		velocity = (global_position - old_pos) / dt
		_measure_motion(dt)
		_update_procedural_body_lean(dt)
		return

	var was_on_floor: bool = is_on_floor()
	_parkour_jump_edge = _virtual_jump_pending and not KeybindManager.is_rebind_open
	_virtual_jump_pending = false
	if is_local_player and not is_ai and state_name != "victory":
		_handle_player_input(dt)
	_consume_input_buffer()

	var parkour_active: bool = false
	if parkour != null and hitstun_timer <= 0.0 and state_name not in ["attack", "cast", "dodge", "victory"]:
		parkour_active = parkour.step_traversal(wish_dir, _parkour_jump_edge, dt)
		if parkour_active:
			var p_anim := parkour.get_recommended_anim()
			if p_anim != "":
				_play_anim(p_anim, 0.06, 1.15)
			state_name = "climb" if parkour.is_climbing else ("mantle" if parkour.is_mantling else "jump")
			_consume_input_buffer()

	if not parkour_active:
		if hitstun_timer > 0.0:
			_update_hit_motion(dt)
		elif state_name == "dodge":
			_update_dodge(dt)
		elif state_name == "attack":
			_update_attack(dt)
		elif state_name == "cast":
			_update_cast(dt)
		elif state_name == "victory":
			velocity.x = move_toward(velocity.x, 0.0, 22.0 * dt)
			velocity.z = move_toward(velocity.z, 0.0, 22.0 * dt)
			_play_anim("Victory", 0.12, 1.0)
		else:
			_update_locomotion(dt)

		# 状态尾帧立即消费缓冲，下一物理帧即可进入新动作，无空窗吃键。
		if hitstun_timer <= 0.0 and state_name != "victory":
			_consume_input_buffer()

		var gravity_scale: float = _current_gravity_scale(dt)
		if not was_on_floor:
			velocity.y -= gravity * gravity_scale * dt
		elif velocity.y < 0.0:
			velocity.y = -0.5

	var impact_vy: float = velocity.y
	if not (parkour != null and parkour.is_mantling):
		move_and_slide()
	if _surge_pending:
		if state_name == "dodge":
			_check_surge_contact()
		else:
			_surge_pending = false
	if not was_on_floor and is_on_floor() and impact_vy < -1.5:
		_on_landed(-impact_vy)
	if is_on_floor():
		jumps_left = 2
	_clamp_to_arena()
	_update_step_dust(dt)
	_update_domain_billing(dt)
	_measure_motion(dt)
	_update_procedural_body_lean(dt)
	_broadcast_net_state(dt)

# 领域标签由 ArenaMain 按圈内范围刷新；若本帧角色物理先于 ArenaMain 执行，再向 ArenaMain 复核一次实时距离，
# 确保开放领域出圈瞬间立即停掉 Claude 缓冷/封技与按量计费，而不必多等一帧。
func _is_domain_debuff_live(cid: String) -> bool:
	if domain_debuff_id != cid or is_dead:
		return false
	if is_instance_valid(arena_ref) and arena_ref.has_method("is_domain_debuff_active_on"):
		return bool(arena_ref.call("is_domain_debuff_active_on", self))
	return true

func _tick_timers(dt: float) -> void:
	var cooldown_rate: float = 1.0
	if _is_domain_debuff_live("claude"):
		cooldown_rate *= 0.58
	if domain_buff_id == "gemini":
		cooldown_rate *= 1.60
	var training := is_local_player and GameState.mode == GameState.GameMode.TRAINING
	var zero_cd: bool = training and GameState.training_zero_cd
	var e_was_cooling := float(cooldowns["E"]) > 0.0
	for key in cooldowns:
		cooldowns[key] = 0.0 if zero_cd else maxf(0.0, float(cooldowns[key]) - dt * cooldown_rate)
	if training and GameState.training_infinite_mp:
		mp = max_mp
		ult = max_ult
	else:
		var mp_regen: float = 26.0 if domain_buff_id == "whale" else 11.5
		mp = minf(max_mp, mp + dt * mp_regen)

	_domain_ready_guard = maxf(0.0, _domain_ready_guard - dt)
	var ult_full := ult >= max_ult
	if is_local_player and not is_ai and not zero_cd and not is_dead and hp > 0.0 and state_name not in ["ko", "victory"]:
		if not (arena_ref is ArenaMain and arena_ref.match_state in ["ko", "over"]):
			if e_was_cooling and float(cooldowns["E"]) <= 0.0:
				AudioManager.play_skill_ready(false)
			if ult_full and not _ult_was_full and _domain_ready_guard <= 0.0:
				_domain_ready_guard = 2.0
				AudioManager.play_skill_ready(true)
	_ult_was_full = ult_full

	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)

	invuln_timer = maxf(0.0, invuln_timer - dt)
	_perfect_dodge_cd = maxf(0.0, _perfect_dodge_cd - dt)
	if invuln_timer <= 0.0:
		_dodge_invulnerable = false
	hitstun_timer = maxf(0.0, hitstun_timer - dt)
	silence_timer = maxf(0.0, silence_timer - dt)
	status_popup_cooldown = maxf(0.0, status_popup_cooldown - dt)
	overload_timer = maxf(0.0, overload_timer - dt)
	shield_timer = maxf(0.0, shield_timer - dt)
	_shield_feedback_cd = maxf(0.0, _shield_feedback_cd - dt)
	deep_think_timer = maxf(0.0, deep_think_timer - dt)
	brake_timer = maxf(0.0, brake_timer - dt)
	takeoff_timer = maxf(0.0, takeoff_timer - dt)
	landing_timer = maxf(0.0, landing_timer - dt)
	start_dust_cooldown = maxf(0.0, start_dust_cooldown - dt)
	dodge_recovery_timer = maxf(0.0, dodge_recovery_timer - dt)

	if state_name != "attack" and attack_combo_window > 0.0:
		attack_combo_window = maxf(0.0, attack_combo_window - dt)
		if attack_combo_window <= 0.0:
			attack_step = 0
	if combo_decay > 0.0:
		combo_decay = maxf(0.0, combo_decay - dt)
		if combo_decay <= 0.0:
			combo_count = 0
			combo_changed.emit(0)

	for i in range(input_buffer.size() - 1, -1, -1):
		var entry: Dictionary = input_buffer[i]
		entry["ttl"] = float(entry["ttl"]) - dt
		if float(entry["ttl"]) <= 0.0:
			input_buffer.remove_at(i)

func _update_visual_status(dt: float) -> void:
	if shield_mesh != null:
		shield_mesh.visible = shield_timer > 0.0
		shield_mesh.rotation.y += dt * 2.5
	if think_ring != null:
		think_ring.visible = deep_think_timer > 0.0
		think_ring.rotation.x += dt * 4.0
		think_ring.rotation.y += dt * 5.2
	domain_status_text = ""
	match domain_debuff_id:
		"whale":
			domain_status_text = "按量计费中"
		"claude":
			domain_status_text = "合规审查中"
		"chatgpt":
			domain_status_text = "算力碾压中"
		"gemini":
			domain_status_text = "多模态星穹中"
	if silence_label != null:
		if silence_timer > 0.0:
			silence_label.text = "【封禁中 %.1fs】" % silence_timer
			silence_label.modulate = Color(1.0, 0.16, 0.22)
		elif overload_timer > 0.0:
			silence_label.text = "信息过载！"
			silence_label.modulate = Color(0.45, 0.90, 1.0)
		elif domain_status_text != "":
			silence_label.text = domain_status_text
			silence_label.modulate = Color(1.0, 0.72, 0.30)
		elif deep_think_timer > 0.0:
			silence_label.text = "R1 深度思考 ×1.65"
			silence_label.modulate = Color(0.32, 0.92, 1.0)
		else:
			silence_label.text = ""

func _action_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action)

func _action_just_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)

func _handle_player_input(_dt: float) -> void:
	if KeybindManager.is_rebind_open or (arena_ref != null and arena_ref.has_method("is_match_running") and not arena_ref.is_match_running()):
		wish_dir = Vector3.ZERO
		return
	if _action_just_pressed("lock_toggle"):
		set_lock_on(not lock_on, true)
	wish_dir = _read_wish_direction()
	var dodge_hint: Vector3 = wish_dir
	if dodge_hint.length_squared() < 0.01:
		dodge_hint = Vector3(velocity.x, 0.0, velocity.z)
	if _action_just_pressed("jump"):
		_parkour_jump_edge = true
		if parkour == null or not parkour.is_busy():
			_buffer_action("jump", Vector3.ZERO)
	if _action_just_pressed("dodge"):
		_buffer_action("dodge", dodge_hint)
	if _action_just_pressed("attack"):
		_buffer_action("attack", Vector3.ZERO)
	if _action_just_pressed("skill_q"):
		_buffer_action("skill_q", Vector3.ZERO)
	if _action_just_pressed("skill_e"):
		_buffer_action("skill_e", Vector3.ZERO)
	if _action_just_pressed("skill_r"):
		_buffer_action("skill_r", Vector3.ZERO)
	if _action_just_pressed("skill_f"):
		_buffer_action("skill_f", Vector3.ZERO)

func set_virtual_move(vec: Vector2) -> void:
	virtual_move_vec = vec.limit_length(1.0)

func trigger_virtual_action(action: String) -> void:
	if not is_local_player or is_ai or is_dead or state_name == "victory" or KeybindManager.is_rebind_open:
		return
	if arena_ref != null and arena_ref.has_method("is_match_running") and not arena_ref.is_match_running():
		return
	match action:
		"lock_toggle":
			set_lock_on(not lock_on, true)
		"jump":
			_parkour_jump_edge = true
			_virtual_jump_pending = true
			if parkour == null or not parkour.is_busy():
				_buffer_action("jump", Vector3.ZERO)
		"dodge":
			var dodge_hint: Vector3 = wish_dir
			if dodge_hint.length_squared() < 0.01:
				dodge_hint = Vector3(velocity.x, 0.0, velocity.z)
			_buffer_action("dodge", dodge_hint)
		"attack", "skill_q", "skill_e", "skill_r", "skill_f":
			_buffer_action(action, Vector3.ZERO)

func _read_wish_direction() -> Vector3:
	if KeybindManager.is_rebind_open:
		return Vector3.ZERO
	var kb_vec: Vector2 = Vector2.ZERO
	if _action_pressed("move_forward"):
		kb_vec.y -= 1.0
	if _action_pressed("move_back"):
		kb_vec.y += 1.0
	if _action_pressed("move_left"):
		kb_vec.x -= 1.0
	if _action_pressed("move_right"):
		kb_vec.x += 1.0
	var in_vec: Vector2 = Vector2.ZERO
	if kb_vec.length_squared() > 0.0:
		in_vec = kb_vec.normalized()
	elif virtual_move_vec.length() > 0.14:
		in_vec = virtual_move_vec.limit_length(1.0)
	if in_vec.length_squared() < 0.0001:
		return Vector3.ZERO
	if arena_ref != null and arena_ref.has_method("get_cam_basis"):
		var cam_basis: Basis = arena_ref.get_cam_basis()
		var fwd: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z).normalized()
		var right: Vector3 = Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
		return (fwd * in_vec.y + right * in_vec.x).limit_length(1.0)
	return Vector3(in_vec.x, 0.0, in_vec.y).limit_length(1.0)

func _buffer_action(action: String, dir_hint: Vector3) -> void:
	for entry in input_buffer:
		if str(entry["action"]) == action:
			entry["ttl"] = INPUT_BUFFER_WINDOW
			entry["dir"] = dir_hint
			return
	input_buffer.append({"action": action, "dir": dir_hint, "ttl": INPUT_BUFFER_WINDOW})
	if input_buffer.size() > 8:
		input_buffer.pop_front()

func _consume_input_buffer() -> bool:
	for i in range(input_buffer.size()):
		var entry: Dictionary = input_buffer[i]
		var action: String = str(entry["action"])
		var buffered_dir: Vector3 = entry.get("dir", Vector3.ZERO)
		var succeeded: bool = false
		match action:
			"jump":
				if _can_jump():
					_perform_jump()
					succeeded = true
			"dodge":
				succeeded = try_dodge(buffered_dir)
			"attack":
				succeeded = try_attack()
			"skill_q":
				succeeded = try_skill("Q")
			"skill_e":
				succeeded = try_skill("E")
			"skill_r":
				succeeded = try_skill("R")
			"skill_f":
				succeeded = try_skill("F")
		if succeeded:
			input_buffer.remove_at(i)
			return true
	return false

func _can_jump() -> bool:
	if is_dead or hitstun_timer > 0.0 or overload_timer > 0.0 or jumps_left <= 0:
		return false
	return state_name in ["idle", "run", "jump", "hit"]

func _perform_jump() -> void:
	var second_jump: bool = not is_on_floor()
	velocity.y = jump_velocity * (0.94 if second_jump else 1.0)
	jumps_left -= 1
	state_name = "jump"
	state_timer = 0.0
	brake_timer = 0.0
	takeoff_timer = 0.18
	spring_stretch = minf(spring_stretch, -0.10)
	spring_stretch_vel = 3.0
	spring_y_vel = 1.2
	_play_anim("Jump_Rise", 0.05, 1.25 if second_jump else 1.15)
	_spawn_dust(global_position + Vector3(0, 0.08, 0), _character_accent(), 1.1 if second_jump else 0.8)
	AudioManager.play("whoosh_light", -4.0)

func _update_locomotion(dt: float) -> void:
	if hitstun_timer <= 0.0 and state_name == "hit":
		state_name = "idle"
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var spd_mul: float = 0.40 if overload_timer > 0.0 else 1.0
	if domain_buff_id == "chatgpt":
		spd_mul *= 1.12
	if domain_buff_id == "gemini":
		spd_mul *= 1.25

	if is_local_player and not is_ai:
		var old_speed: float = prev_flat_vel.length()
		var reversing: bool = false
		var to_op_flat := Vector3.ZERO
		if opponent != null and is_instance_valid(opponent):
			var raw_op := opponent.global_position - global_position
			raw_op.y = 0.0
			if raw_op.length_squared() > 0.01:
				to_op_flat = raw_op.normalized()
		# 显式开关式锁敌（异人之下手感）：锁定=始终面向敌人；解锁=100% 自由朝向移动/停留方向

		if wish_dir.length_squared() > 0.01 and flat.length_squared() > 0.2:
			reversing = wish_dir.dot(flat.normalized()) < -0.35
		if is_on_floor() and old_speed > 4.2 and brake_timer <= 0.0:
			if wish_dir.length_squared() < 0.01 or reversing:
				_start_brake(prev_flat_vel)

		if brake_timer > 0.0:
			var brake_decel: float = maxf(22.0, brake_speed / 0.22)
			flat = flat.move_toward(Vector3.ZERO, brake_decel * dt)
			if wish_dir.length_squared() > 0.01 and not reversing:
				brake_timer = 0.0
		elif wish_dir.length_squared() > 0.01:
			if old_speed < 0.65 and start_dust_cooldown <= 0.0 and is_on_floor():
				start_dust_cooldown = 0.32
				spring_pitch_vel -= 1.7
				spring_stretch_vel -= 0.8
				_spawn_dust(global_position + Vector3(0, 0.06, 0), _character_accent(), 0.65)
			var target_vel: Vector3 = wish_dir * move_speed * spd_mul
			flat = flat.move_toward(target_vel, 38.0 * spd_mul * dt)
		else:
			flat = flat.move_toward(Vector3.ZERO, 24.0 * dt)
		var facing: Vector3 = to_op_flat if lock_on else wish_dir
		if facing.length_squared() > 0.01:
			var turn_speed: float = 15.0 if wish_dir.length_squared() > 0.01 else 11.0
			rotation.y = lerp_angle(rotation.y, atan2(-facing.x, -facing.z), minf(1.0, dt * turn_speed))
		velocity.x = flat.x
		velocity.z = flat.z

	if not is_on_floor():
		state_name = "jump"
		if velocity.y > 2.4:
			_play_anim("Jump_Rise", 0.08, 1.1)
		else:
			_play_anim("Jump_Air", 0.12, 1.0)
	elif flat.length() > 0.35:
		state_name = "run"
		if not is_ai:
			_play_anim("Run", 0.10, clampf(0.85 + flat.length() / maxf(move_speed, 1.0) * 0.48, 0.8, 1.55) * spd_mul)
	else:
		state_name = "idle"
		if not is_ai:
			if landing_timer > 0.06:
				_play_anim("Jump_Land", 0.05, 1.25)
			else:
				_play_anim("Idle", 0.14, 1.0)

func _start_brake(from_velocity: Vector3) -> void:
	brake_timer = brake_duration
	brake_speed = from_velocity.length()
	brake_dir = from_velocity.normalized()
	brake_dust_done = false
	spring_pitch_vel -= 3.0
	spring_y_vel -= 1.7
	spring_stretch_vel -= 1.5
	_spawn_dust(global_position + Vector3(0, 0.07, 0), _character_accent(), 1.35)

func _update_step_dust(dt: float) -> void:
	if not is_on_floor() or Vector2(velocity.x, velocity.z).length() <= 5.0:
		_step_elapsed = 0.0
		return
	_step_elapsed += dt
	if _step_elapsed >= 0.26:
		_step_elapsed -= 0.26
		if is_instance_valid(arena_ref) and arena_ref.has_method("spawn_fx_burst"):
			arena_ref.spawn_fx_burst(global_position + Vector3(0, 0.08, 0), Color(0.76, 0.82, 0.90), 2, 0.14, 0.22)

func _on_landed(impact_speed: float) -> void:
	landing_impact = clampf(impact_speed / 15.0, 0.18, 1.0)
	landing_timer = 0.28
	spring_stretch_vel -= 3.2 * landing_impact
	spring_y_vel -= 2.0 * landing_impact
	spring_pitch_vel -= 1.2 * landing_impact
	if impact_speed >= 5.5:
		_squash_left = 0.14
		_spawn_dust(global_position, Color(0.80, 0.86, 0.95), 1.6)
	else:
		_spawn_dust(global_position + Vector3(0, 0.07, 0), _character_accent(), 0.9 + landing_impact * 1.6)

func _current_gravity_scale(dt: float) -> float:
	if state_name == "attack" and attack_step == 4 and attack_duration > 0.0:
		var p: float = clampf(attack_elapsed / attack_duration, 0.0, 1.0)
		if p >= 0.34 and p <= 0.60:
			velocity.y = move_toward(velocity.y, 0.0, 13.0 * dt)
			return 0.16
	if state_name == "cast" and cast_slot == "F" and not cast_fired:
		velocity.y = move_toward(velocity.y, 0.0, 12.0 * dt)
		return 0.20
	return 1.0

func _measure_motion(dt: float) -> void:
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	measured_accel = (flat - prev_flat_vel) / dt
	yaw_velocity = wrapf(rotation.y - prev_yaw, -PI, PI) / dt
	prev_flat_vel = flat
	prev_yaw = rotation.y

func _update_hit_motion(dt: float) -> void:
	state_name = "hit"
	velocity.x = move_toward(velocity.x, 0.0, 18.0 * dt)
	velocity.z = move_toward(velocity.z, 0.0, 18.0 * dt)
	if hitstun_timer <= 0.0:
		state_name = "idle"

func _update_dodge(dt: float) -> void:
	dodge_elapsed += dt
	state_timer = maxf(0.0, dodge_duration - dodge_elapsed)
	var p: float = clampf(dodge_elapsed / maxf(dodge_duration, 0.01), 0.0, 1.0)
	var dash_speed: float = move_speed * lerpf(2.65, 0.72, smoothstep(0.0, 1.0, p))
	velocity.x = dodge_dir.x * dash_speed
	velocity.z = dodge_dir.z * dash_speed
	_play_anim(dodge_clip, 0.04, lerpf(1.65, 0.88, smoothstep(0.55, 1.0, p)))
	if p >= 1.0:
		state_name = "idle"
		state_timer = 0.0
		dodge_recovery_timer = 0.22
		spring_roll_vel += dodge_dir.dot(global_transform.basis.x) * 1.8
		spring_yaw_vel += 1.1
		velocity.x = dodge_dir.x * move_speed * 0.62
		velocity.z = dodge_dir.z * move_speed * 0.62

func _spawn_dodge_ghost() -> void:
	if _ghosts.is_empty():
		var cap := CapsuleMesh.new()
		cap.radius = 0.42
		cap.height = 1.68
		cap.radial_segments = 12
		cap.rings = 4
		for i in GHOST_LIMIT:
			var ghost := MeshInstance3D.new()
			ghost.mesh = cap
			ghost.top_level = true
			ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ghost.material_override = mat
			ghost.hide()
			add_child(ghost)
			_ghosts.append(ghost)
	var echo := _ghosts[_ghost_next]
	_ghost_next = (_ghost_next + 1) % GHOST_LIMIT
	var tint := _character_color()
	if _perfect_trail > 0.0:
		tint = Color("#30efff") if ghost_count % 2 == 0 else Color("#ffda65")
	(echo.material_override as StandardMaterial3D).albedo_color = Color(tint, 0.38)
	echo.global_position = global_position + Vector3.UP * 0.86
	echo.show()
	ghost_count += 1
	ghost_timer = GHOST_LIFE / GHOST_LIMIT

# KO 时角色物理暂停，残影仍需淡出。
func _process(delta: float) -> void:
	for ghost in _ghosts:
		if ghost.visible:
			var mat := ghost.material_override as StandardMaterial3D
			mat.albedo_color.a = maxf(0.0, mat.albedo_color.a - 0.38 * delta / GHOST_LIFE)
			if mat.albedo_color.a <= 0.0:
				ghost.hide()

func _attack_duration(step: int) -> float:
	match step:
		1:
			return 0.42
		2:
			return 0.48
		3:
			return 0.56
		_:
			return 0.86

func _dodge_clip_for_dir(dir: Vector3) -> String:
	var forward_clip := "Dodge"
	if anim_player != null and anim_player.has_animation("cc0/cc0_dodge_fwd"):
		forward_clip = "cc0/cc0_dodge_fwd"
	var flat_dir: Vector3 = _unit_or(Vector3(dir.x, 0.0, dir.z), Vector3.ZERO)
	if flat_dir.length_squared() < 0.01:
		return forward_clip
	var fwd: Vector3 = -global_transform.basis.z
	var right: Vector3 = global_transform.basis.x
	var f_dot: float = flat_dir.dot(fwd)
	var r_dot: float = flat_dir.dot(right)
	if f_dot < -0.55 and anim_player != null and anim_player.has_animation("Dodge_Back"):
		return "Dodge_Back"
	if r_dot < -0.55 and anim_player != null and anim_player.has_animation("Dodge_Left"):
		return "Dodge_Left"
	if r_dot > 0.55 and anim_player != null and anim_player.has_animation("Dodge_Right"):
		return "Dodge_Right"
	return forward_clip

func _attack_clip(step: int) -> String:
	var custom := "Melee_%d" % clampi(step, 1, 4)
	if anim_player != null and anim_player.has_animation(custom):
		return custom
	match step:
		1:
			return "Punch_Jab"
		2:
			return "Punch_Cross"
		3:
			return "Punch_Hook"
		_:
			return "Kick_Spinning" if char_id == "gemini" else "Kick_Roundhouse"

func _attack_lunge(step: int) -> float:
	match step:
		1:
			return 6.0
		2:
			return 8.4
		3:
			return 7.4
		_:
			return 9.0

func _update_attack(dt: float) -> void:
	attack_elapsed += dt
	state_timer = maxf(0.0, attack_duration - attack_elapsed)
	var p: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
	var fwd: Vector3 = -global_transform.basis.z
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)

	if p < 0.24:
		flat = flat.move_toward(-fwd * 0.85, 20.0 * dt)
	elif p < 0.52:
		if not attack_active_started:
			_begin_attack_active()
		var active_p: float = smoothstep(0.24, 0.52, p)
		var lunge: float = _attack_lunge(attack_step) * lerpf(1.0, 0.38, active_p)
		flat = fwd * lunge
		if attack_step == 3:
			flat += global_transform.basis.x * sin(active_p * PI) * 2.2
	else:
		flat = flat.move_toward(fwd * 0.65, 20.0 * dt)

	velocity.x = flat.x
	velocity.z = flat.z
	if not attack_hit_done and p >= 0.34:
		attack_hit_done = true
		if not remote_action_only:
			_resolve_melee_hit()

	var anim_speed: float = 0.65 if p < 0.24 else (1.85 if p < 0.52 else 0.75)
	_play_anim(_attack_clip(attack_step), 0.04, anim_speed)
	if p >= 1.0:
		state_name = "idle"
		state_timer = 0.0
		attack_combo_window = 0.72
		remote_action_only = false
		spring_pitch_vel += 0.65

func _begin_attack_active() -> void:
	attack_active_started = true
	spring_pitch_vel -= 2.0
	spring_stretch_vel += 1.9
	var fwd: Vector3 = -global_transform.basis.z
	if attack_step == 4 and not remote_action_only:
		velocity.y = maxf(velocity.y, 5.8)
		spring_y_vel += 1.8
	AudioManager.play("whoosh_heavy" if attack_step >= 3 else "whoosh_light", 0.0 if attack_step < 4 else 1.5)
	if arena_ref != null and arena_ref.has_method("spawn_slash_arc"):
		arena_ref.spawn_slash_arc(global_position + Vector3(0, 1.05, 0) + fwd * 1.15, rotation.y, _character_accent(), attack_step >= 3)

func _skill_clip(slot: String) -> String:
	if slot == "Q" and anim_player != null and anim_player.has_animation("cc0/cc0_spell_enter"):
		return "cc0/cc0_spell_enter"
	if slot == "F":
		if anim_player != null and anim_player.has_animation("cc0/cc0_domain_raise"):
			return "cc0/cc0_domain_raise"
		if anim_player != null and anim_player.has_animation("Domain_Custom"):
			return "Domain_Custom"
		return "Domain_Pose"
	var custom := "Skill_%s" % slot
	if anim_player != null and anim_player.has_animation(custom):
		return custom
	if slot == "Q" and char_id == "claude":
		return "Punch_Cross"
	if slot == "E" and char_id == "chatgpt":
		return "Dodge"
	if slot == "R" and char_id in ["chatgpt", "gemini"]:
		return "Domain_Pose"
	return "Cast_Forward"

func _begin_cast(slot: String, aim: Vector3) -> void:
	cast_slot = slot
	cast_aim = _unit_or(aim, -global_transform.basis.z)
	cast_elapsed = 0.0
	match slot:
		"F":
			cast_release_at = 0.24
			cast_duration = 0.96
		"E":
			cast_release_at = 0.11 if char_id == "chatgpt" else 0.22
			cast_duration = 0.62 if char_id == "chatgpt" else 0.72
		"R":
			cast_release_at = 0.20
			cast_duration = 0.66
		_:
			cast_release_at = 0.14
			cast_duration = 0.58
	cast_fired = false
	state_name = "cast"
	state_timer = cast_duration
	brake_timer = 0.0
	if slot == "F":
		_dodge_invulnerable = false
		invuln_timer = maxf(invuln_timer, 1.1)
		if is_on_floor() and not remote_action_only:
			velocity.y = maxf(velocity.y, 1.6)
	spring_pitch_vel += 1.0
	spring_y_vel += 0.9 if slot == "F" else 0.35
	_play_anim(_skill_clip(slot), 0.06, 1.05 if slot == "F" else 1.25)

func _cast_anim_speed() -> float:
	if not cast_fired:
		return 1.05
	var release_age := cast_elapsed - cast_release_at
	if cast_slot == "R":
		return lerpf(1.35, 0.92, smoothstep(0.16, 0.28, release_age))
	return 1.35 if release_age < 0.22 else 0.92

func _update_cast(dt: float) -> void:
	cast_elapsed += dt
	state_timer = maxf(0.0, cast_duration - cast_elapsed)
	var flat_aim: Vector3 = _unit_or(Vector3(cast_aim.x, 0.0, cast_aim.z), Vector3.ZERO)
	if not cast_fired:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * dt)
		if cast_elapsed >= cast_release_at:
			cast_fired = true
			_execute_skill(cast_slot, cast_aim)
			spring_pitch_vel -= 3.2 if cast_slot == "F" else 2.0
			spring_stretch_vel += 2.4
			if state_name != "cast":
				return
	else:
		var release_age: float = cast_elapsed - cast_release_at
		var push: Vector3 = flat_aim * (2.4 if release_age < 0.09 else 0.0)
		var recoil: Vector3 = -flat_aim * (3.0 if cast_slot == "F" else 1.35)
		var target: Vector3 = push + recoil * clampf(release_age / 0.20, 0.0, 1.0)
		velocity.x = move_toward(velocity.x, target.x, 22.0 * dt)
		velocity.z = move_toward(velocity.z, target.z, 22.0 * dt)

	_play_anim(_skill_clip(cast_slot), 0.05, _cast_anim_speed())
	if cast_elapsed >= cast_duration:
		state_name = "idle"
		state_timer = 0.0
		cast_slot = ""
		remote_action_only = false
		spring_pitch_vel += 0.8

func _tick_remote_action(dt: float) -> void:
	if state_name == "attack":
		attack_elapsed += dt
		state_timer = maxf(0.0, attack_duration - attack_elapsed)
		var p: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
		if p >= 0.24 and not attack_active_started:
			_begin_attack_active()
		if p >= 0.34:
			attack_hit_done = true
		var anim_speed: float = 0.65 if p < 0.24 else (1.85 if p < 0.52 else 0.75)
		_play_anim(_attack_clip(attack_step), 0.04, anim_speed)
		if p >= 1.0:
			state_name = "idle"
			remote_action_only = false
	elif state_name == "cast":
		cast_elapsed += dt
		state_timer = maxf(0.0, cast_duration - cast_elapsed)
		if not cast_fired and cast_elapsed >= cast_release_at:
			cast_fired = true
			_execute_skill(cast_slot, cast_aim)
		if state_name == "cast":
			_play_anim(_skill_clip(cast_slot), 0.05, _cast_anim_speed())
		if state_name == "cast" and cast_elapsed >= cast_duration:
			state_name = "idle"
			remote_action_only = false
	elif state_name == "dodge":
		dodge_elapsed += dt
		state_timer = maxf(0.0, dodge_duration - dodge_elapsed)
		if dodge_elapsed >= dodge_duration:
			state_name = "idle"
			dodge_recovery_timer = 0.22

func _spring_step(value: float, vel: float, target: float, frequency: float, damping: float, dt: float) -> Vector2:
	var accel: float = frequency * frequency * (target - value) - 2.0 * damping * frequency * vel
	vel += accel * dt
	value += vel * dt
	return Vector2(value, vel)

func _update_procedural_body_lean(dt: float) -> void:
	if model_root == null or not is_instance_valid(model_root):
		return
	var now: float = Time.get_ticks_msec() * 0.001
	var flat_v: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var speed_ratio: float = clampf(flat_v.length() / maxf(move_speed, 1.0), 0.0, 1.8)
	var local_v: Vector3 = global_transform.basis.inverse() * flat_v
	var local_accel: Vector3 = global_transform.basis.inverse() * measured_accel

	var target_pitch: float = clampf(local_accel.z * 0.009, -0.17, 0.17)
	target_pitch += -0.075 * clampf(-local_v.z / maxf(move_speed, 1.0), -1.0, 1.0)
	var target_roll: float = clampf(-yaw_velocity * speed_ratio * 0.048 - local_accel.x * 0.006, -0.30, 0.30)
	var target_yaw: float = 0.0
	var target_y: float = 0.0
	var target_stretch: float = 0.0
	var spin_yaw: float = 0.0

	if speed_ratio > 0.12 and is_on_floor():
		target_y += absf(sin(now * 12.5)) * 0.075 * minf(speed_ratio, 1.2)
	else:
		target_y += sin(now * 2.8) * 0.025
		target_stretch += sin(now * 2.8) * 0.012

	if state_name == "dodge":
		var p: float = clampf(dodge_elapsed / maxf(dodge_duration, 0.01), 0.0, 1.0)
		target_pitch = lerpf(-0.43, -0.20, p)
		target_roll += sin(p * PI) * 0.12
		target_y = -0.08 + 0.04 * p
		target_stretch = -0.08 + 0.12 * sin(p * PI)
	elif state_name == "attack":
		var p: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
		var anticipation: float = smoothstep(0.0, 0.24, p)
		var active: float = smoothstep(0.24, 0.52, p)
		var recovery: float = smoothstep(0.52, 1.0, p)
		match attack_step:
			1:
				if p < 0.24:
					target_pitch = lerpf(0.0, 0.13, anticipation)
					target_yaw = 0.30 * anticipation
					target_stretch = -0.055 * anticipation
				elif p < 0.52:
					target_pitch = lerpf(0.13, -0.31, active)
					target_yaw = lerpf(0.30, -0.43, active)
					target_stretch = 0.07 * sin(active * PI)
				else:
					target_pitch = lerpf(-0.31, 0.035, recovery)
					target_yaw = lerpf(-0.43, 0.0, recovery)
			2:
				if p < 0.24:
					target_pitch = lerpf(0.0, 0.18, anticipation)
					target_yaw = -0.43 * anticipation
					target_stretch = -0.08 * anticipation
					target_y = -0.06 * anticipation
				elif p < 0.52:
					target_pitch = lerpf(0.18, -0.39, active)
					target_yaw = lerpf(-0.43, 0.52, active)
					target_stretch = 0.09 * sin(active * PI)
				else:
					target_pitch = lerpf(-0.39, 0.045, recovery)
					target_yaw = lerpf(0.52, 0.0, recovery)
			3:
				if p < 0.24:
					target_pitch = 0.10 * anticipation
					target_yaw = -0.82 * anticipation
					target_roll += -0.16 * anticipation
					target_stretch = -0.07 * anticipation
				elif p < 0.52:
					target_pitch = lerpf(0.10, -0.27, active)
					target_yaw = lerpf(-0.82, 1.02, active)
					target_roll += lerpf(-0.16, 0.25, active)
				else:
					target_pitch = lerpf(-0.27, 0.03, recovery)
					target_yaw = lerpf(1.02, 0.0, recovery)
					target_roll += 0.25 * (1.0 - recovery)
			4:
				spin_yaw = TAU * smoothstep(0.24, 0.65, p)
				if p < 0.24:
					target_pitch = 0.12 * anticipation
					target_y = -0.17 * anticipation
					target_stretch = -0.13 * anticipation
				elif p < 0.65:
					var spin_p: float = smoothstep(0.24, 0.65, p)
					target_pitch = -0.28 * sin(spin_p * PI)
					target_roll = 0.34 * sin(spin_p * PI)
					target_y = 0.18 * sin(spin_p * PI)
					target_stretch = 0.10 * sin(spin_p * PI)
				else:
					target_pitch = -0.12 * (1.0 - recovery)
					target_y = -0.16 * (1.0 - recovery)
					target_stretch = -0.12 * (1.0 - recovery)
	elif state_name == "cast":
		if not cast_fired:
			var charge: float = clampf(cast_elapsed / maxf(cast_release_at, 0.01), 0.0, 1.0)
			target_pitch = 0.22 * charge
			target_y = (0.32 if cast_slot == "F" else 0.10) * sin(charge * PI * 0.5)
			target_stretch = -0.055 * charge
			target_yaw = -0.20 * charge
		else:
			var q: float = clampf((cast_elapsed - cast_release_at) / maxf(cast_duration - cast_release_at, 0.01), 0.0, 1.0)
			target_pitch = lerpf(-0.34, 0.075, smoothstep(0.0, 1.0, q))
			target_y = (0.25 if cast_slot == "F" else 0.06) * (1.0 - q) - 0.045 * sin(q * PI)
			target_stretch = 0.075 * sin(q * PI)
			target_yaw = lerpf(0.28, 0.0, q)
	elif hitstun_timer > 0.0:
		var local_hit: Vector3 = global_transform.basis.inverse() * hit_direction
		target_pitch = clampf(0.22 + local_hit.z * 0.25, -0.38, 0.42)
		target_roll = clampf(-local_hit.x * 0.32 + sin(now * 47.0) * 0.10, -0.42, 0.42)
		target_yaw = sin(now * 38.0) * 0.07
		target_stretch = -0.07
	elif state_name == "ko":
		target_pitch = 0.75
		target_y = -0.25
		target_stretch = -0.12

	# 跑步急停：先弓背低重心，再由欠阻尼弹簧自然过冲回正。
	if brake_timer > 0.0 and state_name in ["idle", "run", "jump"]:
		var q: float = clampf(1.0 - brake_timer / brake_duration, 0.0, 1.0)
		if q < 0.48:
			var crouch: float = smoothstep(0.0, 0.48, q)
			target_pitch = lerpf(target_pitch, -0.48, crouch)
			target_y = lerpf(target_y, -0.19, crouch)
			target_stretch = lerpf(target_stretch, -0.12, crouch)
		else:
			var recover: float = smoothstep(0.48, 1.0, q)
			target_pitch = lerpf(-0.48, 0.065, recover)
			target_y = lerpf(-0.19, 0.025, recover)
			target_stretch = lerpf(-0.12, 0.025, recover)
		if q > 0.42 and not brake_dust_done:
			brake_dust_done = true
			_spawn_dust(global_position + Vector3(0, 0.06, 0), _character_accent(), 0.85)

	if landing_timer > 0.0 and state_name in ["idle", "run", "jump"]:
		var left: float = landing_timer / 0.28
		target_y -= 0.17 * landing_impact * left
		target_stretch -= 0.18 * landing_impact * left
		target_pitch -= 0.16 * landing_impact * left
	if takeoff_timer > 0.0 and state_name in ["idle", "run", "jump"]:
		var jump_p: float = 1.0 - takeoff_timer / 0.18
		target_stretch += -0.12 if jump_p < 0.24 else 0.13 * (1.0 - jump_p)
	if dodge_recovery_timer > 0.0 and state_name in ["idle", "run"]:
		var left: float = dodge_recovery_timer / 0.22
		target_yaw += 0.20 * left
		target_roll += 0.13 * left
		target_pitch += 0.07 * left
	if flash_timer > 0.0:
		target_stretch -= 0.09 * clampf(flash_timer / 0.05, 0.0, 1.0)
	# 面对面战斗视线偏向：仅锁定模式下，上身倾向微微追踪对手；自由朝向模式下保持纯粹手动朝向
	if lock_on and state_name in ["idle", "run", "jump", "dodge"] and opponent != null and is_instance_valid(opponent):
		var to_op_g: Vector3 = opponent.global_position - global_position
		if to_op_g.length_squared() > 0.04:
			var rel_ang: float = wrapf(atan2(-to_op_g.x, -to_op_g.z) - rotation.y, -PI, PI)
			target_yaw += clampf(rel_ang * 0.45, -0.28, 0.28)

	var damping: float = 0.50 if brake_timer > 0.0 or landing_timer > 0.0 else 0.68
	var result: Vector2 = _spring_step(spring_pitch, spring_pitch_vel, target_pitch, 18.0, damping, dt)
	spring_pitch = clampf(result.x, -0.65, 0.65)
	spring_pitch_vel = result.y
	result = _spring_step(spring_roll, spring_roll_vel, target_roll, 16.0, damping, dt)
	spring_roll = clampf(result.x, -0.48, 0.48)
	spring_roll_vel = result.y
	result = _spring_step(spring_y, spring_y_vel, target_y, 20.0, damping, dt)
	spring_y = clampf(result.x, -0.32, 0.42)
	spring_y_vel = result.y
	var stretch_freq: float = 27.0 if (flash_timer > 0.0 or hitstun_timer > 0.0) else 22.0
	var stretch_damp: float = 0.82 if (flash_timer > 0.0 or hitstun_timer > 0.0) else damping
	result = _spring_step(spring_stretch, spring_stretch_vel, target_stretch, stretch_freq, stretch_damp, dt)
	spring_stretch = clampf(result.x, -0.24, 0.22)
	spring_stretch_vel = result.y
	result = _spring_step(spring_yaw, spring_yaw_vel, target_yaw, 18.0, 0.62, dt)
	spring_yaw = result.x
	spring_yaw_vel = result.y

	model_root.rotation.x = spring_pitch
	model_root.rotation.z = spring_roll
	model_root.rotation.y = spin_yaw if state_name == "attack" and attack_step == 4 else spring_yaw
	model_root.position.y = spring_y
	var width: float = 1.0 - spring_stretch * 0.42
	model_root.scale = Vector3(width, maxf(0.76, 1.0 + spring_stretch), width)
	if _squash_left > 0.0:
		var recovery: float = smoothstep(0.0, 0.14, 0.14 - _squash_left)
		model_root.scale *= Vector3(1.09, 0.90, 1.09).lerp(Vector3.ONE, recovery)
		_squash_left = maxf(0.0, _squash_left - dt)

func _update_domain_billing(dt: float) -> void:
	var flat_speed: float = Vector2(velocity.x, velocity.z).length()
	if not _is_domain_debuff_live("whale") or flat_speed <= 0.8 or is_dead:
		domain_billing_acc = 0.0
		return
	var speed_factor: float = flat_speed / maxf(move_speed, 0.01)
	domain_billing_acc += dt * speed_factor
	while domain_billing_acc >= 0.35 and not is_dead:
		domain_billing_acc -= 0.35
		take_domain_drain(6.0, 4.0)

func _character_color() -> Color:
	var col: Color = char_info.get("color", Color.WHITE)
	return col

func _character_accent() -> Color:
	var col: Color = char_info.get("accent", _character_color())
	return col

func _spawn_dust(pos: Vector3, col: Color, radius: float) -> void:
	if arena_ref == null:
		return
	if arena_ref.has_method("spawn_dust_ring"):
		arena_ref.spawn_dust_ring(pos, col, radius)
	elif arena_ref.has_method("spawn_fx_burst"):
		arena_ref.spawn_fx_burst(pos, Color(col, 0.55), maxi(4, int(radius * 5.0)), 0.24, 0.32)

func _face_free_input() -> void:
	if wish_dir.length_squared() > 0.04:
		rotation.y = atan2(-wish_dir.x, -wish_dir.z)

func _unit_or(direction: Vector3, fallback: Vector3) -> Vector3:
	if not direction.is_finite() or direction.is_zero_approx():
		return fallback
	return direction.normalized()

func _flat_dodge_direction(direction: Vector3) -> Vector3:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if not flat.is_finite() or flat.is_zero_approx():
		flat = -global_transform.basis.z
		flat.y = 0.0
	return _unit_or(flat, Vector3.FORWARD)

func get_aim_direction() -> Vector3:
	if aim_dir_override.is_finite() and aim_dir_override.length_squared() > 0.01:
		return aim_dir_override.normalized()
	if (is_ai or lock_on) and opponent != null and is_instance_valid(opponent):
		var to_op: Vector3 = (opponent.global_position + Vector3(0, 1.0, 0)) - (global_position + Vector3(0, 1.1, 0))
		if to_op.is_finite() and not to_op.is_zero_approx():
			return to_op.normalized()
	return _unit_or(-global_transform.basis.z, Vector3.FORWARD)

func try_dodge(dir_hint: Vector3) -> bool:
	if is_dead or hitstun_timer > 0.0 or state_name == "dodge" or state_name == "victory":
		return false
	if state_name == "attack":
		var p: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
		if not attack_hit_done and p < 0.52:
			return false
	elif state_name == "cast":
		var p: float = clampf(cast_elapsed / maxf(cast_duration, 0.01), 0.0, 1.0)
		if not cast_fired or p < 0.65:
			return false

	dodge_dir = _flat_dodge_direction(dir_hint)
	if is_ai or not lock_on:
		rotation.y = atan2(-dodge_dir.x, -dodge_dir.z)
	state_name = "dodge"
	dodge_duration = 0.32
	dodge_elapsed = 0.0
	state_timer = dodge_duration
	_dodge_invulnerable = true
	invuln_timer = 0.36
	ghost_timer = 0.0
	ghost_count = 0
	brake_timer = 0.0
	dodge_recovery_timer = 0.0
	remote_action_only = false
	spring_pitch_vel -= 2.2
	spring_stretch_vel -= 1.2
	_spawn_dodge_ghost()
	dodge_clip = _dodge_clip_for_dir(dodge_dir)
	_play_anim(dodge_clip, 0.04, 1.65)
	AudioManager.play("dodge", -1.0)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "dodge", global_position, rotation.y, dodge_dir)
	return true

func try_attack() -> bool:
	if is_dead or hitstun_timer > 0.0 or state_name == "victory":
		return false
	if state_name in ["attack", "cast"]:
		return false
	if state_name == "dodge" and state_timer > 0.09:
		return false
	if state_name not in ["idle", "run", "jump", "hit", "dodge"]:
		return false
	if is_ai or lock_on:
		if opponent != null and is_instance_valid(opponent):
			var to_op: Vector3 = opponent.global_position - global_position
			if to_op.length() <= 16.0 and not Vector2(to_op.x, to_op.z).is_zero_approx():
				rotation.y = atan2(-to_op.x, -to_op.z)
	else:
		_face_free_input()

	attack_step = (attack_step % 4) + 1
	attack_combo_window = 0.0
	attack_hit_done = false
	attack_active_started = false
	attack_elapsed = 0.0
	attack_duration = _attack_duration(attack_step)
	remote_action_only = false
	state_name = "attack"
	state_timer = attack_duration
	brake_timer = 0.0
	dodge_recovery_timer = 0.0
	velocity.x *= 0.55
	velocity.z *= 0.55
	spring_yaw_vel += -0.7 if attack_step % 2 == 1 else 0.7
	_play_anim(_attack_clip(attack_step), 0.04, 0.65)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "attack_%d" % attack_step, global_position, rotation.y, Vector3.ZERO)
	if _is_domain_debuff_live("whale"):
		take_domain_drain(6.0, 3.0)
	return true

func _play_sfx(sound: String, pitch: float, volume_db: float) -> void:
	AudioManager._play_sound(sound, volume_db, 0.0, pitch)

func _resolve_melee_hit() -> void:
	_training_release_frame = Engine.get_physics_frames()
	var reach: float = 3.45 if attack_step == 4 else 2.85
	var fwd: Vector3 = -global_transform.basis.z
	var dmg: float = 42.0 if attack_step == 1 else (54.0 if attack_step == 2 else (68.0 if attack_step == 3 else 98.0))
	if deep_think_timer > 0.0:
		dmg *= 1.3
	if domain_buff_id == "whale":
		dmg *= 1.20
	if arena_ref != null and arena_ref.get("arena_builder") != null and arena_ref.arena_builder.has_method("query_hit_destructibles"):
		arena_ref.arena_builder.query_hit_destructibles(global_position + fwd * 1.55 + Vector3(0, 1.0, 0), 1.85, dmg)
	var targets: Array = arena_ref.get_fighters() if (arena_ref != null and arena_ref.has_method("get_fighters")) else ([opponent] if opponent != null else [])
	var hit_any := false
	var p := Feel.get_melee_profile(attack_step)
	var palette := Feel.get_accent_pair(char_id)
	for cand in targets:
		var foe := cand as FighterController
		if foe == null or foe == self or not is_instance_valid(foe) or foe.is_dead:
			continue
		if GameState.are_allies(team_id, foe.team_id, GameState.match_format):
			continue
		var dist: float = global_position.distance_to(foe.global_position)
		if dist <= reach and not foe._blocks_hit(self):
			var kb: Vector3 = fwd * (4.5 if attack_step < 3 else (7.5 if attack_step == 3 else 13.5)) + Vector3(0, 1.0 if attack_step < 4 else 5.2, 0)
			foe.take_hit(dmg, kb, attack_step >= 3, self, 0.0, p)
			if arena_ref != null:
				var hit_dir := Feel.safe_hit_dir(global_position, foe.global_position, fwd)
				arena_ref.spawn_combat_burst(foe.global_position + Vector3.UP * 1.05, hit_dir,
					palette.primary, palette.core, p.ring_scale, p.ring_count, p.spark_count, attack_step == 4)
				if not hit_any:
					arena_ref.trigger_camera_punch(hit_dir, p.shake, p.fov_kick)
					arena_ref.trigger_hitstop(p.hitstop)
			hit_any = true
	if hit_any:
		ult = minf(max_ult, ult + (7.5 if attack_step < 4 else 14.0))
		mp = minf(max_mp, mp + 6.0)
		combo_count += 1
		max_combo_reached = maxi(max_combo_reached, combo_count)
		combo_decay = 3.2
		combo_changed.emit(combo_count)
		_play_sfx("hit_heavy" if attack_step >= 3 else "hit_light", p.sfx_pitch, p.sfx_db)
		# 本地玩家差异化震动：轻击 10ms，重击/第4段终结 24ms
		_vibrate_mobile(24 if attack_step >= 3 else 10)

# 龙翼仅检测原胶囊与敌方的重叠，不触发伤害或完美闪避判定。
func _check_surge_contact() -> void:
	if not is_instance_valid(arena_ref):
		return
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _body_collider.shape
	query.transform = _body_collider.global_transform
	query.collision_mask = 2
	query.exclude = [get_rid()]
	for contact in get_world_3d().direct_space_state.intersect_shape(query):
		var foe := contact.collider as FighterController
		if foe == null or foe.is_dead or foe.invuln_timer > 0.0:
			continue
		if GameState.are_allies(team_id, foe.team_id, GameState.match_format):
			continue
		_surge_pending = false
		var p := Feel.get_skill_profile("chatgpt", "E")
		var hit_pos := foe.global_position + Vector3.UP
		var hit_dir := Feel.safe_hit_dir(Vector3.ZERO, dodge_dir, -global_basis.z)
		# ArenaMain 在爆发内部按同一配置调用 trigger_camera_punch。
		arena_ref.spawn_dragon_surge_hit(hit_pos, hit_dir)
		if GameState.mode != GameState.GameMode.TRAINING:
			arena_ref.trigger_hitstop(p.hit_hitstop)
		return

func try_skill(slot: String) -> bool:
	slot = slot.to_upper()
	var can_attack_cancel: bool = state_name == "attack" and attack_hit_done
	if is_dead or hitstun_timer > 0.0 or silence_timer > 0.0 or (state_name in ["dodge", "cast", "victory"]) or (state_name == "attack" and not can_attack_cancel):
		return false
	var skills: Dictionary = char_info.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	if sdata.is_empty() or float(cooldowns.get(slot, 0.0)) > 0.0:
		return false
	var cost: float = float(sdata.get("cost", 0.0))
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	if ult_req > 0.0 and ult < ult_req:
		return false
	if mp < cost:
		return false
	if _is_domain_debuff_live("claude") and slot != "F" and slot == last_cast_slot:
		silence_timer = maxf(silence_timer, 1.05)
		show_combat_status("封禁!", Color("#ff3455"))
		state_badge_changed.emit("违规连发！封禁 1.0s", Color(1.0, 0.16, 0.22))
		return false
	if slot == "F" and arena_ref != null:
		if arena_ref.has_method("is_clash_active") and arena_ref.is_clash_active():
			show_combat_status("阵法对顶中!", Color("#ffda65"))
			return false
		if arena_ref.has_method("is_domain_active") and arena_ref.is_domain_active() and arena_ref.has_method("get_domain_owner"):
			var d_owner: Variant = arena_ref.get_domain_owner()
			if d_owner == self:
				show_combat_status("领域展开中!", _character_accent())
				return false
			if d_owner is FighterController and GameState.are_allies(team_id, (d_owner as FighterController).team_id, GameState.match_format):
				show_combat_status("友方领域中!", _character_accent())
				return false

	mp -= cost
	if ult_req > 0.0:
		ult = 0.0
		_ult_was_full = false
	else:
		ult = minf(max_ult, ult + float(sdata.get("ult", 10.0)))
	cooldowns[slot] = float(sdata.get("cd", 3.0))
	last_cast_slot = slot
	if not is_ai and not lock_on:
		_face_free_input()
	var aim: Vector3 = get_aim_direction()
	if (is_ai or lock_on) and not Vector2(aim.x, aim.z).is_zero_approx():
		rotation.y = atan2(-aim.x, -aim.z)
	remote_action_only = false
	_begin_cast(slot, aim)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_skill_event", slot, global_position, rotation.y, aim)
	if _is_domain_debuff_live("whale") and slot != "F":
		take_domain_drain(16.0, 8.0)
	return true

func _activate_domain() -> void:
	domains_cast_count += 1
	state_timer = maxf(state_timer, 0.72)
	cast_duration = maxf(cast_duration, cast_elapsed + 0.72)
	_dodge_invulnerable = false
	invuln_timer = 1.1
	_play_anim(_skill_clip("F"), 0.05, 1.0)
	AudioManager.play("skill_domain", 4.0)
	_vibrate_mobile(40)
	if arena_ref != null and arena_ref.has_method("activate_domain"):
		arena_ref.activate_domain(self, global_position)

func _resolve_living_enemy() -> FighterController:
	if opponent != null and is_instance_valid(opponent) and not opponent.is_dead:
		return opponent
	if arena_ref != null and arena_ref.has_method("get_fighters"):
		var best: FighterController = null
		var best_d := INF
		for cand in arena_ref.get_fighters():
			var foe := cand as FighterController
			if foe == null or foe == self or not is_instance_valid(foe) or foe.is_dead:
				continue
			if GameState.are_allies(team_id, foe.team_id, GameState.match_format):
				continue
			var d := global_position.distance_squared_to(foe.global_position)
			if d < best_d:
				best_d = d
				best = foe
		return best
	return null

func _execute_skill(slot: String, aim: Vector3) -> void:
	_training_release_frame = Engine.get_physics_frames()
	var dmg_mul: float = 1.20 if domain_buff_id == "whale" else 1.0
	if deep_think_timer > 0.0:
		dmg_mul *= 1.65
		deep_think_timer = 0.0
	var spawn_pos: Vector3 = global_position + Vector3(0, 1.25, 0) + aim * 1.5

	if slot == "R" and is_instance_valid(arena_ref) and arena_ref.has_method("spawn_skill_cast_burst"):
		arena_ref.spawn_skill_cast_burst(self, char_id, "R")

	match char_id:
		"whale":
			if slot == "Q":
				AudioManager.play("whoosh_light", 0.5)
				for i in range(-1, 2):
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 7.5))
					_spawn_proj("orb", spawn_pos, d, 29.0, 52.0 * dmg_mul, 0.72, 2.2, 5.5, 1.2, 0.0, false, Color(0.22, 0.85, 1.0))
			elif slot == "E":
				AudioManager.play("skill_whale", 3.5)
				var w_pos: Vector3 = global_position + Vector3(0, 2.0, 0) + aim * 3.1
				_spawn_proj("giant_whale", w_pos, aim, 23.0, 114.0 * dmg_mul, 2.15, 2.4, 14.0, 5.5, 0.0, true, Color(0.25, 0.86, 1.0), 2.2)
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.22, 0.85, 1.0), 8.0)
					if is_local_player and arena_ref.get("hud") != null and arena_ref.hud.has_method("set_screen_fx"):
						arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("impact_whale", -2.0)
				var target_w := _resolve_living_enemy()
				if target_w != null:
					var center: Vector3 = target_w.global_position
					if arena_ref != null:
						arena_ref.spawn_shockwave(center + Vector3(0, 0.2, 0), Color(0.18, 0.72, 1.0), 7.5)
						arena_ref.spawn_fx_burst(center + Vector3(0, 0.9, 0), Color(0.32, 0.88, 1.0), 22, 0.52, 0.65)
					if not target_w._blocks_hit(self):
						var pull: Vector3 = _unit_or(global_position - target_w.global_position, Vector3.ZERO) * 9.0 + Vector3(0, 4.5, 0)
						target_w.take_hit(92.0 * dmg_mul, pull, true, self, 0.0)
			elif slot == "F":
				_activate_domain()

		"claude":
			if slot == "Q":
				AudioManager.play("whoosh_heavy", 0.5)
				for i in [-1, 1]:
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 4.0))
					_spawn_proj("blade", spawn_pos + Vector3(0, float(i) * 0.15, 0), d, 32.0, 62.0 * dmg_mul, 0.9, 2.0, 6.5, 1.0, 0.0, false, Color(1.0, 0.42, 0.30))
			elif slot == "E":
				AudioManager.play("skill_fengjin", 3.5)
				var fj_pos: Vector3 = global_position + Vector3(0, 2.0, 0) + aim * 3.0
				_spawn_proj("fengjin", fj_pos, aim, 24.5, 118.0 * dmg_mul, 2.15, 2.4, 14.5, 4.5, 1.28, true, Color(1.0, 0.12, 0.16), 2.0)
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(1.0, 0.10, 0.16), 8.2)
					if is_local_player and arena_ref.get("hud") != null and arena_ref.hud.has_method("set_screen_fx"):
						arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("skill_fengjin", -3.0)
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.5, 0), Color(1.0, 0.15, 0.20), 8.5)
					arena_ref.spawn_fx_burst(spawn_pos, Color(1.0, 0.22, 0.22), 20, 0.45, 0.5)
				var r_targets: Array = arena_ref.get_fighters() if (arena_ref != null and arena_ref.has_method("get_fighters")) else ([opponent] if opponent != null else [])
				for cand in r_targets:
					var foe := cand as FighterController
					if foe == null or foe == self or not is_instance_valid(foe) or foe.is_dead:
						continue
					if GameState.are_allies(team_id, foe.team_id, GameState.match_format):
						continue
					if global_position.distance_to(foe.global_position) < 9.5 and not foe._blocks_hit(self):
						var away := foe.global_position - global_position
						var push_dir := away.normalized() if away.length_squared() > 0.01 else -global_transform.basis.z
						foe.take_hit(108.0 * dmg_mul, push_dir * 18.0 + Vector3(0, 5.0, 0), true, self, 1.0)
			elif slot == "F":
				_activate_domain()

		"chatgpt":
			if slot == "Q":
				AudioManager.play("whoosh_light", 1.0)
				_spawn_proj("orb", spawn_pos, aim, 28.0, 112.0 * dmg_mul, 0.85, 2.5, 7.0, 2.0, 0.0, false, Color(0.86, 0.94, 1.0), 4.5)
			elif slot == "E":
				dodge_clip = _skill_clip("E")
				_play_anim(dodge_clip, 0.04, 1.35)
				AudioManager.play("dodge", 2.0)
				state_name = "dodge"
				dodge_duration = 0.36
				dodge_elapsed = 0.0
				state_timer = dodge_duration
				_dodge_invulnerable = true
				invuln_timer = 0.42
				ghost_count = 0
				ghost_timer = 0.0
				dodge_dir = _flat_dodge_direction(aim)
				_spawn_dodge_ghost()
				if arena_ref != null:
					_surge_pending = true
					arena_ref.spawn_skill_cast_burst(self, char_id, "E")
			elif slot == "R":
				AudioManager.play("shield", 1.5)
				_spawn_orbit_orbs()
			elif slot == "F":
				_activate_domain()

		"gemini":
			if slot == "Q":
				AudioManager.play("skill_star", 1.5)
				for i in range(-2, 3):
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 6.5))
					_spawn_proj("gemini_star", spawn_pos + Vector3(0, absi(i) * 0.08, 0), d, 31.0, 40.0 * dmg_mul, 0.65, 2.2, 4.0, 0.8, 0.0, false, Color(0.76, 0.42, 1.0), 2.8)
			elif slot == "E":
				AudioManager.play("skill_supernova", 3.5)
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.78, 0.42, 1.0), 7.5)
					arena_ref.spawn_gemini_supernova(self, aim, 7, 21.0 * dmg_mul)
					if is_local_player and arena_ref.get("hud") != null and arena_ref.hud.has_method("set_screen_fx"):
						arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("skill_supernova", 0.5)
				var target_g := _resolve_living_enemy()
				if arena_ref != null and target_g != null:
					arena_ref.spawn_star_rain(self, target_g.global_position, 11, 36.0 * dmg_mul)
			elif slot == "F":
				_activate_domain()

func _spawn_proj(type: String, pos: Vector3, dir: Vector3, spd: float, dmg: float, rad: float, life: float, kb: float, ku: float, sil: float, pierce: bool, col: Color, homing: float = 0.0) -> void:
	if arena_ref == null or not arena_ref.has_method("spawn_projectile"):
		return
	arena_ref.spawn_projectile({
		"type": type, "owner": self, "arena": arena_ref, "pos": pos, "dir": dir,
		"speed": spd, "damage": dmg, "radius": rad, "life": life, "knockback": kb,
		"knockup": ku, "silence": sil, "pierce": pierce, "color": col,
		"homing_target": opponent if homing > 0.0 else null, "homing_strength": homing,
	})

func _clear_orbit_orbs() -> void:
	for orb in orbit_orbs:
		if is_instance_valid(orb):
			orb.queue_free()
	orbit_orbs.clear()

func _spawn_orbit_orbs() -> void:
	_clear_orbit_orbs()
	orbit_timer = 5.0
	orbit_fire_timer = 0.4
	for i in range(4):
		var orb: MeshInstance3D = MeshInstance3D.new()
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = 0.30
		sphere.height = 0.60
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.86, 0.96, 1.0)
		orb.mesh = sphere
		orb.material_override = mat
		add_child(orb)
		orbit_orbs.append(orb)

func _update_orbit_orbs(dt: float) -> void:
	orbit_timer -= dt
	orbit_fire_timer -= dt
	for i in range(orbit_orbs.size()):
		var orb: MeshInstance3D = orbit_orbs[i]
		if not is_instance_valid(orb):
			continue
		var ang: float = Time.get_ticks_msec() * 0.004 + float(i) * TAU / float(maxi(orbit_orbs.size(), 1))
		orb.position = Vector3(cos(ang) * 1.65, 1.25 + sin(ang * 2.0) * 0.25, sin(ang) * 1.65)
	if orbit_fire_timer <= 0.0 and opponent != null and is_instance_valid(opponent) and not opponent.is_dead:
		orbit_fire_timer = 0.85
		var dir: Vector3 = get_aim_direction()
		_spawn_proj("orb", global_position + Vector3(0, 1.4, 0) + dir * 1.4, dir, 27.0, 39.0, 0.6, 2.2, 3.0, 0.8, 0.0, false, Color(0.82, 0.94, 1.0), 5.0)
	if orbit_timer <= 0.0:
		for orb in orbit_orbs:
			if is_instance_valid(orb):
				orb.queue_free()
		orbit_orbs.clear()

func collect_pickup(kind: String, amount: float) -> void:
	if is_dead:
		return
	match kind:
		"hp":
			hp = minf(max_hp, hp + amount)
			hp_changed.emit(hp, max_hp)
			state_badge_changed.emit("生命 +%d" % int(amount), Color(0.28, 0.96, 0.56))
			if is_instance_valid(arena_ref) and arena_ref.has_method("spawn_status_text"):
				arena_ref.spawn_status_text(global_position, "+%d 生命!" % int(amount), Color(0.28, 0.96, 0.56))
		"ult":
			ult = minf(max_ult, ult + amount)
			ult_changed.emit(ult, max_ult)
			state_badge_changed.emit("能量 +%d%%" % int(amount), Color(1.0, 0.84, 0.28))
			if is_instance_valid(arena_ref) and arena_ref.has_method("spawn_status_text"):
				arena_ref.spawn_status_text(global_position, "+%d%% 能量!" % int(amount), Color(1.0, 0.84, 0.28))
		_:
			mp = minf(max_mp, mp + amount)
			mp_changed.emit(mp, max_mp)
			state_badge_changed.emit("法力 +%d" % int(amount), Color(0.28, 0.82, 1.0))
			if is_instance_valid(arena_ref) and arena_ref.has_method("spawn_status_text"):
				arena_ref.spawn_status_text(global_position, "+%d 法力!" % int(amount), Color(0.28, 0.82, 1.0))

func show_combat_status(message: String, tint: Color, use_shared_cooldown: bool = true) -> void:
	if status_popup_cooldown > 0.0 or not is_instance_valid(arena_ref) or not arena_ref.has_method("spawn_status_text"):
		return
	if use_shared_cooldown:
		status_popup_cooldown = 0.75
	arena_ref.spawn_status_text(global_position, message, tint)

# 闪避无敌比动作略长，领域无敌不触发奖励。
func _blocks_hit(attacker: Node) -> bool:
	if invuln_timer <= 0.0:
		return false
	if _dodge_invulnerable and not is_dead and _perfect_dodge_cd <= 0.0:
		if attacker is FighterController and GameState.are_allies(team_id, attacker.team_id, GameState.match_format):
			return true
		_on_perfect_dodge(attacker)
	return true

func _on_perfect_dodge(_attacker: Node) -> void:
	_perfect_dodge_cd = 1.0
	_perfect_trail = 0.45
	_spawn_dodge_ghost()
	mp = minf(max_mp, mp + 18.0)
	ult = minf(max_ult, ult + 10.0)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	_flash_body(0.45, Color("#30efff"), 2.4)
	if is_instance_valid(arena_ref):
		var gold := Color("#ffda65")
		if arena_ref.has_method("spawn_status_text"):
			arena_ref.spawn_status_text(global_position, "极限闪避!", gold)
		elif arena_ref.has_method("spawn_status_popup"):
			arena_ref.spawn_status_popup(global_position, "极限闪避!", gold)
		if arena_ref is Node3D:
			StageProps.spawn_ring(arena_ref, global_position + Vector3(0, 0.14, 0),
				Color(0.24, 0.92, 1.0, 0.85), 0.45, 2.55, 0.24, Vector3.ZERO, 0.08, Color(1.0, 0.84, 0.36, 0.72))
		if arena_ref.has_method("on_fighter_perfect_dodge"):
			arena_ref.on_fighter_perfect_dodge(self)
	AudioManager.play_perfect_dodge()
	_vibrate_mobile(20)

func _vibrate_mobile(ms: int) -> void:
	if not GameState.is_haptics_enabled():
		return
	if is_local_player and not is_ai and (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
		Input.vibrate_handheld(ms)

func _flash_body(duration: float, tint: Color, energy: float) -> void:
	flash_timer = duration
	if not is_instance_valid(_hit_light):
		_hit_light = OmniLight3D.new()
		_hit_light.position = Vector3(0, 1.1, -0.65)
		_hit_light.omni_range = 1.8
		add_child(_hit_light)
	_hit_light.light_color = tint
	_hit_light.light_energy = energy
	_hit_light.visible = true

# 沿击飞反方向在击中点迸出方向性火花：只复用 arena_ref.spawn_fx_burst，不新增网格资产。
func _spawn_directional_hit_sparks(impulse: Vector3, heavy: bool) -> void:
	if not is_instance_valid(arena_ref) or not arena_ref.has_method("spawn_fx_burst"):
		return
	var spray_dir := Vector3(-impulse.x, 0.0, -impulse.z)
	if spray_dir.length_squared() < 0.0001:
		spray_dir = Vector3(-global_transform.basis.z.x, 0.0, -global_transform.basis.z.z)
	spray_dir = spray_dir.normalized() if spray_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var side := spray_dir.cross(Vector3.UP).normalized()
	var hit_point := global_position + Vector3(0, 1.05, 0)
	var fx_list: Variant = arena_ref.get("fx_particles")
	var fx_start: int = fx_list.size() if fx_list is Array else -1
	# 沿主轴错位排布小尺寸短寿命火簇形成定向带；若场地暴露 fx_particles 则赋予定向初速使火花真正沿轴飞出
	arena_ref.spawn_fx_burst(hit_point, Color(1.0, 0.92, 0.68) if heavy else Color(1.0, 0.96, 0.80), 7 if heavy else 4, 0.13 if heavy else 0.10, 0.20 if heavy else 0.15)
	arena_ref.spawn_fx_burst(hit_point + spray_dir * (0.32 if heavy else 0.22), _character_accent().lightened(0.38), 5 if heavy else 3, 0.10 if heavy else 0.08, 0.18 if heavy else 0.13)
	if fx_start >= 0 and fx_list is Array and fx_list.size() > fx_start:
		for i in range(fx_start, fx_list.size()):
			if fx_list[i] is Dictionary:
				fx_list[i]["vel"] = spray_dir * randf_range(9.0, 15.0 if heavy else 11.0) + side * randf_range(-2.4, 2.4) + Vector3.UP * randf_range(0.6, 3.2)

func take_hit(amount: float, impulse: Vector3, heavy: bool, attacker: Node, silence_dur: float = 0.0, melee: Dictionary = {}) -> void:
	if is_dead:
		return
	if attacker != null and attacker != self and attacker is FighterController:
		if GameState.are_allies(team_id, (attacker as FighterController).team_id, GameState.match_format):
			return
	if _blocks_hit(attacker):
		return
	var damage_mul: float = 0.65 if domain_buff_id == "claude" else 1.0
	if shield_timer > 0.0:
		damage_mul = minf(damage_mul, 0.25)
	var final_dmg: float = amount * damage_mul
	if attacker != null and arena_ref != null and arena_ref.has_method("report_clash_damage"):
		arena_ref.report_clash_damage(attacker, final_dmg)
	var hp_before := hp
	hp = maxf(0.0, hp - final_dmg)
	if attacker is FighterController and attacker != self:
		attacker.total_damage_dealt += maxf(0.0, hp_before - hp)
	ult = minf(max_ult, ult + final_dmg * 0.09)
	if silence_dur > 0.0:
		silence_timer = maxf(silence_timer, silence_dur)
		show_combat_status("封禁!", Color("#ff3455"))
		state_badge_changed.emit("封禁中！", Color(1.0, 0.16, 0.22))
	# 弹体只传递施法者和原始伤害，使用领域落星的同一常量区分普通星弹。
	elif attacker is FighterController and attacker.char_id == "gemini" and is_equal_approx(amount, ArenaMain.GEMINI_DOMAIN_STAR_DAMAGE):
		show_combat_status("星阵落击!", Color("#c28aff"))
	if shield_timer > 0.0 and final_dmg > 0.0:
		_flash_body(0.11, Color(0.56, 0.95, 1.0), 1.55)
		if is_instance_valid(arena_ref) and arena_ref is Node3D:
			StageProps.spawn_ring(arena_ref, global_position + Vector3(0, 1.05, 0),
				Color(0.56, 0.95, 1.0, 0.9), 0.42, 1.18, 0.16)
		AudioManager.play("shield", -3.5, 0.08)
		if _shield_feedback_cd <= 0.0:
			_shield_feedback_cd = 0.45
			if silence_dur <= 0.0:
				# 护盾提示不占用后续封禁等状态的冷却。
				show_combat_status("护盾减伤", Color("#78F2FF"), false)
	else:
		var strength := float(melee.get("flash_strength", 0.85 if heavy else 0.48))
		var duration := float(melee.get("flash_duration", 0.11 if heavy else 0.075))
		_flash_body(duration, Color.WHITE, 0.6 + strength * 4.0)
	if not impulse.is_finite():
		impulse = Vector3.ZERO
	if melee.is_empty():
		_spawn_directional_hit_sparks(impulse, heavy)
	if heavy:
		_vibrate_mobile(18)
	if arena_ref != null and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 2.05, 0), int(round(final_dmg)), heavy, silence_dur > 0.0)
	hp_changed.emit(hp, max_hp)

	if shield_timer <= 0.0:
		if parkour != null and (parkour.is_climbing or parkour.is_mantling):
			parkour.cancel_traversal()
		velocity = impulse
		hit_direction = _unit_or(Vector3(impulse.x, 0.0, impulse.z), Vector3.ZERO)
		hitstun_timer = 0.42 if heavy else 0.18
		hitstun_duration = hitstun_timer
		state_name = "hit"
		state_timer = hitstun_timer
		cast_slot = ""
		cast_fired = true
		brake_timer = 0.0
		var recoil := float(melee.get("knockback_feedback", 1.5 if heavy else 1.0))
		var local_hit := global_basis.inverse() * hit_direction
		spring_pitch_vel += (1.2 + local_hit.z * 0.65) * recoil
		spring_roll_vel -= local_hit.x * 1.3 * recoil
		# 受击压扁：命中帧立即给出压缩量与压缩初速，随后由高阻尼弹簧快速回弹
		spring_stretch = minf(spring_stretch, -0.15 if heavy else -0.09)
		spring_stretch_vel = -4.2 if heavy else -2.4
		if heavy:
			_squash_left = 0.14
		_spawn_dust(global_position + Vector3(0, 0.06, 0), _character_accent(), 1.2 if heavy else 0.65)
		_play_anim("Hit_Heavy" if heavy else "Hit_Light", 0.04, 1.25)

	if hp <= 0.0:
		_finish_ko()

func take_domain_drain(hp_dmg: float, mp_loss: float) -> void:
	if is_dead or invuln_timer > 0.0:
		return
	if hp_dmg > 0.0 or (mp_loss > 0.0 and mp > 0.0):
		show_combat_status("-Token!", Color("#39efff"))
	var hp_before := hp
	hp = maxf(0.0, hp - maxf(0.0, hp_dmg))
	if hp < hp_before and arena_ref != null and arena_ref.has_method("get_domain_owner"):
		var caster := arena_ref.get_domain_owner() as FighterController
		if caster != null and caster != self and not GameState.are_allies(team_id, caster.team_id, GameState.match_format):
			caster.total_damage_dealt += hp_before - hp
	mp = maxf(0.0, mp - maxf(0.0, mp_loss))
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	if hp_dmg > 0.0 and arena_ref != null and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 1.90, 0), int(round(hp_dmg)), false, false)
	if hp <= 0.0:
		_finish_ko()

func _finish_ko() -> void:
	if is_dead:
		return
	is_dead = true
	if parkour != null and (parkour.is_climbing or parkour.is_mantling):
		parkour.cancel_traversal()
	hitstun_timer = 0.0
	state_name = "ko"
	input_buffer.clear()
	_play_anim("KO_Death", 0.08, 1.0)
	AudioManager.play("ko", 3.0)
	defeated.emit(self)

func apply_overload(dur: float) -> void:
	overload_timer = maxf(overload_timer, dur)
	state_badge_changed.emit("信息过载！", Color(0.45, 0.90, 1.0))

func play_victory() -> void:
	state_name = "victory"
	input_buffer.clear()
	velocity.x = 0.0
	velocity.z = 0.0
	_play_anim("Victory", 0.12, 1.0)

func _effective_arena_radius() -> float:
	# 优先取实际构建舞台半径（超大场 arena_builder.arena_radius 约 53m），缺失时回退 GameState 动态半径接口。
	if is_instance_valid(arena_ref):
		if arena_ref.has_method("get_arena_radius"):
			var helper_r := float(arena_ref.call("get_arena_radius"))
			if helper_r > 0.0:
				return helper_r
		var builder: Variant = arena_ref.get("arena_builder")
		if builder != null and is_instance_valid(builder):
			var built_r := float(builder.get("arena_radius"))
			if built_r > 0.0:
				return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

func _clamp_to_arena() -> void:
	var max_r: float = maxf(1.0, _effective_arena_radius() - 0.85)
	var flat: Vector2 = Vector2(global_position.x, global_position.z)
	if flat.length() > max_r:
		flat = flat.normalized() * max_r
		global_position.x = flat.x
		global_position.z = flat.y
	if global_position.y < -3.5:
		global_position.y = 0.5
		velocity.y = 0.0

func _broadcast_net_state(dt: float) -> void:
	if not NetworkManager.is_lan_active() or not is_local_player or multiplayer.get_peers().is_empty():
		return
	net_sync_timer += dt
	if net_sync_timer >= 0.033:
		net_sync_timer = 0.0
		rpc("_rpc_sync_state", global_position, rotation.y, anim_cur, hp, mp, ult)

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
	remote_action_only = true
	if ev == "dodge":
		state_name = "dodge"
		dodge_duration = 0.32
		dodge_elapsed = 0.0
		state_timer = dodge_duration
		ghost_timer = 0.0
		ghost_count = 0
		dodge_dir = _flat_dodge_direction(_extra if _extra.length_squared() > 0.01 else Vector3.ZERO)
		dodge_clip = _dodge_clip_for_dir(dodge_dir)
		_spawn_dodge_ghost()
		_play_anim(dodge_clip, 0.04, 1.65)
		AudioManager.play("dodge", -1.0)
	elif ev.begins_with("attack_"):
		attack_step = int(ev.split("_")[1])
		attack_elapsed = 0.0
		attack_duration = _attack_duration(attack_step)
		state_timer = attack_duration
		attack_hit_done = false
		attack_active_started = false
		state_name = "attack"
		_play_anim(_attack_clip(attack_step), 0.04, 0.65)

@rpc("any_peer", "reliable")
func _rpc_skill_event(slot: String, pos: Vector3, yaw: float, aim: Vector3) -> void:
	global_position = pos
	rotation.y = yaw
	remote_action_only = true
	_begin_cast(slot, aim)
