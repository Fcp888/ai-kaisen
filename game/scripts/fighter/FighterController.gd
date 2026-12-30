extends CharacterBody3D
class_name FighterController
## 角色状态、物理帧顺序、动作入口与联机同步。各模块只在调用期间访问当前角色。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const FighterInput = preload("res://scripts/fighter/modules/FighterInput.gd")
const FighterLocomotion = preload("res://scripts/fighter/modules/FighterLocomotion.gd")
const FighterMelee = preload("res://scripts/fighter/modules/FighterMelee.gd")
const FighterSkills = preload("res://scripts/fighter/modules/FighterSkills.gd")
const FighterVitals = preload("res://scripts/fighter/modules/FighterVitals.gd")
const FighterAnimDriver = preload("res://scripts/fighter/modules/FighterAnimDriver.gd")
const FighterVisualPose = preload("res://scripts/fighter/modules/FighterVisualPose.gd")
const FighterVisuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")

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
@export var char_id: String = CombatIds.CHAR_WHALE
@export var is_local_player: bool = true
@export var is_ai: bool = false
var owner_peer_id: int = 0
var domain_barrier_mode: int = GameState.DomainBarrierMode.CLOSED
var team_id: int = 0
var parkour: ParkourController = null
var _parkour_jump_edge: bool = false
var is_wall_sliding: bool = false
var wall_slide_normal: Vector3 = Vector3.ZERO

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
const Cc0Anims = FighterVisuals.Cc0Anims
const SkeletonRig = preload("res://scripts/fighter/FighterSkeletonRig.gd")
const SPELL_ENTER = FighterAnimDriver.SPELL_ENTER
const SPELL_SHOOT = FighterAnimDriver.SPELL_SHOOT
const LAND_FALLBACK = FighterAnimDriver.LAND_FALLBACK
const DODGE_FALLBACK = FighterAnimDriver.DODGE_FALLBACK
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
const GHOST_LIFE = FighterVisuals.GHOST_LIFE
const GHOST_LIMIT = FighterVisuals.GHOST_LIMIT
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

var cooldowns: Dictionary = {}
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

# 输入窗口和优先级由 FighterInput 定义，保留外部读取入口。
const INPUT_BUFFER_WINDOW: float = FighterInput.INPUT_BUFFER_WINDOW
const INPUT_PRIORITY: Dictionary = FighterInput.INPUT_PRIORITY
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
const LANDING_SQUASH_TIME = FighterVisualPose.LANDING_SQUASH_TIME
const RUN_THRESHOLD := 0.35
const MIN_STRETCH = FighterVisualPose.MIN_STRETCH
const MAX_STRETCH = FighterVisualPose.MAX_STRETCH
var takeoff_timer: float = 0.0
var landing_timer: float = 0.0
var _step_elapsed: float = 0.0
var _hit_light: OmniLight3D
var _is_mobile_platform: bool = false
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
## 最近一次命中生效的受击类型（Feel.HIT_KIND_*）；空中挑飞低重力滞空（FighterLocomotion）据此判定。
var last_hit_kind: String = ""

#region 角色装配和回合重置
func _init() -> void:
	for slot in CombatIds.ALL_SLOTS:
		cooldowns[slot] = 0.0

func _ready() -> void:
	# 在 AnimationPlayer 本帧采样后恢复速度，短至 16ms 的星弹也能压住一帧。物理顺序不变。
	process_priority = 1
	collision_layer = CombatIds.LAYER_FIGHTER
	collision_mask = CombatIds.LAYER_WORLD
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
	_is_mobile_platform = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	prev_yaw = rotation.y
	net_target_pos = global_position
	net_target_yaw = rotation.y

func _exit_tree() -> void:
	clear_local_hitstop()
	_skeleton_rig.dispose()
	input_buffer.clear()
	_pending_cast_refund.clear()
	for orb in orbit_orbs:
		if is_instance_valid(orb) and orb.get_parent() == null:
			orb.free()
	orbit_orbs.clear()
	for ghost in _ghosts:
		if is_instance_valid(ghost) and ghost.get_parent() == null:
			ghost.free()
	_ghosts.clear()
	_ghost_next = 0
	arena_ref = null
	opponent = null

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

	_clear_orbit_orbs()
	for old_ghost in _ghosts:
		if is_instance_valid(old_ghost):
			old_ghost.queue_free()
	_ghosts.clear()
	_ghost_next = 0
	for old_node in [model_root, _fighter_ring, shield_mesh, think_ring, silence_label]:
		if is_instance_valid(old_node):
			old_node.queue_free()
	anim_player = null
	anim_cur = ""
	model_root = Node3D.new()
	add_child(model_root)
	_reset_feel_state()

	FighterVisuals.load_model(self)
	_skeleton_rig.bind(model_root)

	FighterVisuals.build_indicators(self)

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
		if is_instance_valid(ghost):
			ghost.hide()
	dodge_elapsed = 0.0
	dodge_dir = Vector3.ZERO
	_surge_pending = false
	ghost_timer = 0.0
	ghost_count = 0
	hitstun_timer = 0.0
	hitstun_duration = 0.0
	hit_direction = Vector3.ZERO
	last_hit_kind = ""
	silence_timer = 0.0
	overload_timer = 0.0
	status_popup_cooldown = 0.0
	shield_timer = 0.0
	_shield_feedback_cd = 0.0
	deep_think_timer = 0.0
	domain_buff_id = ""
	domain_debuff_id = ""
	domain_status_text = ""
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
	attack_duration = 0.0
	attack_active_started = false
	attack_hit_done = false
	net_sync_timer = 0.0
	FighterVisuals.clear_cast_glow(self)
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
	is_wall_sliding = false
	wall_slide_normal = Vector3.ZERO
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
	takeoff_timer = 0.0
	landing_timer = 0.0
	landing_impact = 0.0
	dodge_recovery_timer = 0.0
	_coast_left = 0.0
	_coast_velocity = Vector3.ZERO
	_step_elapsed = 0.0
	flash_timer = 0.0
	_flash_until_usec = 0
	if is_instance_valid(_hit_light):
		_hit_light.visible = false
	input_buffer.clear()
	_reset_visual_pose()
#endregion

#region 逐帧调度和训练状态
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

	if not _is_lan_sim_owner():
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
	var action_started_pre: bool = _consume_input_buffer()
	if is_dead:
		return

	var parkour_active: bool = false
	if parkour != null and hitstun_timer <= 0.0 and state_name != "attack" and state_name != "cast" and state_name != "dodge" and state_name != "victory":
		parkour_active = parkour.step_traversal(wish_dir, _parkour_jump_edge and overload_timer <= 0.0, dt)
		if parkour_active:
			var p_anim := parkour.get_recommended_anim()
			if p_anim != "":
				_play_anim(p_anim, 0.06, 0.55 if parkour.is_wall_sliding else 1.15)
			state_name = "climb" if parkour.is_climbing else ("mantle" if parkour.is_mantling else "jump")
			if not action_started_pre:
				_consume_input_buffer()
	if parkour != null:
		is_wall_sliding = parkour.is_wall_sliding
		wall_slide_normal = parkour.wall_normal if parkour.is_wall_sliding else Vector3.ZERO
	else:
		is_wall_sliding = false
		wall_slide_normal = Vector3.ZERO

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

		# 状态尾帧立即消费缓冲，下一物理帧即可进入新动作，无空窗吃键；
		# 若本帧开头已启动新动作则不再二次消费，避免同帧 dodge <-> jump 互吞。
		if not action_started_pre and not is_dead and hitstun_timer <= 0.0 and state_name != "victory":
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
		and (state_name == "jump" or state_name == "dodge" or state_name == "climb") and not parkour.is_climbing)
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

# KO 时胜方物理暂停，动画、闪光与残影仍需恢复。
func _process(delta: float) -> void:
	if is_local_hitstop_active() or flash_timer > 0.0:
		var now := Time.get_ticks_usec()
		if is_local_hitstop_active() and now >= _local_hitstop_until_usec:
			clear_local_hitstop()
		if flash_timer > 0.0:
			FighterVisuals.fade_flash(self, now)
	if not _ghosts.is_empty():
		FighterVisuals.fade_ghosts(self, delta)

func is_local_hitstop_active() -> bool:
	return _local_hitstop_until_usec > 0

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

# 领域标签由 ArenaMain 按圈内范围刷新；若本帧角色物理先于 ArenaMain 执行，再向 ArenaMain 复核一次实时距离，
# 确保开放领域出圈瞬间立即停掉 Claude 缓冷/封技与按量计费，而不必多等一帧。
func _is_domain_debuff_live(cid: String) -> bool:
	if domain_debuff_id != cid or is_dead:
		return false
	if is_instance_valid(arena_ref):
		if arena_ref is ArenaMain:
			return (arena_ref as ArenaMain).is_domain_debuff_active_on(self)
		if arena_ref.has_method("is_domain_debuff_active_on"):
			return bool(arena_ref.call("is_domain_debuff_active_on", self))
	return true
#endregion

#region 输入、取消判定和空中配额
func _handle_lock_toggle_input() -> void:
	if is_instance_valid(arena_ref) and arena_ref.has_method("handle_local_lock_toggle"):
		arena_ref.handle_local_lock_toggle(self)
	else:
		set_lock_on(not lock_on, true)

func set_virtual_move(vec: Vector2) -> void:
	virtual_move_vec = vec.limit_length(1.0)

# 单一取消规则源：try_dodge / try_attack / try_skill / _can_jump 全部经此判定当前状态能否进入 action。
# idle/run/jump/hit(硬直结束)：全动作即时可用。
# dodge：jump 全程随时可跳取消（无前置锁定延迟，残留在 FighterLocomotion.begin_jump 统一回收）；skill 在 0.12s 后可取消；attack 保持基线 state_timer <= 0.09 契约。
# attack：命中帧已生效后可取消接 skill/jump/dodge；进度 >= 0.62 可接下一段 attack。
# cast：cast_fired 且 cast_elapsed >= cast_release_at + 0.14 后可取消后摇接 dodge/jump/attack/skill。
# climb：attack/skill/dodge 一律先脱离墙面（由调用方执行 parkour.cancel_traversal(0.18)）。
func _can_cancel_into(action: String) -> bool:
	if is_dead or hp <= 0.0 or is_queued_for_deletion() or state_name == "ko" or state_name == "victory":
		return false
	if is_instance_valid(arena_ref) and arena_ref is ArenaMain and (arena_ref.match_state == "ko" or arena_ref.match_state == "over"):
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
					# 闪避全程随时可跳取消：地面闪避起跳算地面跳，空中闪避起跳只要 jumps_left > 0 即衔接二段跳。
					return true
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
			return action == "attack" or action == "skill" or action == "dodge" or action == "jump"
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
	# 从闪避取消进跳跃：回收无敌/收势残留并继承（封顶的）水平冲刺惯性。
	FighterLocomotion.begin_jump(self)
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

func _emit_air_charges() -> void:
	air_charges_changed.emit(jumps_left, MAX_JUMPS, air_dashes_left, MAX_AIR_DASHES)

# ParkourController 在翻越/蹬墙/边缘登台后回调：空中资源刷新并广播。
func _on_air_charges_refreshed() -> void:
	air_dashes_left = MAX_AIR_DASHES
	_coyote_timer = 0.0
	_emit_air_charges()
#endregion

#region 锁定、选敌和瞄准
func set_lock_on(enabled: bool, play_sfx: bool = false) -> void:
	if lock_on == enabled:
		return
	lock_on = enabled
	if play_sfx:
		AudioManager.play("ui_click", -2.0)
	lock_changed.emit(lock_on)

func is_soft_locked() -> bool:
	return lock_on

func _combat_targets() -> Array:
	if is_instance_valid(arena_ref) and arena_ref.has_method("get_fighters"):
		return arena_ref.get_fighters()
	return [opponent] if is_instance_valid(opponent) else []

func _is_live_enemy(foe: FighterController) -> bool:
	return (is_instance_valid(foe) and foe != self and foe.is_inside_tree() and not foe.is_queued_for_deletion()
		and not foe.is_dead and foe.hp > 0.0 and not GameState.are_allies(team_id, foe.team_id, GameState.match_format))

func _resolve_living_enemy() -> FighterController:
	if is_instance_valid(opponent) and _is_live_enemy(opponent):
		return opponent
	var best: FighterController = null
	var best_d := INF
	var candidates: Array = (arena_ref as ArenaMain).fighters if (is_instance_valid(arena_ref) and arena_ref is ArenaMain) else _combat_targets()
	for cand in candidates:
		var foe := cand as FighterController
		if not _is_live_enemy(foe):
			continue
		var d := global_position.distance_squared_to(foe.global_position)
		if d < best_d:
			best_d = d
			best = foe
	return best

func _resolve_aim_target() -> FighterController:
	if is_ai or lock_on:
		return _resolve_living_enemy()
	if is_instance_valid(arena_ref) and arena_ref.has_method("get_soft_lock_target"):
		var soft: Variant = arena_ref.get_soft_lock_target(self)
		if soft is FighterController and _is_live_enemy(soft as FighterController):
			return soft as FighterController
	return null

func _face_free_input() -> void:
	if wish_dir.length_squared() > 0.04:
		rotation.y = atan2(-wish_dir.x, -wish_dir.z)
	elif is_instance_valid(arena_ref) and arena_ref.has_method("get_camera_aim_direction"):
		var cam_dir: Vector3 = arena_ref.get_camera_aim_direction(global_position + Vector3(0, 1.1, 0))
		if cam_dir.is_finite() and not Vector2(cam_dir.x, cam_dir.z).is_zero_approx():
			rotation.y = atan2(-cam_dir.x, -cam_dir.z)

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
	var target := _resolve_aim_target()
	if target != null:
		var to_op: Vector3 = (target.global_position + Vector3(0, 1.0, 0)) - (global_position + Vector3(0, 1.1, 0))
		if to_op.is_finite() and not to_op.is_zero_approx():
			return to_op.normalized()
	if not is_ai and not lock_on and is_instance_valid(arena_ref) and arena_ref.has_method("get_camera_aim_direction"):
		var cam_aim: Vector3 = arena_ref.get_camera_aim_direction(global_position + Vector3(0, 1.1, 0))
		if cam_aim.is_finite() and not cam_aim.is_zero_approx():
			return cam_aim.normalized()
	return _unit_or(-global_transform.basis.z, Vector3.FORWARD)

# 防穿模：近战与近中距瞬发技能视线检查（静态预载直调，零运行时反射开销）。
func _has_melee_los(from_pos: Vector3, to_pos: Vector3, foe: FighterController) -> bool:
	var exclude: Array[RID] = [get_rid()]
	if foe != null and is_instance_valid(foe):
		exclude.append(foe.get_rid())
	return ObstacleSight.has_melee_los(get_world_3d(), from_pos, to_pos, exclude)
#endregion

#region 动作入口和释放分派
# 资源和取消窗口都通过后再交接移动权。短翻越可在状态名仍为 jump 时启动。
func _prepare_action() -> void:
	if is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling or parkour.is_edge_assist):
		parkour.cancel_traversal(0.18)
	if state_name == "attack" and attack_hit_done:
		attack_combo_window = 0.72
	elif state_name == "dodge":
		dodge_elapsed = 0.0
		dodge_recovery_timer = 0.0
	elif state_name == "cast":
		cast_fired = false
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
	if NetworkManager.is_lan_active() and _is_lan_sim_owner():
		rpc("_rpc_anim_event", "dodge", global_position, rotation.y, dodge_dir)
	return true

func try_attack() -> bool:
	if not _can_cancel_into("attack"):
		return false
	_prepare_action()
	var aim_target := _resolve_aim_target()
	if aim_target != null:
		var to_op: Vector3 = aim_target.global_position - global_position
		if to_op.length() <= 16.0 and not Vector2(to_op.x, to_op.z).is_zero_approx():
			rotation.y = atan2(-to_op.x, -to_op.z)
			if not is_ai and not lock_on:
				opponent = aim_target
		elif not is_ai and not lock_on:
			_face_free_input()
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
	if NetworkManager.is_lan_active() and _is_lan_sim_owner():
		rpc("_rpc_anim_event", "attack_%d" % attack_step, global_position, rotation.y, Vector3.ZERO)
	if _is_domain_debuff_live(CombatIds.CHAR_WHALE):
		take_domain_drain(6.0, 3.0)
	return true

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
	if _is_domain_debuff_live(CombatIds.CHAR_CLAUDE) and slot != CombatIds.SLOT_F and slot == last_cast_slot:
		silence_timer = maxf(silence_timer, 1.05)
		show_combat_status("封禁!", Color("#ff3455"))
		state_badge_changed.emit("违规连发！封禁 1.0s", Color(1.0, 0.16, 0.22))
		return false
	if slot == CombatIds.SLOT_F:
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
	_apply_skill_resource_cost(slot)
	var aim_target := _resolve_aim_target()
	if aim_target != null and not is_ai and not lock_on:
		opponent = aim_target
	elif not is_ai and not lock_on:
		_face_free_input()
	var aim: Vector3 = get_aim_direction()
	if not Vector2(aim.x, aim.z).is_zero_approx():
		rotation.y = atan2(-aim.x, -aim.z)
	remote_action_only = false
	_begin_cast(slot, aim)
	if NetworkManager.is_lan_active() and _is_lan_sim_owner():
		rpc("_rpc_skill_event", slot, global_position, rotation.y, aim, GameState.get_slot_domain_barrier(fighter_slot))
	if _is_domain_debuff_live(CombatIds.CHAR_WHALE) and slot != CombatIds.SLOT_F:
		take_domain_drain(16.0, 8.0)
	return true

## 扣除技能资源并记录前摇退款快照。本地 try_skill 与房主权威镜像 _rpc_skill_event 共用，
## 保证房主端对客机施放的 mp/ult/CD 权威扣减，杜绝客机蓝/大招被 150ms 权威同步冲回（白嫖技能）。
func _apply_skill_resource_cost(slot: String) -> void:
	var skills: Dictionary = char_info.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	var cost: float = float(sdata.get("cost", 0.0))
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	var ult_before: float = ult
	var prev_last_cast: String = last_cast_slot
	mp = maxf(0.0, mp - cost)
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

func _has_cast_context() -> bool:
	return (not is_dead and hp > 0.0 and is_inside_tree() and not is_queued_for_deletion()
		and is_instance_valid(arena_ref) and arena_ref.is_inside_tree() and not arena_ref.is_queued_for_deletion()
		and (not arena_ref is ArenaMain or (arena_ref.match_state != "ko" and arena_ref.match_state != "over")))

func _execute_skill(slot: String, aim: Vector3) -> bool:
	if not _has_cast_context() or not aim.is_finite() or not global_position.is_finite():
		return false
	if slot == CombatIds.SLOT_F:
		return _activate_domain()
	return SkillKits.execute(self, slot, aim)
#endregion

#region 反馈和回合结束
func _character_color() -> Color:
	var col: Color = char_info.get("color", Color.WHITE)
	return col

func _character_accent() -> Color:
	var col: Color = char_info.get("accent", _character_color())
	return col

func _play_sfx(sound: String, pitch: float, volume_db: float) -> void:
	AudioManager._play_sound(sound, volume_db, 0.0, pitch)

func _vibrate_mobile(ms: int) -> void:
	if not GameState.is_haptics_enabled():
		return
	if is_local_player and not is_ai and _is_mobile_platform:
		Input.vibrate_handheld(ms)

# KO、胜者定格、断线都可能在前摇内关闭物理帧，不能等下帧清理。
func stop_round_actions() -> void:
	if state_name == "cast" and not cast_fired:
		_abort_cast(false)
	else:
		FighterVisuals.clear_cast_glow(self)
	clear_local_hitstop()
	_surge_pending = false
	remote_action_only = false
	_dodge_invulnerable = false
	_virtual_jump_pending = false
	_parkour_jump_edge = false
	is_wall_sliding = false
	wall_slide_normal = Vector3.ZERO
	wish_dir = Vector3.ZERO
	virtual_move_vec = Vector2.ZERO
	input_buffer.clear()
	if is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_wall_sliding or parkour.is_mantling or parkour.is_edge_assist):
		parkour.cancel_traversal()

func _finish_ko(emit_signal: bool = true) -> void:
	if is_dead:
		return
	is_dead = true
	stop_round_actions()
	hitstun_timer = 0.0
	silence_timer = 0.0
	overload_timer = 0.0
	shield_timer = 0.0
	deep_think_timer = 0.0
	domain_buff_id = ""
	domain_debuff_id = ""
	domain_status_text = ""
	domain_billing_acc = 0.0
	_perfect_trail = 0.0
	_clear_orbit_orbs()
	orbit_timer = 0.0
	orbit_fire_timer = 0.0
	state_name = "ko"
	state_timer = 0.0
	_reset_visual_pose()
	_skeleton_rig.reset_for_round()
	if is_instance_valid(shield_mesh):
		shield_mesh.visible = false
	if is_instance_valid(think_ring):
		think_ring.visible = false
	if is_instance_valid(silence_label):
		silence_label.text = ""
	_update_visual_status(0.0)
	_play_anim("KO_Death", 0.08, 1.0)
	AudioManager.play("ko", 3.0)
	if emit_signal:
		defeated.emit(self)

func play_victory() -> void:
	stop_round_actions()
	state_name = "victory"
	state_timer = 0.0
	_reset_visual_pose()
	_skeleton_rig.reset_for_round()
	velocity.x = 0.0
	velocity.z = 0.0
	_play_anim("Victory", 0.12, 1.0)
#endregion

#region 联机同步和远端动作
func _is_lan_sim_owner() -> bool:
	if not NetworkManager.is_lan_active():
		return true
	if is_ai:
		return NetworkManager.is_hosting
	return is_local_player

func _valid_net_sender(sender: int) -> bool:
	if sender <= 0:
		return false
	if is_ai:
		return sender == 1
	if owner_peer_id > 0:
		return sender == owner_peer_id or sender == 1
	return true

func _tick_remote_action(dt: float) -> void:
	if state_name == "attack":
		attack_elapsed += dt
		state_timer = maxf(0.0, attack_duration - attack_elapsed)
		var p: float = clampf(attack_elapsed / maxf(attack_duration, 0.01), 0.0, 1.0)
		if p >= 0.24 and not attack_active_started:
			_begin_attack_active()
		if p >= 0.34 and not attack_hit_done:
			attack_hit_done = true
			# 联机局内房主权威裁决客机近战判定，避免两端各算各的导致结局分裂。
			if NetworkManager.is_lan_active() and NetworkManager.is_hosting:
				_resolve_melee_hit()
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

func _broadcast_net_state(dt: float) -> void:
	if not NetworkManager.is_lan_active() or not _is_lan_sim_owner() or multiplayer.get_peers().is_empty():
		return
	net_sync_timer += dt
	if net_sync_timer >= 0.033:
		net_sync_timer = 0.0
		rpc("_rpc_sync_state", global_position, rotation.y, anim_cur, hp, mp, ult, is_dead, invuln_timer > 0.0)

@rpc("any_peer", "unreliable_ordered")
func _rpc_sync_state(pos: Vector3, yaw: float, anim: String, rhp: float, rmp: float, rult: float, rdead: bool = false, rinvuln: bool = false) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _valid_net_sender(sender):
		return
	if not pos.is_finite() or not is_finite(yaw) or not is_finite(rhp) or not is_finite(rmp) or not is_finite(rult):
		return
	if not is_dead:
		net_target_pos = pos
		net_target_yaw = yaw
		if anim != "" and anim != anim_cur:
			_play_anim(anim, 0.08, 1.0)
	# 房主是血量与生死的唯一真源：房主只采纳客机的位置/动画/闪避无敌窗口，绝不被客机旧血量覆写。
	if NetworkManager.is_hosting:
		if rinvuln and not is_dead:
			invuln_timer = maxf(invuln_timer, 0.08)
		return
	if sender == 1:
		if absf(rhp - hp) > 0.5:
			hp = clampf(rhp, 0.0, max_hp)
			hp_changed.emit(hp, max_hp)
		mp = clampf(rmp, 0.0, max_mp)
		ult = clampf(rult, 0.0, max_ult)
		if rdead and not is_dead:
			hp = 0.0
			hp_changed.emit(0.0, max_hp)
			_finish_ko(false)

@rpc("authority", "reliable")
func _rpc_apply_auth_hit(new_hp: float, new_mp: float, new_ult: float, dmg_shown: int, impulse: Vector3, heavy: bool, silence_dur: float, attacker_slot: int, is_now_dead: bool, shield_reduced: bool = false) -> void:
	if NetworkManager.is_hosting or not is_finite(new_hp) or not is_finite(new_mp) or not is_finite(new_ult):
		return
	hp = clampf(new_hp, 0.0, max_hp)
	mp = clampf(new_mp, 0.0, max_mp)
	ult = clampf(new_ult, 0.0, max_ult)
	hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	if silence_dur > 0.0:
		silence_timer = maxf(silence_timer, silence_dur)
		show_combat_status("封禁!", Color("#ff3455"))
		state_badge_changed.emit("封禁中！", Color(1.0, 0.16, 0.22))
	if shield_reduced:
		_flash_body(0.11, Color(0.56, 0.95, 1.0), 1.55)
	else:
		_flash_body(0.11 if heavy else 0.075, Color.WHITE, 4.0 if heavy else 2.5)
	var safe_imp := impulse if impulse.is_finite() else Vector3.ZERO
	_spawn_directional_hit_sparks(safe_imp, heavy)
	if dmg_shown > 0 and is_instance_valid(arena_ref) and arena_ref.has_method("spawn_damage_text"):
		arena_ref.spawn_damage_text(global_position + Vector3(0, 2.05, 0), dmg_shown, heavy, silence_dur > 0.0)
	if attacker_slot >= 0 and is_instance_valid(arena_ref) and arena_ref.has_method("get_fighters"):
		for f in arena_ref.get_fighters():
			if f is FighterController and (f as FighterController).fighter_slot == attacker_slot:
				(f as FighterController).total_damage_dealt += float(maxi(dmg_shown, 0))
				break
	if not is_dead and shield_timer <= 0.0 and not is_now_dead:
		velocity = safe_imp
		hitstun_timer = 0.42 if heavy else 0.18
		hitstun_duration = hitstun_timer
		state_name = "hit"
		state_timer = hitstun_timer
		last_hit_kind = Feel.infer_hit_kind("", heavy, safe_imp.y,
				Vector2(safe_imp.x, safe_imp.z).length(), shield_reduced, is_on_floor(), is_now_dead, 999.0)
		_play_anim("Hit_Heavy" if heavy else "Hit_Light", 0.035, 1.55, true)
	if is_now_dead and not is_dead:
		_finish_ko(false)

@rpc("authority", "reliable")
func _rpc_apply_auth_vitals(new_hp: float, new_mp: float, new_ult: float, is_now_dead: bool, silence_t: float = 0.0, overload_t: float = 0.0, status_msg: String = "", status_col: Color = Color.WHITE) -> void:
	if NetworkManager.is_hosting or not is_finite(new_hp) or not is_finite(new_mp) or not is_finite(new_ult):
		return
	var hp_diff := absf(new_hp - hp)
	hp = clampf(new_hp, 0.0, max_hp)
	mp = clampf(new_mp, 0.0, max_mp)
	ult = clampf(new_ult, 0.0, max_ult)
	if hp_diff > 0.25 or is_now_dead:
		hp_changed.emit(hp, max_hp)
	mp_changed.emit(mp, max_mp)
	ult_changed.emit(ult, max_ult)
	silence_timer = maxf(0.0, silence_t)
	overload_timer = maxf(0.0, overload_t)
	if not status_msg.is_empty():
		show_combat_status(status_msg, status_col)
	if is_now_dead and not is_dead:
		_finish_ko(false)

@rpc("any_peer", "reliable")
func _rpc_anim_event(ev: String, pos: Vector3, yaw: float, _extra: Vector3) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _valid_net_sender(sender):
		return
	if not _has_cast_context() or not pos.is_finite() or not is_finite(yaw):
		return
	if ev != "dodge" and not ev.begins_with("attack_"):
		return
	_prepare_action()
	global_position = pos
	net_target_pos = pos
	rotation.y = yaw
	net_target_yaw = yaw
	remote_action_only = true
	if ev == "dodge":
		state_name = "dodge"
		dodge_duration = 0.32
		dodge_elapsed = 0.0
		state_timer = dodge_duration
		_dodge_invulnerable = true
		invuln_timer = 0.36
		ghost_timer = 0.0
		ghost_count = 0
		dodge_dir = _flat_dodge_direction(_extra if _extra.length_squared() > 0.01 else Vector3.ZERO)
		dodge_clip = _dodge_clip_for_dir(dodge_dir)
		_spawn_dodge_ghost()
		_play_dodge_anim(0.0)
		AudioManager.play("dodge", -1.0)
	elif ev.begins_with("attack_"):
		attack_step = clampi(int(ev.split("_")[1]), 1, 4)
		attack_elapsed = 0.0
		attack_duration = _attack_duration(attack_step)
		state_timer = attack_duration
		attack_hit_done = false
		attack_active_started = false
		state_name = "attack"
		_play_attack_anim(0.0)

@rpc("any_peer", "reliable")
func _rpc_skill_event(slot: String, pos: Vector3, yaw: float, aim: Vector3, barrier_mode: int = -1) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not _valid_net_sender(sender):
		return
	slot = slot.to_upper()
	if not _has_cast_context() or not cooldowns.has(slot) or not pos.is_finite() or not is_finite(yaw) or not aim.is_finite():
		return
	if barrier_mode == GameState.DomainBarrierMode.CLOSED or barrier_mode == GameState.DomainBarrierMode.OPEN:
		domain_barrier_mode = barrier_mode
		GameState.set_slot_domain_barrier(fighter_slot, barrier_mode, true)
	_prepare_action()
	global_position = pos
	net_target_pos = pos
	rotation.y = yaw
	net_target_yaw = yaw
	remote_action_only = true
	if NetworkManager.is_hosting:
		# 房主权威：客机施放的技能在此镜像扣减 mp/ult/CD，避免客机资源被 150ms 权威同步冲回。
		_apply_skill_resource_cost(slot)
	_begin_cast(slot, aim)
#endregion

#region 输入缓冲 · FighterInput
func _action_pressed(action: String) -> bool:
	return FighterInput.action_pressed(action)

func _action_just_pressed(action: String) -> bool:
	return FighterInput.action_just_pressed(action)

func _handle_player_input(_dt: float) -> void:
	FighterInput.handle_player_input(self, _dt)

func trigger_virtual_action(action: String) -> void:
	FighterInput.trigger_virtual_action(self, action)

func _read_wish_direction() -> Vector3:
	return FighterInput.read_wish_direction(self)

func _buffer_action(action: String, dir_hint: Vector3) -> void:
	FighterInput.buffer_action(self, action, dir_hint)

func _consume_input_buffer() -> bool:
	return FighterInput.consume_input_buffer(self)
#endregion

#region 角色移动 · FighterLocomotion
func _update_locomotion(dt: float) -> void:
	FighterLocomotion.update_locomotion(self, dt)

func _start_brake(from_velocity: Vector3) -> void:
	FighterLocomotion.start_brake(self, from_velocity)

func _on_landed(impact_speed: float) -> void:
	FighterLocomotion.on_landed(self, impact_speed)

func _current_gravity_scale(dt: float) -> float:
	return FighterLocomotion.current_gravity_scale(self, dt)

func _update_hit_motion(dt: float) -> void:
	FighterLocomotion.update_hit_motion(self, dt)

func _update_dodge(dt: float) -> void:
	FighterLocomotion.update_dodge(self, dt)

func _effective_arena_radius() -> float:
	return FighterLocomotion.effective_arena_radius(self)

func _clamp_to_arena() -> void:
	FighterLocomotion.clamp_to_arena(self)
#endregion

#region 近战 · FighterMelee
func _attack_duration(step: int) -> float:
	return FighterMelee.attack_duration(step)

func _attack_lunge(step: int) -> float:
	return FighterMelee.attack_lunge(step)

func _update_attack(dt: float) -> void:
	FighterMelee.update_attack(self, dt)

func _begin_attack_active() -> void:
	FighterMelee.begin_attack_active(self)

func _resolve_melee_hit() -> void:
	FighterMelee.resolve_melee_hit(self)
#endregion

#region 技能和投射物 · FighterSkills
func _begin_cast(slot: String, aim: Vector3) -> void:
	FighterSkills.begin_cast(self, slot, aim)

func _fire_cast() -> bool:
	return FighterSkills.fire_cast(self)

func _abort_cast(show_tip: bool = true) -> void:
	FighterSkills.abort_cast(self, show_tip)

func _update_cast(dt: float) -> void:
	FighterSkills.update_cast(self, dt)

func _refund_unfired_cast(show_tip: bool = true) -> void:
	FighterSkills.refund_unfired_cast(self, show_tip)

func _activate_domain() -> bool:
	return FighterSkills.activate_domain(self)

func _spawn_proj(type: String, pos: Vector3, dir: Vector3, spd: float, dmg: float, rad: float, life: float, kb: float, ku: float, sil: float, pierce: bool, col: Color, homing: float = 0.0) -> bool:
	return FighterSkills.spawn_proj(self, type, pos, dir, spd, dmg, rad, life, kb, ku, sil, pierce, col, homing)

func _check_surge_contact() -> void:
	FighterSkills.check_surge_contact(self)

func _clear_orbit_orbs() -> void:
	FighterSkills.clear_orbit_orbs(self)

func _spawn_orbit_orbs() -> void:
	FighterSkills.spawn_orbit_orbs(self)

func _update_orbit_orbs(dt: float) -> void:
	FighterSkills.update_orbit_orbs(self, dt)
#endregion

#region 生命和状态 · FighterVitals
func _tick_timers(dt: float) -> void:
	FighterVitals.tick_timers(self, dt)
	FighterInput.expire_buffer(self, dt)

func _update_domain_billing(dt: float) -> void:
	FighterVitals.update_domain_billing(self, dt)

func collect_pickup(kind: String, amount: float) -> void:
	FighterVitals.collect_pickup(self, kind, amount)

func show_combat_status(message: String, tint: Color, use_shared_cooldown: bool = true) -> void:
	FighterVitals.show_combat_status(self, message, tint, use_shared_cooldown)

func _blocks_hit(attacker: Node) -> bool:
	return FighterVitals.blocks_hit(self, attacker)

func _on_perfect_dodge(_attacker: Node) -> void:
	FighterVitals.on_perfect_dodge(self, _attacker)

## 返回本次是否实际扣血。训练木桩可能在 hp_changed 回调中立即补满，不能事后比较血量。
## 命中成功时同步记录受击类型，供空中挑飞低重力滞空（FighterLocomotion）消费。
func take_hit(amount: float, impulse: Vector3, heavy: bool, attacker: Node, silence_dur: float = 0.0, melee: Dictionary = {}) -> bool:
	var kind := _infer_hit_kind(amount, impulse, heavy, attacker, melee)
	if FighterVitals.take_hit(self, amount, impulse, heavy, attacker, silence_dur, melee):
		last_hit_kind = kind
		return true
	return false

## 与 FighterVitals.take_hit 内部的 infer_hit_kind 保持同一输入（护盾/致死/来源距离/落地状态），
## 供控制器在命中结算成功后记录受击类型，避免破坏 FightVitals 的权威扣血路径。
func _infer_hit_kind(amount: float, impulse: Vector3, heavy: bool, attacker: Node, melee: Dictionary) -> String:
	var damage_mul: float = 0.65 if domain_buff_id == CombatIds.CHAR_CLAUDE else 1.0
	if shield_timer > 0.0:
		damage_mul = minf(damage_mul, 0.25)
	var lethal: bool = (hp - amount * damage_mul) <= 0.0
	var dist := 999.0
	if attacker is Node3D and attacker != self:
		dist = global_position.distance_to((attacker as Node3D).global_position)
	return Feel.infer_hit_kind(str(melee.get("hit_kind", "")), heavy, impulse.y,
			Vector2(impulse.x, impulse.z).length(), shield_timer > 0.0, is_on_floor(), lethal, dist)

func take_domain_drain(hp_dmg: float, mp_loss: float) -> void:
	FighterVitals.take_domain_drain(self, hp_dmg, mp_loss)

func apply_overload(dur: float) -> void:
	FighterVitals.apply_overload(self, dur)
#endregion

#region 动画和顿帧 · FighterAnimDriver
func _find_anim_player(n: Node) -> AnimationPlayer:
	return FighterAnimDriver.find_anim_player(n)

func _configure_loop_anims() -> void:
	FighterAnimDriver.configure_loop_anims(anim_player)

func _anim_blend(target: String, requested: float) -> float:
	return FighterAnimDriver.anim_blend(anim_cur, target, requested)

func _has_anim(clip: String) -> bool:
	return FighterAnimDriver.has_anim(anim_player, clip)

func _clip_length(clip: String) -> float:
	return FighterAnimDriver.get_clip_length(anim_player, clip)

func clear_local_hitstop() -> void:
	FighterAnimDriver.clear_local_hitstop(self)

func apply_local_hitstop(duration: float, time_scale: float = 0.2, black_flash: bool = false, flash_strength: float = 0.9) -> void:
	FighterAnimDriver.apply_local_hitstop(self, duration, time_scale, black_flash, flash_strength)

func _set_base_anim_speed(base_speed: float) -> void:
	FighterAnimDriver.set_base_anim_speed(self, base_speed)

func _play_anim(aname: String, blend: float = 0.12, speed_s: float = 1.0, restart: bool = false) -> void:
	FighterAnimDriver.play_anim(self, aname, blend, speed_s, restart)

func _should_play_landing(speed: float) -> bool:
	return FighterAnimDriver.should_play_landing(self, speed)

func _play_dodge_anim(p: float) -> void:
	FighterAnimDriver.play_dodge_anim(self, p)

func _dodge_clip_for_dir(dir: Vector3) -> String:
	return FighterAnimDriver.dodge_clip_for_dir(self, dir)

func _attack_clip(step: int) -> String:
	return FighterAnimDriver.attack_clip(self, step)

func _play_attack_anim(p: float) -> void:
	FighterAnimDriver.play_attack_anim(self, p)

func _skill_clip(slot: String) -> String:
	return FighterAnimDriver.skill_clip(self, slot)

func _play_cast_anim() -> void:
	FighterAnimDriver.play_cast_anim(self)
#endregion

#region 程序化姿态 · FighterVisualPose
func _reset_visual_pose() -> void:
	FighterVisualPose.reset_visual_pose(self)

func _measure_motion(dt: float) -> void:
	FighterVisualPose.measure_motion(self, dt)

func _spring_step(value: float, vel: float, target: float, frequency: float, damping: float, dt: float) -> Vector2:
	return FighterVisualPose.spring_step(value, vel, target, frequency, damping, dt)

func _brake_strength(speed: float) -> float:
	return FighterVisualPose.brake_strength(self, speed)

func _update_procedural_body_lean(dt: float) -> void:
	FighterVisualPose.update_procedural_body_lean(self, dt)

func _apply_body_pose(angles: Vector3, lift: float, stretch: float, damping: float, dt: float) -> void:
	FighterVisualPose.apply_body_pose(self, angles, lift, stretch, damping, dt)
#endregion

#region 模型特效 · FighterVisuals
func _update_visual_status(dt: float) -> void:
	FighterVisuals.update_visual_status(self, dt)

func _spawn_second_jump_rings() -> void:
	FighterVisuals.spawn_second_jump_rings(self)

func _update_step_dust(dt: float) -> void:
	FighterVisuals.update_step_dust(self, dt)

func _spawn_dodge_ghost() -> void:
	FighterVisuals.spawn_dodge_ghost(self)

func _spawn_dust(pos: Vector3, col: Color, radius: float) -> void:
	FighterVisuals.spawn_dust(self, pos, col, radius)

func _flash_body(duration: float, tint: Color, energy: float) -> void:
	FighterVisuals.flash_body(self, duration, tint, energy)

func _spawn_directional_hit_sparks(impulse: Vector3, heavy: bool) -> void:
	FighterVisuals.spawn_directional_hit_sparks(self, impulse, heavy)
#endregion
