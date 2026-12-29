extends CharacterBody3D
class_name FighterController
## 动漫格斗角色控制器：二阶弹簧体感、三相位连击、闪避取消与全动作输入缓冲。

signal hp_changed(hp: float, max_hp: float)
signal mp_changed(mp: float, max_mp: float)
signal ult_changed(ult: float, max_ult: float)
signal combo_changed(combo: int)
signal state_badge_changed(text: String, color: Color)
signal lock_changed(is_locked: bool)
signal defeated(fighter: FighterController)
## 空中资源配额变化（HUD 连跳/空闪豆点）：跳数与空闪数在任何变化、落地、起跳、重置时广播。
signal air_charges_changed(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int)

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
## 空中资源配额：地面起跳 + 1 次空中二段跳；蹬墙反跳补 1 次；翻越/弹跳风柱/落地回满。
const MAX_JUMPS: int = 2
## 每次滞空允许 1 次空中 Shift 位移；落地/蹬墙/翻越/风柱自动刷新。地面 Shift 不消耗空中次数。
const MAX_AIR_DASHES: int = 1
const COYOTE_TIME: float = 0.11
var jumps_left: int = MAX_JUMPS
var air_dashes_left: int = MAX_AIR_DASHES
var _coyote_timer: float = 0.0

var model_root: Node3D = null
var anim_player: AnimationPlayer = null
var arena_ref: Node = null
var opponent: FighterController = null

var is_dead: bool = false
var state_name: String = "idle"
var state_timer: float = 0.0
var anim_cur: String = ""
var _clip_start_speed := 1.0
var _local_hitstop_until_usec := 0
var _local_hitstop_scale := 1.0
var _local_hitstop_base_anim_speed := 1.0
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
const SkeletonRig = preload("res://scripts/fighter/FighterSkeletonRig.gd")
const SPELL_ENTER := "cc0/cc0_spell_enter"
const SPELL_SHOOT := "cc0/cc0_spell_shoot"
const LAND_FALLBACK := "cc0/cc0_jump_land"
const DODGE_FALLBACK := "cc0/cc0_dodge_fwd"
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
var _body_collider: CollisionShape3D
var _skeleton_rig: SkeletonRig = SkeletonRig.new()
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
var _flash_until_usec := 0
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

var lock_on: bool = true

# 六类输入共享统一缓冲；同类新输入刷新旧输入，避免一次按键被执行两次。消费时按优先级排序。
const INPUT_BUFFER_WINDOW: float = 0.22
const INPUT_PRIORITY: Dictionary = {
	"skill_f": 0, "dodge": 1, "jump": 2, "skill_e": 3, "skill_r": 4, "skill_q": 5, "attack": 6,
}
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
var _breath_phase := 0.0
var _coast_left := 0.0
var _coast_velocity := Vector3.ZERO

# 起步 / 刹车 / 起跳 / 落地 / 闪避收势。
var brake_timer: float = 0.0
var brake_duration: float = 0.28
var brake_speed: float = 0.0
var brake_dir: Vector3 = Vector3.ZERO
var brake_dust_done: bool = false
const TAKEOFF_TIME := 0.18
const LANDING_TIME := 0.28
const LANDING_SQUASH_TIME := 0.12
const RUN_THRESHOLD := 0.35
const MIN_STRETCH := -0.055
const MAX_STRETCH := 0.045
var takeoff_timer: float = 0.0
var landing_timer: float = 0.0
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
var _pending_cast_refund: Dictionary = {}
var _pre_domain_invuln := 0.0
var _pre_domain_dodge := false
var hit_direction: Vector3 = Vector3.ZERO
var hitstun_duration: float = 0.0

func _ready() -> void:
	# 在 AnimationPlayer 本帧采样后恢复速度，短至 16ms 的星弹也能压住一帧。物理顺序不变。
	process_priority = 1
	collision_layer = 2
	collision_mask = 1
	# CharacterBody3D 抗卡边：更小的安全边距让胶囊贴近直角时不被提前顶开；
	# 低滑移角 + 更大的可站立坡角 + 不在斜坡上急停，共同消除 90° 边角"吸住"与半空急停。
	safe_margin = 0.04
	wall_min_slide_angle = deg_to_rad(10.0)
	floor_max_angle = deg_to_rad(50.0)
	floor_stop_on_slope = false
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

func _exit_tree() -> void:
	clear_local_hitstop()
	_skeleton_rig.dispose()

func setup_fighter(id: String, slot: int, local: bool, ai: bool, arena: Node) -> void:
	clear_local_hitstop()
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
	_skeleton_rig.bind(model_root)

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
	clear_local_hitstop()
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
	cast_duration = 0.0
	cast_release_at = 0.0
	cast_aim = Vector3.FORWARD
	cast_fired = false
	_pre_domain_invuln = 0.0
	_pre_domain_dodge = false
	_pending_cast_refund.clear()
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
	jumps_left = MAX_JUMPS
	air_dashes_left = MAX_AIR_DASHES
	_coyote_timer = 0.0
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
	_skeleton_rig.reset_for_round()
	_update_visual_status(0.0)
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	combo_changed.emit(0)
	_emit_air_charges()

func _reset_feel_state() -> void:
	prev_flat_vel = Vector3.ZERO
	measured_accel = Vector3.ZERO
	yaw_velocity = 0.0
	brake_timer = 0.0
	brake_speed = 0.0
	brake_dir = Vector3.ZERO
	brake_dust_done = false
	_step_elapsed = 0.0
	flash_timer = 0.0
	_flash_until_usec = 0
	if is_instance_valid(_hit_light):
		_hit_light.visible = false
	input_buffer.clear()
	_reset_visual_pose()

# 结算和回合介绍期间物理帧可能暂停，不能等下一帧再回正。
func _reset_visual_pose() -> void:
	if is_instance_valid(model_root):
		model_root.transform = Transform3D.IDENTITY
	_breath_phase = float(fighter_slot) * 1.37
	_coast_left = 0.0
	_coast_velocity = Vector3.ZERO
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
	takeoff_timer = 0.0
	landing_timer = 0.0
	landing_impact = 0.0
	dodge_recovery_timer = 0.0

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

func _anim_blend(target: String, requested: float) -> float:
	if requested <= 0.0 or anim_cur.is_empty():
		return 0.0
	if target == "Run" and anim_cur == "Idle":
		return 0.15
	if target == "Idle" and anim_cur == "Run":
		return 0.20
	if target in ["Idle", "Run"]:
		if anim_cur.begins_with("Hit_"):
			return 0.14
		return 0.16 if target == "Idle" else 0.15
	if target == "Jump_Air":
		return 0.12 if anim_cur.begins_with("Hit_") else 0.11
	if target.begins_with("Hit_"):
		return 0.035
	if target.begins_with("Melee_") or target.begins_with("Punch_") or target.begins_with("Kick_"):
		return 0.09 if anim_cur.begins_with("Melee_") else 0.065
	if target == SPELL_SHOOT:
		return 0.05
	if target == SPELL_ENTER or target.begins_with("Skill_"):
		return 0.065
	return requested

func _has_anim(clip: String) -> bool:
	return is_instance_valid(anim_player) and anim_player.has_animation(clip)

func _clip_length(clip: String) -> float:
	if not _has_anim(clip):
		return 0.0
	var animation := anim_player.get_animation(clip)
	return animation.length if animation != null else 0.0

func is_local_hitstop_active() -> bool:
	return _local_hitstop_until_usec > 0

func clear_local_hitstop() -> void:
	if is_local_hitstop_active() and is_instance_valid(anim_player):
		anim_player.speed_scale = _local_hitstop_base_anim_speed
	_local_hitstop_until_usec = 0
	_local_hitstop_scale = 1.0
	_local_hitstop_base_anim_speed = 1.0

func apply_local_hitstop(duration: float, time_scale: float = 0.2, black_flash: bool = false, flash_strength: float = 0.9) -> void:
	if is_dead or hp <= 0.0 or state_name == "victory" or is_queued_for_deletion():
		return
	if not is_finite(duration) or duration <= 0.0 or not is_finite(time_scale):
		return
	var now := Time.get_ticks_usec()
	# 两次命中之间可能还没跑到 _process。过期的慢速不能带进下一次命中。
	if is_local_hitstop_active() and now >= _local_hitstop_until_usec:
		clear_local_hitstop()
	if not is_local_hitstop_active() and is_instance_valid(anim_player):
		_local_hitstop_base_anim_speed = anim_player.speed_scale if is_finite(anim_player.speed_scale) else 1.0
	# 取较晚的绝对截止时间，等价于取最长剩余时间，不受全局变速和物理帧暂停影响。
	var span := maxi(1, roundi(minf(duration, Feel.MAX_LOCAL_HITSTOP) * 1_000_000.0))
	_local_hitstop_until_usec = maxi(_local_hitstop_until_usec, now + span)
	_local_hitstop_scale = minf(_local_hitstop_scale, clampf(time_scale, Feel.MIN_LOCAL_TIME_SCALE, 1.0))
	if is_instance_valid(anim_player):
		anim_player.speed_scale = _local_hitstop_base_anim_speed * _local_hitstop_scale
	# 黑闪不截短终结技命中光，也不覆盖护盾的蓝色减伤反馈。
	if black_flash and shield_timer <= 0.0:
		var strength := clampf(flash_strength, 0.0, 1.0) if is_finite(flash_strength) else 0.9
		_flash_body(maxf(flash_timer, minf(duration, Feel.BLACK_FLASH_SECONDS)), Color.WHITE, 0.6 + strength * 4.0)

# 同片调速和切片都从未压速的倍率计算，恢复时跟随当前动作。
func _set_base_anim_speed(base_speed: float) -> void:
	_local_hitstop_base_anim_speed = base_speed
	anim_player.speed_scale = base_speed * _local_hitstop_scale

func _play_anim(aname: String, blend: float = 0.12, speed_s: float = 1.0, restart: bool = false) -> void:
	if not is_instance_valid(anim_player):
		return
	# FighterAI 也会直接请求待机或跑步，避免同帧盖掉落地缓冲。
	if is_ai and landing_timer > 0.0 and aname in ["Idle", "Run"] and blend > 0.0:
		if _should_play_landing(Vector2(velocity.x, velocity.z).length()):
			return
	var target: String = aname
	if not anim_player.has_animation(aname):
		if aname == "Jump_Rise" and anim_player.has_animation("cc0/cc0_ninja_jump"):
			target = "cc0/cc0_ninja_jump"
		elif aname == "Jump_Land" and anim_player.has_animation(LAND_FALLBACK):
			target = LAND_FALLBACK
			# 只有 1.25 秒的 CC0 备用片需要加速，原生落地仅 0.47 秒。
			speed_s = 2.65
		else:
			for k in anim_player.get_animation_list():
				var key: String = str(k)
				if key.contains(aname):
					target = key
					break
			if not anim_player.has_animation(target):
				return
	var rate := clampf(speed_s, 0.05, 4.0) if is_finite(speed_s) else 1.0
	var same_clip := anim_cur == target
	if same_clip and not restart:
		# play 的片段倍率与全局倍率相乘。只补偿变速差，单次动作播完保持尾姿。
		if anim_player.is_playing():
			_set_base_anim_speed(rate / _clip_start_speed)
		return
	var fade := _anim_blend(target, blend)
	anim_cur = target
	_clip_start_speed = rate
	_set_base_anim_speed(1.0)
	anim_player.play(target, fade, rate)
	if same_clip or blend == 0.0:
		anim_player.seek(0.0, blend == 0.0)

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
	if not is_finite(delta) or dt <= 0.0:
		return
	if is_dead:
		if not is_on_floor():
			velocity.y -= gravity * dt
		velocity.x = move_toward(velocity.x, 0.0, 10.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 10.0 * dt)
		move_and_slide()
		_measure_motion(dt)
		_update_procedural_body_lean(dt)
		_skeleton_rig.tick(self, dt)
		return

	# 外部直接施加的硬直或封技可能短于一帧，先处理前摇中断再扣计时器。
	if state_name == "cast" and not cast_fired and (hitstun_timer > 0.0 or silence_timer > 0.0):
		_abort_cast()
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
		if _surge_pending and state_name == "dodge":
			_check_surge_contact()
		velocity = (global_position - old_pos) / dt
		_measure_motion(dt)
		_update_procedural_body_lean(dt)
		_skeleton_rig.tick(self, dt)
		return

	var was_on_floor: bool = is_on_floor()
	_parkour_jump_edge = _virtual_jump_pending and not KeybindManager.is_rebind_open
	_virtual_jump_pending = false
	if is_local_player and not is_ai and state_name != "victory":
		_handle_player_input(dt)
	_consume_input_buffer()
	if is_dead:
		return

	var parkour_active: bool = false
	if parkour != null and hitstun_timer <= 0.0 and state_name not in ["attack", "cast", "dodge", "victory"]:
		parkour_active = parkour.step_traversal(wish_dir, _parkour_jump_edge and overload_timer <= 0.0, dt)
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
		if not is_dead and hitstun_timer <= 0.0 and state_name != "victory":
			_consume_input_buffer()

		var gravity_scale: float = _current_gravity_scale(dt)
		if not was_on_floor:
			velocity.y -= gravity * gravity_scale * dt
		elif velocity.y < 0.0:
			velocity.y = -0.5

	if is_dead:
		return
	var impact_vy: float = velocity.y
	var mantling: bool = parkour != null and parkour.is_mantling
	if not mantling:
		move_and_slide()
	# 跳跃 / 空中 Shift 闪现撞上建筑上沿或 90° 边角：在物理移动后立即尝试顺滑登台。
	# 包括 dodge 状态（parkour.step_traversal 平时被 dodge 排除），避免闪现死卡在角上。
	var edge_assist_ok: bool = (not mantling and parkour != null and not is_on_floor() and hitstun_timer <= 0.0
		and state_name in ["jump", "dodge", "climb"] and not parkour.is_climbing)
	if edge_assist_ok:
		var move_hint := wish_dir if wish_dir.length_squared() > 0.04 else Vector3(velocity.x, 0.0, velocity.z)
		if move_hint.length_squared() > 0.04 and parkour.try_edge_assist(move_hint, dt):
			_consume_input_buffer()
	if _surge_pending:
		if state_name == "dodge":
			_check_surge_contact()
		else:
			_surge_pending = false
	var landed_this_frame: bool = not was_on_floor and is_on_floor()
	if landed_this_frame and impact_vy < -1.5:
		_on_landed(-impact_vy)
	# 土狼时间：脚刚离开平台边缘仍保留 0.11s 地面跳资格；落地则回满空中资源。
	if is_on_floor():
		var charges_changed := jumps_left != MAX_JUMPS or air_dashes_left != MAX_AIR_DASHES
		jumps_left = MAX_JUMPS
		air_dashes_left = MAX_AIR_DASHES
		_coyote_timer = COYOTE_TIME
		if charges_changed or landed_this_frame:
			_emit_air_charges()
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - dt)
	_clamp_to_arena()
	_update_step_dust(dt)
	_update_domain_billing(dt)
	_measure_motion(dt)
	_update_procedural_body_lean(dt)
	_skeleton_rig.tick(self, dt)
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
			if ult_full and _pending_cast_refund.is_empty() and not _ult_was_full and _domain_ready_guard <= 0.0:
				_domain_ready_guard = 2.0
				AudioManager.play_skill_ready(true)
	if _pending_cast_refund.is_empty():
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
	# 按优先级排序消费：skill_f > dodge > jump > skill_e/r/q > attack，杜绝动作衔接掉键。
	if input_buffer.is_empty():
		return false
	var order: Array[int] = []
	for i in range(input_buffer.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var pa: int = int(INPUT_PRIORITY.get(str(input_buffer[a]["action"]), 99))
		var pb: int = int(INPUT_PRIORITY.get(str(input_buffer[b]["action"]), 99))
		if pa != pb:
			return pa < pb
		return a < b)
	for idx in order:
		if idx >= input_buffer.size():
			continue
		var entry: Dictionary = input_buffer[idx]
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
			# 领域扣费可能同步 KO 并清空整个缓冲。
			input_buffer.erase(entry)
			return true
	return false

# 单一取消规则源：try_dodge / try_attack / try_skill / _can_jump 全部经此判定当前状态能否进入 action。
# idle/run/jump/hit(硬直结束)：全动作即时可用。
# dodge：skill 在 0.12s 后可取消；jump 在 0.14s 后可取消；attack 保持基线 state_timer <= 0.09 契约。
# attack：命中帧已生效后可取消接 skill/jump/dodge；进度 >= 0.62 可接下一段 attack。
# cast：cast_fired 且 cast_elapsed >= cast_release_at + 0.14 后可取消后摇接 dodge/jump/attack/skill。
# climb：attack/skill/dodge 一律先脱离墙面（由调用方执行 parkour.cancel_traversal(0.18)）。
func _can_cancel_into(action: String) -> bool:
	if is_dead or hp <= 0.0 or is_queued_for_deletion() or state_name in ["ko", "victory"]:
		return false
	if is_instance_valid(arena_ref) and arena_ref is ArenaMain and arena_ref.match_state in ["ko", "over"]:
		return false
	if hitstun_timer > 0.0:
		return false
	if action == "skill" and silence_timer > 0.0:
		return false
	if action == "jump" and overload_timer > 0.0:
		return false
	match state_name:
		"idle", "run", "jump":
			return true
		"hit":
			return true
		"dodge":
			match action:
				"skill":
					return dodge_elapsed >= 0.12
				"jump":
					return dodge_elapsed >= 0.14
				"dodge":
					return false
				_:
					# attack：保留基线 try_attack 的 state_timer <= 0.09 契约。
					return state_timer <= 0.09
		"attack":
			if action == "attack":
				if not attack_hit_done:
					return false
				var ap: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
				return ap >= 0.62
			return attack_hit_done
		"cast":
			if not cast_fired:
				return false
			return cast_elapsed >= cast_release_at + 0.14
		"climb", "mantle":
			return action in ["attack", "skill", "dodge", "jump"]
		_:
			return false
	return false

func _can_jump() -> bool:
	if is_dead or hitstun_timer > 0.0 or overload_timer > 0.0:
		return false
	# 土狼时间：刚离台 0.11s 内按跳仍算地面跳（不消耗二段跳次数）。
	var coyote: bool = _coyote_timer > 0.0 and not is_on_floor()
	if jumps_left <= 0 and not coyote:
		return false
	return _can_cancel_into("jump")

func _perform_jump() -> void:
	_prepare_action()
	var coyote: bool = _coyote_timer > 0.0 and not is_on_floor()
	var ground_jump: bool = is_on_floor() or coyote
	var second_jump: bool = not ground_jump
	velocity.y = jump_velocity * (0.94 if second_jump else 1.0)
	# 土狼跳按地面跳计费：回满后扣 1，二段跳只扣剩余次数。
	if ground_jump:
		jumps_left = MAX_JUMPS
	jumps_left = maxi(0, jumps_left - 1)
	_coyote_timer = 0.0
	state_name = "jump"
	state_timer = 0.0
	brake_timer = 0.0
	landing_timer = 0.0
	takeoff_timer = TAKEOFF_TIME
	spring_y_vel = 0.30
	_play_anim("Jump_Rise", 0.065, 1.25 if second_jump else 1.15, true)
	_spawn_dust(global_position + Vector3(0, 0.08, 0), _character_accent(), 1.1 if second_jump else 0.8)
	if second_jump:
		# 二段跳：略高音调（1.18）+ 青白双环尘圈，凭听觉与视觉即可数清跳了几次。
		_play_sfx("whoosh_light", 1.18, -4.0)
		_spawn_second_jump_rings()
	else:
		AudioManager.play("whoosh_light", -4.0)
	_emit_air_charges()

func _spawn_second_jump_rings() -> void:
	if not is_instance_valid(arena_ref):
		return
	var accent: Color = _character_accent()
	var cyan := Color(0.56, 0.96, 1.0)
	if arena_ref.has_method("spawn_dust_ring"):
		arena_ref.spawn_dust_ring(global_position + Vector3(0, 0.06, 0), cyan, 1.25)
		arena_ref.spawn_dust_ring(global_position + Vector3(0, 0.16, 0), Color(0.92, 0.98, 1.0), 0.85)
	elif arena_ref.has_method("spawn_fx_burst"):
		arena_ref.spawn_fx_burst(global_position + Vector3(0, 0.08, 0), Color(cyan, 0.6), 7, 0.26, 0.34)
		arena_ref.spawn_fx_burst(global_position + Vector3(0, 0.18, 0), Color(0.94, 0.98, 1.0, 0.5), 5, 0.20, 0.28)
	else:
		_spawn_dust(global_position + Vector3(0, 0.08, 0), accent, 1.1)

func _emit_air_charges() -> void:
	air_charges_changed.emit(jumps_left, MAX_JUMPS, air_dashes_left, MAX_AIR_DASHES)

# ParkourController 在翻越/蹬墙/边缘登台后回调：空中资源刷新并广播。
func _on_air_charges_refreshed() -> void:
	air_dashes_left = MAX_AIR_DASHES
	_coyote_timer = 0.0
	_emit_air_charges()

func _should_play_landing(speed: float) -> bool:
	if landing_timer <= (0.14 if speed > RUN_THRESHOLD else 0.06):
		return false
	# 轻落地后即使继续加速也播完短缓冲，避免只闪一帧。高速着地直接接跑步。
	if anim_cur in ["Jump_Land", LAND_FALLBACK]:
		return true
	return speed <= 1.8 and anim_cur not in ["Idle", "Run"] and (_has_anim("Jump_Land") or _has_anim(LAND_FALLBACK))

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
				var launch := global_basis.transposed() * wish_dir
				spring_pitch_vel += launch.z * 0.70
				spring_roll_vel -= launch.x * 0.45
				spring_stretch_vel -= 0.25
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

	# 起跳首帧仍读到上次滑移的地面标志，保留 Jump_Rise，不改移动状态。
	var launching := takeoff_timer > 0.0 and velocity.y > 0.0
	if not is_on_floor():
		state_name = "jump"
		if velocity.y > 2.4:
			_play_anim("Jump_Rise", 0.08, 1.1)
		else:
			_play_anim("Jump_Air", 0.12, 1.0)
	else:
		var speed := flat.length()
		var running := speed > RUN_THRESHOLD
		state_name = "run" if running else "idle"
		if launching:
			return
		if _should_play_landing(speed):
			_play_anim("Jump_Land", 0.055, 1.25)
		elif is_ai:
			return
		elif running:
			_play_anim("Run", 0.10, clampf(0.85 + speed / maxf(move_speed, 1.0) * 0.48, 0.8, 1.55) * spd_mul)
		else:
			_play_anim("Idle", 0.14, 1.0)

func _start_brake(from_velocity: Vector3) -> void:
	brake_timer = brake_duration
	brake_speed = from_velocity.length()
	brake_dir = from_velocity.normalized()
	brake_dust_done = false
	var local_brake := global_basis.transposed() * brake_dir
	var strength := _brake_strength(brake_speed)
	spring_pitch_vel += local_brake.z * 1.35 * strength
	spring_roll_vel -= local_brake.x * 0.85 * strength
	spring_y_vel -= 0.22 * strength
	spring_stretch_vel -= 0.38 * strength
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
	takeoff_timer = 0.0
	landing_timer = LANDING_TIME
	spring_y_vel -= 0.30 * landing_impact
	spring_pitch_vel -= 0.55 * landing_impact
	if impact_speed >= 5.5:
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
	# 丝滑空中重力曲线：
	# - 空中 dodge 前 0.22s：重力系数 0.12，下坠速度不低于 -1.2，实现水平凌空闪现。
	# - 空中 attack / 空中 cast（释放与攻击有效窗口内）：重力系数 0.24，下坠限速 >= -2.6。
	if not is_on_floor():
		if state_name == "dodge" and dodge_elapsed < 0.22:
			velocity.y = maxf(velocity.y, -1.2)
			return 0.12
		if state_name == "attack":
			var ap: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
			if ap >= 0.24 and ap <= 0.62:
				velocity.y = maxf(velocity.y, -2.6)
				return 0.24
		elif state_name == "cast":
			var in_window: bool = (cast_fired and cast_elapsed >= cast_release_at) or (not cast_fired and cast_elapsed >= cast_release_at * 0.5)
			if in_window:
				velocity.y = maxf(velocity.y, -2.6)
				return 0.24
	return 1.0

func _measure_motion(dt: float) -> void:
	var flat: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	# AI 和联机镜像不走玩家的制动分支。只记录收步姿态，不写制动计时或速度。
	if is_ai or not is_local_player:
		_coast_left = maxf(0.0, _coast_left - dt)
		if anim_cur != "Idle":
			_coast_left = 0.0
		elif _coast_left <= 0.0 and prev_flat_vel.length() > 4.2 and prev_flat_vel.length() - flat.length() > 12.0 * dt:
			_coast_velocity = prev_flat_vel
			_coast_left = brake_duration
	measured_accel = (flat - prev_flat_vel) / dt
	yaw_velocity = wrapf(rotation.y - prev_yaw, -PI, PI) / dt
	prev_flat_vel = flat
	prev_yaw = rotation.y

func _update_hit_motion(dt: float) -> void:
	state_name = "hit"
	state_timer = hitstun_timer
	velocity.x = move_toward(velocity.x, 0.0, 18.0 * dt)
	velocity.z = move_toward(velocity.z, 0.0, 18.0 * dt)

func _play_dodge_anim(p: float) -> void:
	# 原生前闪 0.60 秒，侧闪/后闪 0.53 秒。仅短版 CC0 前闪使用较低倍率。
	var rate := lerpf(1.65, 0.88, smoothstep(0.55, 1.0, p))
	if dodge_clip == DODGE_FALLBACK:
		rate = lerpf(1.26, 0.76, smoothstep(0.42, 1.0, p))
	_play_anim(dodge_clip, 0.055, rate, p == 0.0)

func _update_dodge(dt: float) -> void:
	dodge_elapsed += dt
	state_timer = maxf(0.0, dodge_duration - dodge_elapsed)
	var p: float = clampf(dodge_elapsed / maxf(dodge_duration, 0.01), 0.0, 1.0)
	var dash_speed: float = move_speed * lerpf(2.65, 0.72, smoothstep(0.0, 1.0, p))
	velocity.x = dodge_dir.x * dash_speed
	velocity.z = dodge_dir.z * dash_speed
	_play_dodge_anim(p)
	if p >= 1.0:
		_surge_pending = false
		state_timer = 0.0
		dodge_recovery_timer = 0.22
		var side := dodge_dir.dot(global_basis.x)
		spring_roll_vel += side * 0.60
		spring_yaw_vel += side * 0.42
		velocity.x = dodge_dir.x * move_speed * 0.62
		velocity.z = dodge_dir.z * move_speed * 0.62
		# 闪避结束时仍在空中：回到 jump 状态，下一帧由 _update_locomotion 继续空中动作，而非错误落地为 idle。
		state_name = "jump" if not is_on_floor() else "idle"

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
	# 残影定格在生成时的视觉姿态，沿用原胶囊网格和淡出池。
	var pose := model_root.global_transform if is_instance_valid(model_root) else global_transform
	echo.global_transform = pose.translated_local(Vector3.UP * 0.86)
	echo.show()
	ghost_count += 1
	ghost_timer = GHOST_LIFE / GHOST_LIMIT

# KO 时胜方物理暂停，动画、闪光与残影仍需恢复。
func _process(delta: float) -> void:
	if is_local_hitstop_active() or flash_timer > 0.0:
		var now := Time.get_ticks_usec()
		if is_local_hitstop_active() and now >= _local_hitstop_until_usec:
			clear_local_hitstop()
		if flash_timer > 0.0:
			var left := clampf((_flash_until_usec - now) / 1_000_000.0, 0.0, flash_timer)
			if is_instance_valid(_hit_light):
				_hit_light.light_energy *= left / flash_timer
				_hit_light.visible = left > 0.0
			flash_timer = left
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
	if not _has_anim("Dodge") and _has_anim(DODGE_FALLBACK):
		forward_clip = DODGE_FALLBACK
	var flat_dir: Vector3 = _unit_or(Vector3(dir.x, 0.0, dir.z), Vector3.ZERO)
	if flat_dir.length_squared() < 0.01:
		return forward_clip
	var fwd: Vector3 = -global_transform.basis.z
	var right: Vector3 = global_transform.basis.x
	var f_dot: float = flat_dir.dot(fwd)
	var r_dot: float = flat_dir.dot(right)
	if f_dot < -0.55 and _has_anim("Dodge_Back"):
		return "Dodge_Back"
	if r_dot < -0.55 and _has_anim("Dodge_Left"):
		return "Dodge_Left"
	if r_dot > 0.55 and _has_anim("Dodge_Right"):
		return "Dodge_Right"
	return forward_clip

func _attack_clip(step: int) -> String:
	var custom := "Melee_%d" % clampi(step, 1, 4)
	if _has_anim(custom):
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

# 用原片长度归一化节奏，命中判定仍由攻击计时器驱动。
func _play_attack_anim(p: float) -> void:
	var clip := _attack_clip(attack_step)
	var tempo := 0.90 + 0.34 * smoothstep(0.07, 0.27, p) - 0.38 * smoothstep(0.36, 0.68, p)
	if attack_step == 4:
		tempo = 0.95 + 0.40 * smoothstep(0.02, 0.22, p) - 0.59 * smoothstep(0.22, 0.44, p)
	var clip_length := _clip_length(clip)
	if clip_length > 0.0:
		tempo *= clip_length / maxf(attack_duration, 0.01)
	_play_anim(clip, 0.065, tempo, p == 0.0)
	if p == 0.0 and clip == "Melee_4" and clip_length > 0.0 and is_instance_valid(anim_player):
		# 原片第 16/32 帧伸腿。淡入时从蓄力第 3 帧起播，p=0.34 时接近第 16 帧。
		anim_player.seek(clip_length * (3.0 / 32.0), false)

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
			if state_name != "attack":
				return  # 散热核心反击或 KO 已接管动作，不能再播回攻击片段。

	_play_attack_anim(p)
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
	if slot == "F":
		if _has_anim("Domain_Custom"):
			return "Domain_Custom"
		if not _has_anim("Domain_Pose") and _has_anim("cc0/cc0_domain_raise"):
			return "cc0/cc0_domain_raise"
		return "Domain_Pose"
	var custom := "Skill_%s" % slot
	if _has_anim(custom):
		return custom
	if slot == "Q" and _has_anim(SPELL_ENTER) and _has_anim(SPELL_SHOOT):
		return SPELL_SHOOT if cast_slot == slot and cast_fired else SPELL_ENTER
	if slot == "Q" and char_id == "claude":
		return "Punch_Cross"
	if slot == "E" and char_id == "chatgpt":
		return "Dodge"
	if slot == "R" and char_id in ["chatgpt", "gemini"]:
		return "Domain_Pose"
	return "Cast_Forward"

func _begin_cast(slot: String, aim: Vector3) -> void:
	_surge_pending = false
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
			cast_release_at = 0.18
			cast_duration = 0.58
	cast_fired = false
	state_name = "cast"
	state_timer = cast_duration
	brake_timer = 0.0
	if slot == "F":
		_pre_domain_invuln = invuln_timer
		_pre_domain_dodge = _dodge_invulnerable
		_dodge_invulnerable = false
		invuln_timer = maxf(invuln_timer, 1.1)
		if is_on_floor() and not remote_action_only:
			velocity.y = maxf(velocity.y, 1.6)
	spring_pitch_vel += 0.50
	spring_y_vel += 0.25 if slot == "F" else 0.18
	_play_cast_anim()

func _play_cast_anim() -> void:
	var clip := _skill_clip(cast_slot)
	var rate := 1.05
	if clip == "Skill_Q" or (cast_slot == "F" and clip == "Domain_Pose"):
		# 原生片连续播至收势，释放帧只由 cast_elapsed 判定。
		var duration := maxf(cast_duration, 0.01)
		rate = _clip_length(clip) / duration
		if clip == "Skill_Q" and char_id in ["whale", "gemini"]:
			# 连射首击在原片 7/28 处，比另两人的 8/26、9/29 早，放缓起手后平滑追齐。
			rate *= lerpf(0.80, 1.10, smoothstep(0.22, 0.44, cast_elapsed / duration))
	elif clip == SPELL_ENTER:
		rate = _clip_length(clip) * 0.90 / maxf(cast_release_at, 0.01)
	elif clip == SPELL_SHOOT:
		rate = _clip_length(clip) * 0.96 / maxf(cast_duration - cast_release_at, 0.01)
	elif cast_fired:
		rate = lerpf(1.35, 0.92, smoothstep(0.16, 0.28, cast_elapsed - cast_release_at))
	if cast_slot == "Q":
		rate = minf(rate, 2.30)
	_play_anim(clip, 0.065, rate, cast_elapsed == 0.0)

# 本地和联机镜像共用释放判定。结算可能同步触发 KO，先锁住释放帧，失败再回滚。
func _fire_cast() -> bool:
	cast_fired = true
	if not _execute_skill(cast_slot, cast_aim):
		_abort_cast(false)
		return false
	_pending_cast_refund.clear()
	_training_release_frame = Engine.get_physics_frames()
	deep_think_timer = 0.0
	return true

func _abort_cast(show_tip: bool = true) -> void:
	if cast_slot == "F":
		# 对顶或友方抢先展开时，只退掉本次 F 临时赋予的无敌。
		invuln_timer = maxf(0.0, _pre_domain_invuln - cast_elapsed)
		_dodge_invulnerable = _pre_domain_dodge and invuln_timer > 0.0
	if state_name == "cast":
		state_name = "jump" if not is_on_floor() else "idle"
		state_timer = 0.0
	cast_slot = ""
	cast_fired = false
	remote_action_only = false
	_refund_unfired_cast(show_tip)

func _update_cast(dt: float) -> void:
	if state_name != "cast":
		return
	if not cast_fired and (hitstun_timer > 0.0 or silence_timer > 0.0):
		_abort_cast()
		return
	cast_elapsed += dt
	state_timer = maxf(0.0, cast_duration - cast_elapsed)
	var flat_aim: Vector3 = _unit_or(Vector3(cast_aim.x, 0.0, cast_aim.z), Vector3.ZERO)
	if not cast_fired:
		velocity.x = move_toward(velocity.x, 0.0, 20.0 * dt)
		velocity.z = move_toward(velocity.z, 0.0, 20.0 * dt)
		if cast_elapsed >= cast_release_at:
			if not _fire_cast():
				return
			spring_pitch_vel -= 1.50 if cast_slot == "F" else 1.0
			spring_stretch_vel += 1.20
			if state_name != "cast":
				return
	else:
		var release_age: float = cast_elapsed - cast_release_at
		var push: Vector3 = flat_aim * (2.4 if release_age < 0.09 else 0.0)
		var recoil: Vector3 = -flat_aim * (3.0 if cast_slot == "F" else 1.35)
		var target: Vector3 = push + recoil * clampf(release_age / 0.20, 0.0, 1.0)
		velocity.x = move_toward(velocity.x, target.x, 22.0 * dt)
		velocity.z = move_toward(velocity.z, target.z, 22.0 * dt)

	_play_cast_anim()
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
		_play_attack_anim(p)
		if p >= 1.0:
			state_name = "idle"
			remote_action_only = false
	elif state_name == "cast":
		cast_elapsed += dt
		state_timer = maxf(0.0, cast_duration - cast_elapsed)
		if not cast_fired and cast_elapsed >= cast_release_at:
			if not _fire_cast():
				return
		if state_name == "cast":
			_play_cast_anim()
		if state_name == "cast" and cast_elapsed >= cast_duration:
			state_name = "idle"
			cast_slot = ""
			remote_action_only = false
	elif state_name == "dodge":
		dodge_elapsed += dt
		state_timer = maxf(0.0, dodge_duration - dodge_elapsed)
		_play_dodge_anim(clampf(dodge_elapsed / maxf(dodge_duration, 0.01), 0.0, 1.0))
		if dodge_elapsed >= dodge_duration:
			state_name = "idle"
			_surge_pending = false
			remote_action_only = false
			dodge_recovery_timer = 0.22
	elif state_name == "hit" and hitstun_timer <= 0.0:
		state_name = "idle"
		state_timer = 0.0

func _spring_step(value: float, vel: float, target: float, frequency: float, damping: float, dt: float) -> Vector2:
	if not is_finite(value) or not is_finite(vel) or not is_finite(target):
		return Vector2.ZERO
	# 欠阻尼弹簧的解析解。低帧率、顿帧和慢放下都按实际 dt 推进。
	var decay := frequency * damping
	var omega := frequency * sqrt(1.0 - damping * damping)
	var offset := value - target
	var envelope := exp(-decay * dt)
	var c := cos(omega * dt)
	var s := sin(omega * dt) / omega
	return Vector2(
		target + envelope * (offset * c + (vel + decay * offset) * s),
		envelope * (vel * c - (decay * vel + frequency * frequency * offset) * s)
	)

func _brake_strength(speed: float) -> float:
	# 闪避自身已有收势，尾速触发的刹车只补少量惯性。
	var weight := 1.0 - 0.7 * smoothstep(0.0, 0.10, dodge_recovery_timer)
	return clampf(speed / maxf(move_speed, 1.0), 0.0, 1.05) * weight

func _update_procedural_body_lean(dt: float) -> void:
	if not is_instance_valid(model_root) or is_dead or state_name in ["ko", "victory"]:
		return
	if not is_finite(dt) or dt <= 0.0:
		return
	var to_local_space := global_basis.transposed()
	var moving := state_name in ["idle", "run"]
	var braking := moving and (brake_timer > 0.0 or _coast_left > 0.0)
	var target_pitch := 0.0
	var target_roll := 0.0
	var target_yaw := 0.0
	var target_y := 0.0
	var target_stretch := 0.0
	_breath_phase = fposmod(_breath_phase + dt * 1.85, TAU)

	if braking:
		# 刹车瞬间沿原速度前弓，隔离反向加速度，压低重心后才向反方向卸力。
		var left := brake_timer if brake_timer > 0.0 else _coast_left
		var motion := brake_dir * brake_speed if brake_timer > 0.0 else _coast_velocity
		var direction := to_local_space * _unit_or(motion, Vector3.FORWARD)
		var strength := _brake_strength(motion.length())
		var q := clampf(1.0 - left / maxf(brake_duration, 0.01), 0.0, 1.0)
		var release := smoothstep(0.38, 0.72, q)
		var bow := smoothstep(0.0, 0.20, q) * (1.0 - release)
		var rebound := release * (1.0 - smoothstep(0.72, 1.0, q))
		var lean := (0.035 * (1.0 - release) + 0.075 * bow - 0.035 * rebound) * strength
		target_pitch = direction.z * lean - absf(direction.x) * bow * 0.022 * strength
		target_roll = -direction.x * lean * 0.68
		target_y = -0.015 * bow * strength
		target_stretch = (-0.04 * bow + 0.008 * rebound) * strength
		if brake_timer > 0.0 and q > 0.42 and not brake_dust_done:
			brake_dust_done = true
			_spawn_dust(global_position + Vector3(0, 0.06, 0), _character_accent(), 0.85)
	elif moving or state_name == "jump":
		# 本地 -Z 向前，+X 向右。匀速横移也有侧倾，压弯随转速和跑速共同变化。
		var local_v := (to_local_space * Vector3(velocity.x, 0.0, velocity.z) / maxf(move_speed, 1.0)).limit_length(1.25)
		var accel := (to_local_space * measured_accel / 38.0).limit_length(1.25)
		var speed := local_v.length()
		var bank := clampf(yaw_velocity * 0.013, -0.08, 0.08) * smoothstep(0.08, 0.85, speed)
		var weight := 1.0 if moving else 0.40
		target_pitch = (local_v.z * 0.045 + accel.z * 0.05) * weight
		target_roll = clampf(bank - local_v.x * 0.06 - accel.x * 0.035, -0.13, 0.13) * weight
		if moving and speed < 0.25:
			# 原跑步动画已有脚步起伏，额外呼吸只在静止时渐入。
			var breath := sin(_breath_phase) * (1.0 - smoothstep(0.0, 0.25, speed))
			target_y = breath * 0.003
			target_stretch = breath * 0.004
			target_pitch -= breath * 0.006
	elif state_name == "dodge":
		var p := clampf(dodge_elapsed / maxf(dodge_duration, 0.01), 0.0, 1.0)
		var dash := to_local_space * dodge_dir
		var drive := 1.0 - smoothstep(0.42, 1.0, p)
		target_pitch = -0.03 + 0.11 * dash.z * drive
		target_roll = -dash.x * 0.105 * drive
		target_yaw = -dash.x * 0.075 * drive
		target_y = -0.023 * drive
		target_stretch = -0.04 * drive
	elif state_name == "attack":
		var p := clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
		# 弹簧有滞后，送肩和拧腰需略早于拳脚伸直。各段尾部均连续回到零。
		var wind := smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.14, 0.30, p))
		var strike := smoothstep(0.14, 0.32, p) * (1.0 - smoothstep(0.42, 0.90, p))
		target_stretch = -0.045 * wind + 0.025 * strike
		match attack_step:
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
				var turn := smoothstep(0.24, 0.65, p)
				var lift := sin(turn * PI)
				var settle := smoothstep(0.56, 0.72, p) * (1.0 - smoothstep(0.72, 1.0, p))
				# 原片已转胯，根节点仅随出腿小幅摆动。Gemini 自带旋踢。
				if char_id != "gemini":
					target_yaw = 0.22 * strike
				target_pitch = 0.10 * wind - 0.19 * lift - 0.09 * settle
				target_roll = 0.21 * lift
				target_y = -0.055 * wind + 0.10 * lift - 0.045 * settle
				target_stretch = -0.045 * wind + 0.03 * lift - 0.04 * settle
	elif state_name == "cast":
		if not cast_fired:
			var charge := smoothstep(0.0, maxf(cast_release_at, 0.01), cast_elapsed)
			target_pitch = 0.07 * charge
			target_y = (0.055 if cast_slot == "F" else 0.02) * charge
			target_stretch = -0.02 * charge
			target_yaw = -0.09 * charge
		else:
			var q := clampf((cast_elapsed - cast_release_at) / maxf(cast_duration - cast_release_at, 0.01), 0.0, 1.0)
			var follow := 1.0 - smoothstep(0.08, 0.67, q)
			var recoil := smoothstep(0.27, 0.65, q) * (1.0 - smoothstep(0.65, 1.0, q))
			target_pitch = -0.12 * follow + 0.035 * recoil
			target_y = (0.045 if cast_slot == "F" else 0.02) * (1.0 - smoothstep(0.0, 1.0, q))
			target_stretch = 0.018 * follow
			target_yaw = 0.11 * follow
	elif hitstun_timer > 0.0:
		var local_hit := to_local_space * hit_direction
		var p := 1.0 - clampf(hitstun_timer / maxf(hitstun_duration, 0.01), 0.0, 1.0)
		var recoil := (0.20 if hitstun_duration > 0.3 else 0.145) * (1.0 - smoothstep(0.04, 0.85, p))
		target_pitch = (0.5 if local_hit.is_zero_approx() else local_hit.z) * recoil
		target_roll = -local_hit.x * recoil
		target_yaw = local_hit.x * recoil * 0.52
		target_stretch = -0.045 * (1.0 - p)

	if moving and landing_timer > 0.0:
		var absorb := landing_impact * smoothstep(0.08, LANDING_TIME, landing_timer)
		target_pitch -= 0.05 * absorb
		target_y -= 0.012 * absorb
	if moving and dodge_recovery_timer > 0.0:
		var dash := to_local_space * dodge_dir
		var release := smoothstep(0.0, 0.22, dodge_recovery_timer)
		target_yaw += dash.x * 0.065 * release
		target_roll += dash.x * 0.045 * release
		target_pitch -= dash.z * 0.03 * release
	if lock_on and state_name in ["idle", "run", "jump", "dodge"] and is_instance_valid(opponent):
		var to_op := opponent.global_position - global_position
		if Vector2(to_op.x, to_op.z).length_squared() > 0.04:
			var rel_ang := wrapf(atan2(-to_op.x, -to_op.z) - rotation.y, -PI, PI)
			target_yaw += clampf(rel_ang * 0.45, -0.28, 0.28)

	var damping := 0.62 if braking else 0.76
	_apply_body_pose(Vector3(target_pitch, target_yaw, target_roll), target_y, target_stretch, damping, dt)

func _apply_body_pose(angles: Vector3, lift: float, stretch: float, damping: float, dt: float) -> void:
	var frequency := 24.0 if state_name in ["attack", "cast", "hit", "dodge"] else 18.0
	var result := _spring_step(spring_pitch, spring_pitch_vel, angles.x, frequency, damping, dt)
	spring_pitch = clampf(result.x, -0.45, 0.45)
	spring_pitch_vel = result.y
	result = _spring_step(spring_roll, spring_roll_vel, angles.z, frequency, damping, dt)
	spring_roll = clampf(result.x, -0.34, 0.34)
	spring_roll_vel = result.y
	result = _spring_step(spring_yaw, spring_yaw_vel, angles.y, frequency, 0.78, dt)
	spring_yaw = result.x
	spring_yaw_vel = result.y
	result = _spring_step(spring_y, spring_y_vel, lift, 22.0, damping, dt)
	spring_y = clampf(result.x, -0.08, 0.32)
	spring_y_vel = result.y
	result = _spring_step(spring_stretch, spring_stretch_vel, stretch, 27.0, 0.80, dt)
	spring_stretch = clampf(result.x, MIN_STRETCH, MAX_STRETCH)
	spring_stretch_vel = result.y

	# 跳跃和着地直接控制接触帧的比例，避免和受击弹簧相乘后过度压扁。
	var shape := spring_stretch
	if takeoff_timer > 0.0 and state_name in ["idle", "run", "jump"]:
		shape = lerpf(shape, MAX_STRETCH, smoothstep(0.04, TAKEOFF_TIME - 0.02, takeoff_timer))
	elif landing_timer > LANDING_TIME - LANDING_SQUASH_TIME:
		var age := LANDING_TIME - landing_timer
		var impact := minf(1.0, landing_impact * 15.0 / 5.5)
		var rebound := smoothstep(0.045, 0.09, age) * (1.0 - smoothstep(0.09, LANDING_SQUASH_TIME, age))
		shape = lerpf(MIN_STRETCH * impact, shape, smoothstep(0.0, 0.09, age)) + 0.006 * impact * rebound
	shape = clampf(shape, MIN_STRETCH, MAX_STRETCH)
	var width := 1.0 - shape * (2.0 / 3.0)
	var tilt := Basis.from_euler(Vector3(spring_pitch, spring_yaw, spring_roll))
	var pose := Transform3D(tilt * Basis.from_scale(Vector3(width, 1.0 + shape, width)), Vector3.UP * spring_y)
	if pose.is_finite():
		model_root.transform = pose
	else:
		_reset_visual_pose()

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
	if not is_instance_valid(arena_ref):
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
	var target := _resolve_living_enemy() if is_ai or lock_on else null
	if target != null:
		var to_op: Vector3 = (target.global_position + Vector3(0, 1.0, 0)) - (global_position + Vector3(0, 1.1, 0))
		if to_op.is_finite() and not to_op.is_zero_approx():
			return to_op.normalized()
	return _unit_or(-global_transform.basis.z, Vector3.FORWARD)

# 资源和取消窗口都通过后再交接移动权。短翻越可在状态名仍为 jump 时启动。
func _prepare_action() -> void:
	if is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling or parkour.is_edge_assist):
		parkour.cancel_traversal(0.18)
	if state_name == "attack" and attack_hit_done:
		attack_combo_window = 0.72
	_surge_pending = false
	cast_slot = ""

func try_dodge(dir_hint: Vector3) -> bool:
	if not _can_cancel_into("dodge"):
		return false
	var airborne := not is_on_floor() or (takeoff_timer > 0.0 and velocity.y > 0.0)
	if airborne and air_dashes_left <= 0:
		return false
	_prepare_action()
	dodge_dir = _flat_dodge_direction(dir_hint)
	# 空中 Shift 消耗 1 次空闪配额；地面 Shift 不消耗空中次数。蹬墙/翻越/风柱/落地自动刷新。
	if airborne:
		air_dashes_left -= 1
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
	var dash := global_basis.transposed() * dodge_dir
	spring_pitch_vel += dash.z * 0.95
	spring_roll_vel -= dash.x * 0.75
	spring_stretch_vel -= 0.55
	_spawn_dodge_ghost()
	dodge_clip = _dodge_clip_for_dir(dodge_dir)
	_play_dodge_anim(0.0)
	AudioManager.play("dodge", -1.0)
	_emit_air_charges()
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "dodge", global_position, rotation.y, dodge_dir)
	return true

func try_attack() -> bool:
	if not _can_cancel_into("attack"):
		return false
	_prepare_action()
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
	_play_attack_anim(0.0)
	if NetworkManager.is_lan_active() and is_local_player:
		rpc("_rpc_anim_event", "attack_%d" % attack_step, global_position, rotation.y, Vector3.ZERO)
	if _is_domain_debuff_live("whale"):
		take_domain_drain(6.0, 3.0)
	return true

func _play_sfx(sound: String, pitch: float, volume_db: float) -> void:
	AudioManager._play_sound(sound, volume_db, 0.0, pitch)

func _combat_targets() -> Array:
	if is_instance_valid(arena_ref) and arena_ref.has_method("get_fighters"):
		return arena_ref.get_fighters()
	return [opponent] if is_instance_valid(opponent) else []

func _is_live_enemy(foe: FighterController) -> bool:
	return (is_instance_valid(foe) and foe != self and not foe.is_queued_for_deletion()
		and not foe.is_dead and foe.hp > 0.0 and not GameState.are_allies(team_id, foe.team_id, GameState.match_format))

func _resolve_melee_hit() -> void:
	_training_release_frame = Engine.get_physics_frames()
	var reach: float = 3.45 if attack_step == 4 else 2.85
	var fwd: Vector3 = -global_transform.basis.z
	var dmg: float = 42.0 if attack_step == 1 else (54.0 if attack_step == 2 else (68.0 if attack_step == 3 else 98.0))
	if deep_think_timer > 0.0:
		dmg *= 1.3
	if domain_buff_id == "whale":
		dmg *= 1.20
	var builder: Node = arena_ref.get("arena_builder") if is_instance_valid(arena_ref) else null
	if is_instance_valid(builder) and builder.has_method("query_hit_destructibles"):
		builder.query_hit_destructibles(global_position + fwd * 1.55 + Vector3(0, 1.0, 0), 1.85, dmg)
		if is_dead or is_queued_for_deletion() or hitstun_timer > 0.0:
			return
	var hit_any := false
	var p := Feel.get_melee_profile(attack_step)
	var palette := Feel.get_accent_pair(char_id)
	var my_chest: Vector3 = global_position + Vector3(0, 1.05, 0)
	for cand in _combat_targets():
		var foe := cand as FighterController
		if not _is_live_enemy(foe) or global_position.distance_squared_to(foe.global_position) > reach * reach:
			continue
		# 视线通过后再由 take_hit 统一判定闪避，隔墙挥空不给奖励。
		if not _has_melee_los(my_chest, foe.global_position + Vector3(0, 1.05, 0), foe):
			continue
		var kb: Vector3 = fwd * (4.5 if attack_step < 3 else (7.5 if attack_step == 3 else 13.5)) + Vector3(0, 1.0 if attack_step < 4 else 5.2, 0)
		if not foe.take_hit(dmg, kb, attack_step >= 3, self, 0.0, p):
			continue
		if is_instance_valid(arena_ref) and is_instance_valid(foe):
			# 一次横扫只推一次镜头，每名被命中的对手都要顿帧。
			arena_ref.trigger_local_hitstop(self, foe, p)
			var hit_dir := Feel.safe_hit_dir(global_position, foe.global_position, fwd)
			arena_ref.spawn_combat_burst(foe.global_position + Vector3.UP * 1.05, hit_dir,
				palette.primary, palette.core, p.ring_scale, p.ring_count, p.spark_count, attack_step == 4)
			if not hit_any:
				arena_ref.trigger_camera_punch(hit_dir, p.shake, p.fov_kick)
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
	if not is_inside_tree() or not is_instance_valid(arena_ref) or not is_instance_valid(_body_collider) or _body_collider.shape == null:
		return
	var world := get_world_3d()
	if world == null or world.direct_space_state == null:
		return
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _body_collider.shape
	query.transform = _body_collider.global_transform
	query.collision_mask = 2
	query.exclude = [get_rid()]
	for contact in world.direct_space_state.intersect_shape(query):
		var foe := contact.collider as FighterController
		if not _is_live_enemy(foe) or foe.invuln_timer > 0.0:
			continue
		_surge_pending = false
		var p := Feel.get_skill_profile(char_id, "E")
		var hit_pos := foe.global_position + Vector3.UP
		var hit_dir := Feel.safe_hit_dir(Vector3.ZERO, dodge_dir, -global_basis.z)
		arena_ref.trigger_local_hitstop(self, foe, p)
		arena_ref.spawn_dragon_surge_hit(hit_pos, hit_dir, p)
		return

func try_skill(slot: String) -> bool:
	slot = slot.to_upper()
	# 统一取消源：dodge 0.12s 后 / attack 命中后 / cast 释放后摇 0.14s 后均可接技能；cast 未打出前不可自取消。
	if not _can_cancel_into("skill"):
		return false
	if not _has_cast_context() or not cooldowns.has(slot):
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
	if slot == "F":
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

	_prepare_action()
	var ult_before: float = ult
	var prev_last_cast: String = last_cast_slot
	mp -= cost
	if ult_req > 0.0:
		ult = 0.0
		_ult_was_full = false
	else:
		ult = minf(max_ult, ult + float(sdata.get("ult", 10.0)))
	cooldowns[slot] = float(sdata.get("cd", 3.0))
	last_cast_slot = slot
	# 防吞技能：记录前摇尚未打出前的消耗快照；一旦前摇内被打断或未能实际释放，全额返还 CD/蓝量/大招。
	_pending_cast_refund = {
		"slot": slot,
		"mp_cost": cost,
		"ult_before": ult_before,
		"prev_last_cast": prev_last_cast,
	}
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

func _refund_unfired_cast(show_tip: bool = true) -> void:
	if _pending_cast_refund.is_empty():
		return
	var r_slot: String = str(_pending_cast_refund.get("slot", ""))
	var mp_cost: float = float(_pending_cast_refund.get("mp_cost", 0.0))
	var ult_before: float = float(_pending_cast_refund.get("ult_before", ult))
	var prev_last: String = str(_pending_cast_refund.get("prev_last_cast", ""))
	_pending_cast_refund.clear()
	if not r_slot.is_empty() and cooldowns.has(r_slot):
		cooldowns[r_slot] = 0.0
	if mp_cost > 0.0:
		mp = minf(max_mp, mp + mp_cost)
		mp_changed.emit(mp, max_mp)
	ult = clampf(ult_before, 0.0, max_ult)
	_ult_was_full = ult >= max_ult
	ult_changed.emit(ult, max_ult)
	last_cast_slot = prev_last
	if show_tip and is_local_player and not is_ai:
		show_combat_status("打断返还CD", Color("#7BE8FF"), false)

func _has_cast_context() -> bool:
	return (not is_dead and hp > 0.0 and is_inside_tree() and not is_queued_for_deletion()
		and is_instance_valid(arena_ref) and arena_ref.is_inside_tree() and not arena_ref.is_queued_for_deletion()
		and (not arena_ref is ArenaMain or arena_ref.match_state not in ["ko", "over"]))

func _activate_domain() -> bool:
	if not arena_ref.has_method("activate_domain") or not arena_ref.activate_domain(self, global_position):
		return false
	domains_cast_count += 1
	state_timer = maxf(state_timer, 0.72)
	cast_duration = maxf(cast_duration, cast_elapsed + 0.72)
	_dodge_invulnerable = false
	invuln_timer = maxf(invuln_timer, 1.1)
	_play_anim(_skill_clip("F"), 0.05, 1.0)
	AudioManager.play("skill_domain", 4.0)
	_vibrate_mobile(40)
	return true

func _resolve_living_enemy() -> FighterController:
	if is_instance_valid(opponent) and _is_live_enemy(opponent):
		return opponent
	var best: FighterController = null
	var best_d := INF
	for cand in _combat_targets():
		var foe := cand as FighterController
		if not _is_live_enemy(foe):
			continue
		var d := global_position.distance_squared_to(foe.global_position)
		if d < best_d:
			best_d = d
			best = foe
	return best

func _execute_skill(slot: String, aim: Vector3) -> bool:
	if not _has_cast_context() or not aim.is_finite() or not global_position.is_finite():
		return false
	if slot == "F":
		return _activate_domain()
	if slot not in ["Q", "E", "R"]:
		return false
	var dmg_mul: float = 1.20 if domain_buff_id == "whale" else 1.0
	if deep_think_timer > 0.0:
		dmg_mul *= 1.65
	var spawn_pos: Vector3 = global_position + Vector3(0, 1.25, 0) + aim * 1.5
	var emitted := false

	if slot == "R" and is_instance_valid(arena_ref) and arena_ref.has_method("spawn_skill_cast_burst"):
		arena_ref.spawn_skill_cast_burst(self, char_id, "R")

	match char_id:
		"whale":
			if slot == "Q":
				AudioManager.play("whoosh_light", 0.5)
				for i in range(-1, 2):
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 7.5))
					emitted = _spawn_proj("orb", spawn_pos, d, 29.0, 52.0 * dmg_mul, 0.72, 2.2, 5.5, 1.2, 0.0, false, Color(0.22, 0.85, 1.0)) or emitted
			elif slot == "E":
				AudioManager.play("skill_whale", 3.5)
				var w_pos: Vector3 = global_position + Vector3(0, 2.0, 0) + aim * 3.1
				if not _spawn_proj("giant_whale", w_pos, aim, 23.0, 114.0 * dmg_mul, 2.15, 2.4, 14.0, 5.5, 0.0, true, Color(0.25, 0.86, 1.0), 2.2):
					return false
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.22, 0.85, 1.0), 8.0)
					if is_local_player and arena_ref.get("hud") != null and arena_ref.hud.has_method("set_screen_fx"):
						arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("impact_whale", -2.0)
				var target_w := _resolve_living_enemy()
				var center: Vector3 = target_w.global_position if target_w != null else (global_position + Vector3(aim.x, 0.0, aim.z).normalized() * 8.0)
				if arena_ref != null:
					arena_ref.spawn_shockwave(center + Vector3(0, 0.2, 0), Color(0.18, 0.72, 1.0), 7.5)
					arena_ref.spawn_fx_burst(center + Vector3(0, 0.9, 0), Color(0.32, 0.88, 1.0), 22, 0.52, 0.65)
				if target_w != null:
					if _has_melee_los(global_position + Vector3(0, 1.05, 0), target_w.global_position + Vector3(0, 1.05, 0), target_w):
						var pull: Vector3 = _unit_or(global_position - target_w.global_position, Vector3.ZERO) * 9.0 + Vector3(0, 4.5, 0)
						if target_w.take_hit(92.0 * dmg_mul, pull, true, self) and is_instance_valid(arena_ref):
							arena_ref.trigger_local_hitstop(self, target_w, Feel.get_skill_profile(char_id, slot))
		"claude":
			if slot == "Q":
				AudioManager.play("whoosh_heavy", 0.5)
				for i in [-1, 1]:
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 4.0))
					emitted = _spawn_proj("blade", spawn_pos + Vector3(0, float(i) * 0.15, 0), d, 32.0, 62.0 * dmg_mul, 0.9, 2.0, 6.5, 1.0, 0.0, false, Color(1.0, 0.42, 0.30)) or emitted
			elif slot == "E":
				AudioManager.play("skill_fengjin", 3.5)
				var fj_pos: Vector3 = global_position + Vector3(0, 2.0, 0) + aim * 3.0
				if not _spawn_proj("fengjin", fj_pos, aim, 24.5, 118.0 * dmg_mul, 2.15, 2.4, 14.5, 4.5, 1.28, true, Color(1.0, 0.12, 0.16), 2.0):
					return false
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(1.0, 0.10, 0.16), 8.2)
					if is_local_player and arena_ref.get("hud") != null and arena_ref.hud.has_method("set_screen_fx"):
						arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("skill_fengjin", -3.0)
				if arena_ref != null:
					arena_ref.spawn_shockwave(global_position + Vector3(0, 0.5, 0), Color(1.0, 0.15, 0.20), 8.5)
					arena_ref.spawn_fx_burst(spawn_pos, Color(1.0, 0.22, 0.22), 20, 0.45, 0.5)
				var profile := Feel.get_skill_profile(char_id, slot)
				for cand in _combat_targets():
					var foe := cand as FighterController
					if not _is_live_enemy(foe):
						continue
					if global_position.distance_to(foe.global_position) < 9.5:
						if not _has_melee_los(global_position + Vector3(0, 1.05, 0), foe.global_position + Vector3(0, 1.05, 0), foe):
							continue
						var away := foe.global_position - global_position
						var push_dir := away.normalized() if away.length_squared() > 0.01 else -global_transform.basis.z
						if foe.take_hit(108.0 * dmg_mul, push_dir * 18.0 + Vector3(0, 5.0, 0), true, self, 1.0) and is_instance_valid(arena_ref):
							arena_ref.trigger_local_hitstop(self, foe, profile)
		"chatgpt":
			if slot == "Q":
				AudioManager.play("whoosh_light", 1.0)
				emitted = _spawn_proj("orb", spawn_pos, aim, 28.0, 112.0 * dmg_mul, 0.85, 2.5, 7.0, 2.0, 0.0, false, Color(0.86, 0.94, 1.0), 4.5)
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
				_surge_pending = true
				arena_ref.spawn_skill_cast_burst(self, char_id, "E")
			elif slot == "R":
				AudioManager.play("shield", 1.5)
				_spawn_orbit_orbs()
		"gemini":
			if slot == "Q":
				AudioManager.play("skill_star", 1.5)
				for i in range(-2, 3):
					var d: Vector3 = aim.rotated(Vector3.UP, deg_to_rad(float(i) * 6.5))
					emitted = _spawn_proj("gemini_star", spawn_pos + Vector3(0, absi(i) * 0.08, 0), d, 31.0, 40.0 * dmg_mul, 0.65, 2.2, 4.0, 0.8, 0.0, false, Color(0.76, 0.42, 1.0), 2.8) or emitted
			elif slot == "E":
				AudioManager.play("skill_supernova", 3.5)
				if not arena_ref.spawn_gemini_supernova(self, aim, 7, 21.0 * dmg_mul):
					return false
				arena_ref.spawn_shockwave(global_position + Vector3(0, 0.3, 0), Color(0.78, 0.42, 1.0), 7.5)
				if is_local_player and is_instance_valid(arena_ref.get("hud")):
					arena_ref.hud.set_screen_fx("ult_flash", 0.30)
			elif slot == "R":
				AudioManager.play("skill_supernova", 0.5)
				var target_g := _resolve_living_enemy()
				var rain_center: Vector3 = target_g.global_position if target_g != null else (global_position + Vector3(aim.x, 0.0, aim.z).normalized() * 8.0)
				return arena_ref.spawn_star_rain(self, rain_center, 11, 36.0 * dmg_mul)
		_:
			return false
	# 多发技能只要成功生成一发就已出手。落空、撞墙、被闪避均不返还。
	return slot != "Q" or emitted

func _spawn_proj(type: String, pos: Vector3, dir: Vector3, spd: float, dmg: float, rad: float, life: float, kb: float, ku: float, sil: float, pierce: bool, col: Color, homing: float = 0.0) -> bool:
	if not is_instance_valid(arena_ref) or not arena_ref.has_method("spawn_projectile"):
		return false
	var caster_chest := global_position + Vector3.UP * 1.25
	var foe_live := _resolve_living_enemy()
	var target_chest := foe_live.global_position + Vector3.UP if foe_live != null else caster_chest + dir * 22.0
	var excludes: Array[RID] = [get_rid()]
	var world := get_world_3d()
	# 散射和自由瞄准时目标视线与真实出生点不共线，必须独立检查枪口段。
	var spawn_at := ObstacleSight.clamp_spawn(world, caster_chest, pos, excludes)
	var sight := ObstacleSight.evaluate_shot(world, caster_chest, target_chest, excludes)
	var params: Dictionary = {
		"type": type, "owner": self, "arena": arena_ref, "pos": spawn_at, "dir": dir,
		"speed": spd, "damage": dmg, "radius": rad, "life": life, "knockback": kb,
		"knockup": ku, "silence": sil, "pierce": pierce, "color": col,
		"homing_target": foe_live if homing > 0.0 else null, "homing_strength": homing,
		"grace_rids": sight.grace_rids,
	}
	var projectile: Projectile = arena_ref.spawn_projectile(params)
	return is_instance_valid(projectile) and not projectile.is_queued_for_deletion()

# 防穿模：近战与近中距瞬发技能视线检查（静态预载直调，零运行时反射开销）。
func _has_melee_los(from_pos: Vector3, to_pos: Vector3, foe: FighterController) -> bool:
	var exclude: Array[RID] = [get_rid()]
	if foe != null and is_instance_valid(foe):
		exclude.append(foe.get_rid())
	return ObstacleSight.has_melee_los(get_world_3d(), from_pos, to_pos, exclude)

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
	if orbit_fire_timer <= 0.0 and _resolve_living_enemy() != null:
		orbit_fire_timer = 0.85
		var dir: Vector3 = get_aim_direction()
		_spawn_proj("orb", global_position + Vector3(0, 1.4, 0) + dir * 1.4, dir, 27.0, 39.0, 0.6, 2.2, 3.0, 0.8, 0.0, false, Color(0.82, 0.94, 1.0), 5.0)
	if orbit_timer <= 0.0:
		_clear_orbit_orbs()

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
			if not _pending_cast_refund.is_empty():
				# 前摇拾取的能量独立于技能收益，打断不能吞掉拾取物。
				_pending_cast_refund["ult_before"] = minf(max_ult, float(_pending_cast_refund["ult_before"]) + amount)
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
	if not is_finite(duration) or duration <= 0.0 or not is_finite(energy):
		return
	flash_timer = duration
	_flash_until_usec = Time.get_ticks_usec() + roundi(duration * 1_000_000.0)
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

## 返回本次是否实际扣血。训练木桩可能在 hp_changed 回调中立即补满，不能事后比较血量。
func take_hit(amount: float, impulse: Vector3, heavy: bool, attacker: Node, silence_dur: float = 0.0, melee: Dictionary = {}) -> bool:
	if is_dead or is_queued_for_deletion() or not is_finite(amount) or amount < 0.0:
		return false
	if attacker != null and attacker != self and attacker is FighterController:
		if GameState.are_allies(team_id, (attacker as FighterController).team_id, GameState.match_format):
			return false
	if _blocks_hit(attacker):
		return false
	var damage_mul: float = 0.65 if domain_buff_id == "claude" else 1.0
	if shield_timer > 0.0:
		damage_mul = minf(damage_mul, 0.25)
	var final_dmg: float = amount * damage_mul
	if is_instance_valid(attacker) and is_instance_valid(arena_ref) and arena_ref.has_method("report_clash_damage"):
		arena_ref.report_clash_damage(attacker, final_dmg)
	var hp_before := hp
	hp = maxf(0.0, hp - final_dmg)
	var damage_dealt := maxf(0.0, hp_before - hp)
	if attacker is FighterController and attacker != self:
		attacker.total_damage_dealt += damage_dealt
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
		if _shield_feedback_cd <= 0.0:
			_shield_feedback_cd = 0.45
			if is_instance_valid(arena_ref) and arena_ref is Node3D:
				StageProps.spawn_ring(arena_ref, global_position + Vector3(0, 1.05, 0),
					Color(0.56, 0.95, 1.0, 0.9), 0.42, 1.18, 0.16)
			AudioManager.play("shield", -3.5, 0.08)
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
	if is_instance_valid(arena_ref) and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 2.05, 0), int(round(final_dmg)), heavy, silence_dur > 0.0)
	hp_changed.emit(hp, max_hp)

	if state_name == "cast" and not cast_fired and (shield_timer <= 0.0 or silence_timer > 0.0):
		_abort_cast(hp > 0.0)
	if shield_timer <= 0.0:
		if is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling):
			parkour.cancel_traversal()
		if state_name == "attack":
			attack_step = 0
			attack_combo_window = 0.0
		_surge_pending = false
		remote_action_only = false
		velocity = impulse
		hit_direction = _unit_or(Vector3(impulse.x, 0.0, impulse.z), Vector3.ZERO)
		hitstun_timer = 0.42 if heavy else 0.18
		hitstun_duration = hitstun_timer
		state_name = "hit"
		state_timer = hitstun_timer
		cast_slot = ""
		brake_timer = 0.0
		var recoil := float(melee.get("knockback_feedback", 1.5 if heavy else 1.0))
		var local_hit := global_basis.transposed() * hit_direction
		spring_pitch_vel = spring_pitch_vel * 0.25 + local_hit.z * 1.8 * recoil
		spring_roll_vel = spring_roll_vel * 0.25 - local_hit.x * 1.5 * recoil
		spring_stretch = minf(spring_stretch, -0.095 if heavy else -0.055)
		spring_stretch_vel = -1.4 if heavy else -0.8
		_spawn_dust(global_position + Vector3(0, 0.06, 0), _character_accent(), 1.2 if heavy else 0.65)
		_play_anim("Hit_Heavy" if heavy else "Hit_Light", 0.035, 1.55, true)

	if hp <= 0.0:
		_finish_ko()
	return damage_dealt > 0.0

func take_domain_drain(hp_dmg: float, mp_loss: float) -> void:
	if is_dead or invuln_timer > 0.0:
		return
	if hp_dmg > 0.0 or (mp_loss > 0.0 and mp > 0.0):
		show_combat_status("-Token!", Color("#39efff"))
	var hp_before := hp
	hp = maxf(0.0, hp - maxf(0.0, hp_dmg))
	if hp < hp_before and is_instance_valid(arena_ref) and arena_ref.has_method("get_domain_owner"):
		var caster := arena_ref.get_domain_owner() as FighterController
		if caster != null and caster != self and not GameState.are_allies(team_id, caster.team_id, GameState.match_format):
			caster.total_damage_dealt += hp_before - hp
	mp = maxf(0.0, mp - maxf(0.0, mp_loss))
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	if hp_dmg > 0.0 and is_instance_valid(arena_ref) and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 1.90, 0), int(round(hp_dmg)), false, false)
	if hp <= 0.0:
		_finish_ko()

# KO、胜者定格、断线都可能在前摇内关闭物理帧，不能等下帧清理。
func stop_round_actions() -> void:
	if state_name == "cast" and not cast_fired:
		_abort_cast(false)
	clear_local_hitstop()
	_surge_pending = false
	remote_action_only = false
	_dodge_invulnerable = false
	_virtual_jump_pending = false
	input_buffer.clear()
	if is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling):
		parkour.cancel_traversal()

func _finish_ko() -> void:
	if is_dead:
		return
	is_dead = true
	stop_round_actions()
	hitstun_timer = 0.0
	state_name = "ko"
	state_timer = 0.0
	_reset_visual_pose()
	_skeleton_rig.reset_for_round()
	_play_anim("KO_Death", 0.08, 1.0)
	AudioManager.play("ko", 3.0)
	defeated.emit(self)

func apply_overload(dur: float) -> void:
	overload_timer = maxf(overload_timer, dur)
	state_badge_changed.emit("信息过载！", Color(0.45, 0.90, 1.0))

func play_victory() -> void:
	stop_round_actions()
	state_name = "victory"
	state_timer = 0.0
	_reset_visual_pose()
	_skeleton_rig.reset_for_round()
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
	if is_dead or not pos.is_finite() or not is_finite(yaw) or not is_finite(rhp) or not is_finite(rmp) or not is_finite(rult):
		return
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
	if not _has_cast_context() or not pos.is_finite() or not is_finite(yaw):
		return
	if ev != "dodge" and not ev.begins_with("attack_"):
		return
	_prepare_action()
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
		_play_dodge_anim(0.0)
		AudioManager.play("dodge", -1.0)
	elif ev.begins_with("attack_"):
		attack_step = int(ev.split("_")[1])
		attack_elapsed = 0.0
		attack_duration = _attack_duration(attack_step)
		state_timer = attack_duration
		attack_hit_done = false
		attack_active_started = false
		state_name = "attack"
		_play_attack_anim(0.0)

@rpc("any_peer", "reliable")
func _rpc_skill_event(slot: String, pos: Vector3, yaw: float, aim: Vector3) -> void:
	if not _has_cast_context() or not cooldowns.has(slot) or not pos.is_finite() or not is_finite(yaw) or not aim.is_finite():
		return
	_prepare_action()
	global_position = pos
	rotation.y = yaw
	remote_action_only = true
	_begin_cast(slot, aim)
