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
const FighterLifecycle = preload("res://scripts/fighter/modules/FighterLifecycle.gd")
const FighterActionNet = preload("res://scripts/fighter/modules/FighterActionNet.gd")
const FighterAimHelper = preload("res://scripts/fighter/modules/FighterAimHelper.gd")
const FighterRuleHelper = preload("res://scripts/fighter/modules/FighterRuleHelper.gd")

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
var _ult_was_full: bool = false
var _domain_ready_guard: float = 0.0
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
var _clip_start_speed: float = 1.0
var _local_hitstop_until_usec: int = 0
var _local_hitstop_scale: float = 1.0
var _local_hitstop_base_anim_speed: float = 1.0
var invuln_timer: float = 0.0
var _dodge_invulnerable: bool = false
var _training_release_frame: int = -1
var _perfect_dodge_cd: float = 0.0
var hitstun_timer: float = 0.0
var silence_timer: float = 0.0
var overload_timer: float = 0.0
var status_popup_cooldown: float = 0.0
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
var _surge_pending: bool = false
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
var _flash_until_usec: int = 0
var ghost_timer: float = 0.0
const GHOST_LIFE = FighterVisuals.GHOST_LIFE
const GHOST_LIMIT = FighterVisuals.GHOST_LIMIT
var _ghosts: Array[MeshInstance3D] = []
var _ghost_next: int = 0
var _perfect_trail: float = 0.0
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
var _breath_phase: float = 0.0
var _coast_left: float = 0.0
var _coast_velocity: Vector3 = Vector3.ZERO

# 起步 / 刹车 / 起跳 / 落地 / 闪避收势。
var brake_timer: float = 0.0
var brake_duration: float = 0.28
var brake_speed: float = 0.0
var brake_dir: Vector3 = Vector3.ZERO
var brake_dust_done: bool = false
const TAKEOFF_TIME: float = 0.18
const LANDING_TIME: float = 0.28
const LANDING_SQUASH_TIME = FighterVisualPose.LANDING_SQUASH_TIME
const RUN_THRESHOLD: float = 0.35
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
var _pre_domain_invuln: float = 0.0
var _pre_domain_dodge: bool = false
var hit_direction: Vector3 = Vector3.ZERO
var hitstun_duration: float = 0.0
## 最近一次命中生效的受击类型（Feel.HIT_KIND_*）；空中挑飞低重力滞空（FighterLocomotion）据此判定。
var last_hit_kind: String = ""

#region 生命周期和逐帧调度 · FighterLifecycle
func _init() -> void:
	for slot: String in CombatIds.ALL_SLOTS:
		cooldowns[slot] = 0.0
func _ready() -> void: FighterLifecycle.on_ready(self)
func _exit_tree() -> void: FighterLifecycle.on_exit_tree(self)
func setup_fighter(id: String, slot: int, local: bool, ai: bool, arena: Node) -> void: FighterLifecycle.setup_fighter(self, id, slot, local, ai, arena)
func reset_for_new_round(spawn_pos: Vector3, face_pos: Vector3) -> void: FighterLifecycle.reset_for_new_round(self, spawn_pos, face_pos)
func _physics_process(delta: float) -> void: FighterLifecycle.physics_step(self, delta)
func _process(delta: float) -> void: FighterRuleHelper.process_visual_tick(self, delta)
func stop_round_actions() -> void: FighterLifecycle.stop_round_actions(self)
func _finish_ko(emit_signal: bool = true) -> void: FighterLifecycle.finish_ko(self, emit_signal)
func play_victory() -> void: FighterLifecycle.play_victory(self)
func is_local_hitstop_active() -> bool: return _local_hitstop_until_usec > 0
func is_training_dodge_frame() -> bool: return state_name == "dodge" or (_dodge_invulnerable and invuln_timer > 0.0)
func get_training_frame_state() -> int: return FighterRuleHelper.get_training_frame_state(self)
func _is_domain_debuff_live(cid: String) -> bool: return FighterRuleHelper.is_domain_debuff_live(self, cid)
#endregion

#region 输入、取消判定和空中配额
func _handle_lock_toggle_input() -> void:
	if is_instance_valid(arena_ref) and arena_ref.has_method("handle_local_lock_toggle"):
		arena_ref.handle_local_lock_toggle(self)
	else:
		set_lock_on(not lock_on, true)
func set_virtual_move(vec: Vector2) -> void: virtual_move_vec = vec.limit_length(1.0)
func _can_cancel_into(action: String) -> bool: return FighterRuleHelper.can_cancel_into(self, action)
func _can_jump() -> bool: return FighterRuleHelper.can_jump(self)
func _perform_jump() -> void: FighterActionNet.perform_jump(self)
func _emit_air_charges() -> void: air_charges_changed.emit(jumps_left, MAX_JUMPS, air_dashes_left, MAX_AIR_DASHES)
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
func is_soft_locked() -> bool: return lock_on
func _combat_targets() -> Array: return FighterAimHelper.combat_targets(self)
func _is_live_enemy(foe: FighterController) -> bool: return FighterAimHelper.is_live_enemy(self, foe)
func _resolve_living_enemy() -> FighterController: return FighterAimHelper.resolve_living_enemy(self)
func _resolve_aim_target() -> FighterController: return FighterAimHelper.resolve_aim_target(self)
func _face_free_input() -> void: FighterAimHelper.face_free_input(self)
func _unit_or(direction: Vector3, fallback: Vector3) -> Vector3: return FighterAimHelper.unit_or(direction, fallback)
func _flat_dodge_direction(direction: Vector3) -> Vector3: return FighterAimHelper.flat_dodge_direction(self, direction)
func get_aim_direction() -> Vector3: return FighterAimHelper.get_aim_direction(self)
func _has_melee_los(from_pos: Vector3, to_pos: Vector3, foe: FighterController) -> bool: return FighterAimHelper.has_melee_los(self, from_pos, to_pos, foe)
#endregion

#region 动作入口、反馈与联机同步 · FighterActionNet
func try_dodge(dir_hint: Vector3) -> bool: return FighterActionNet.try_dodge(self, dir_hint)
func try_attack() -> bool: return FighterActionNet.try_attack(self)
func try_skill(slot: String) -> bool: return FighterActionNet.try_skill(self, slot)
func _has_cast_context() -> bool: return FighterRuleHelper.has_cast_context(self)
func _execute_skill(slot: String, aim: Vector3) -> bool: return FighterRuleHelper.execute_skill(self, slot, aim)
func _character_color() -> Color:
	var col: Color = char_info.get("color", Color.WHITE)
	return col
func _character_accent() -> Color:
	var col: Color = char_info.get("accent", _character_color())
	return col
func _play_sfx(sound: String, pitch: float, volume_db: float) -> void: AudioManager._play_sound(sound, volume_db, 0.0, pitch)
func _vibrate_mobile(ms: int) -> void:
	if not GameState.is_haptics_enabled():
		return
	if is_local_player and not is_ai and _is_mobile_platform:
		Input.vibrate_handheld(ms)
func _tick_remote_action(dt: float) -> void: FighterActionNet.tick_remote_action(self, dt)

@rpc("any_peer", "unreliable_ordered")
func _rpc_sync_state(pos: Vector3, yaw: float, anim: String, rhp: float, rmp: float, rult: float, rdead: bool = false, rinvuln: bool = false) -> void:
	FighterActionNet.handle_rpc_sync_state(self, pos, yaw, anim, rhp, rmp, rult, rdead, rinvuln)

@rpc("authority", "reliable")
func _rpc_apply_auth_hit(new_hp: float, new_mp: float, new_ult: float, dmg_shown: int, impulse: Vector3, heavy: bool, silence_dur: float, attacker_slot: int, is_now_dead: bool, shield_reduced: bool = false) -> void:
	FighterActionNet.handle_rpc_apply_auth_hit(self, new_hp, new_mp, new_ult, dmg_shown, impulse, heavy, silence_dur, attacker_slot, is_now_dead, shield_reduced)

@rpc("authority", "reliable")
func _rpc_apply_auth_vitals(new_hp: float, new_mp: float, new_ult: float, is_now_dead: bool, silence_t: float = 0.0, overload_t: float = 0.0, status_msg: String = "", status_col: Color = Color.WHITE) -> void:
	FighterActionNet.handle_rpc_apply_auth_vitals(self, new_hp, new_mp, new_ult, is_now_dead, silence_t, overload_t, status_msg, status_col)

@rpc("any_peer", "reliable")
func _rpc_anim_event(ev: String, pos: Vector3, yaw: float, _extra: Vector3) -> void:
	FighterActionNet.handle_rpc_anim_event(self, ev, pos, yaw, _extra)

@rpc("any_peer", "reliable")
func _rpc_skill_event(slot: String, pos: Vector3, yaw: float, aim: Vector3, barrier_mode: int = -1) -> void:
	FighterActionNet.handle_rpc_skill_event(self, slot, pos, yaw, aim, barrier_mode)
#endregion

#region 现有子模块转发（保留所有外部与子模块调用入口）
func trigger_virtual_action(action: String) -> void: FighterInput.trigger_virtual_action(self, action)
func _buffer_action(action: String, dir_hint: Vector3) -> void: FighterInput.buffer_action(self, action, dir_hint)
func _consume_input_buffer() -> bool: return FighterInput.consume_input_buffer(self)
func _update_locomotion(dt: float) -> void: FighterLocomotion.update_locomotion(self, dt)
func _update_dodge(dt: float) -> void: FighterLocomotion.update_dodge(self, dt)
func _effective_arena_radius() -> float: return FighterLocomotion.effective_arena_radius(self)
func _attack_duration(step: int) -> float: return FighterMelee.attack_duration(step)
func _update_attack(dt: float) -> void: FighterMelee.update_attack(self, dt)
func _resolve_melee_hit() -> void: FighterMelee.resolve_melee_hit(self)
func _begin_cast(slot: String, aim: Vector3) -> void: FighterSkills.begin_cast(self, slot, aim)
func _abort_cast(show_tip: bool = true) -> void: FighterSkills.abort_cast(self, show_tip)
func _update_cast(dt: float) -> void: FighterSkills.update_cast(self, dt)
func _refund_unfired_cast(show_tip: bool = true) -> void: FighterSkills.refund_unfired_cast(self, show_tip)
func _check_surge_contact() -> void: FighterSkills.check_surge_contact(self)
func _clear_orbit_orbs() -> void: FighterSkills.clear_orbit_orbs(self)
func _spawn_orbit_orbs() -> void: FighterSkills.spawn_orbit_orbs(self)
func _tick_timers(dt: float) -> void:
	FighterVitals.tick_timers(self, dt)
	FighterInput.expire_buffer(self, dt)
func collect_pickup(kind: String, amount: float) -> void: FighterVitals.collect_pickup(self, kind, amount)
func show_combat_status(message: String, tint: Color, use_shared_cooldown: bool = true) -> void: FighterVitals.show_combat_status(self, message, tint, use_shared_cooldown)
func take_hit(amount: float, impulse: Vector3, heavy: bool, attacker: Node, silence_dur: float = 0.0, melee: Dictionary = {}) -> bool:
	var kind: String = _infer_hit_kind(amount, impulse, heavy, attacker, melee)
	if FighterVitals.take_hit(self, amount, impulse, heavy, attacker, silence_dur, melee):
		last_hit_kind = kind
		return true
	return false
func _infer_hit_kind(amount: float, impulse: Vector3, heavy: bool, attacker: Node, melee: Dictionary) -> String: return FighterAimHelper.infer_hit_kind(self, amount, impulse, heavy, attacker, melee)
func take_domain_drain(hp_dmg: float, mp_loss: float) -> void: FighterVitals.take_domain_drain(self, hp_dmg, mp_loss)
func apply_overload(dur: float) -> void: FighterVitals.apply_overload(self, dur)
func _find_anim_player(n: Node) -> AnimationPlayer: return FighterAnimDriver.find_anim_player(n)
func _configure_loop_anims() -> void: FighterAnimDriver.configure_loop_anims(anim_player)
func clear_local_hitstop() -> void: FighterAnimDriver.clear_local_hitstop(self)
func apply_local_hitstop(duration: float, time_scale: float = 0.2, black_flash: bool = false, flash_strength: float = 0.9) -> void: FighterAnimDriver.apply_local_hitstop(self, duration, time_scale, black_flash, flash_strength)
func _play_anim(aname: String, blend: float = 0.12, speed_s: float = 1.0, restart: bool = false) -> void: FighterAnimDriver.play_anim(self, aname, blend, speed_s, restart)
func _should_play_landing(speed: float) -> bool: return FighterAnimDriver.should_play_landing(self, speed)
func _play_dodge_anim(p: float) -> void: FighterAnimDriver.play_dodge_anim(self, p)
func _play_attack_anim(p: float) -> void: FighterAnimDriver.play_attack_anim(self, p)
func _skill_clip(slot: String) -> String: return FighterAnimDriver.skill_clip(self, slot)
func _play_cast_anim() -> void: FighterAnimDriver.play_cast_anim(self)
func _reset_visual_pose() -> void: FighterVisualPose.reset_visual_pose(self)
func _brake_strength(speed: float) -> float: return FighterVisualPose.brake_strength(self, speed)
func _update_visual_status(dt: float) -> void: FighterVisuals.update_visual_status(self, dt)
func _spawn_dodge_ghost() -> void: FighterVisuals.spawn_dodge_ghost(self)
func _spawn_dust(pos: Vector3, col: Color, radius: float) -> void: FighterVisuals.spawn_dust(self, pos, col, radius)
func _flash_body(duration: float, tint: Color, energy: float) -> void: FighterVisuals.flash_body(self, duration, tint, energy)
func _spawn_directional_hit_sparks(impulse: Vector3, heavy: bool) -> void: FighterVisuals.spawn_directional_hit_sparks(self, impulse, heavy)
#endregion
