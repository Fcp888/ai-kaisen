extends RefCounted
## 角色装配、回合重置、物理帧调度与 KO/胜利收尾。所有逻辑与 FighterController 保持逐行等价。

const FighterInput = preload("res://scripts/fighter/modules/FighterInput.gd")
const FighterLocomotion = preload("res://scripts/fighter/modules/FighterLocomotion.gd")
const FighterMelee = preload("res://scripts/fighter/modules/FighterMelee.gd")
const FighterSkills = preload("res://scripts/fighter/modules/FighterSkills.gd")
const FighterVitals = preload("res://scripts/fighter/modules/FighterVitals.gd")
const FighterVisualPose = preload("res://scripts/fighter/modules/FighterVisualPose.gd")
const FighterVisuals = preload("res://scripts/fighter/modules/FighterVisuals.gd")
const FighterActionNet = preload("res://scripts/fighter/modules/FighterActionNet.gd")
const WhaleBillingRules = preload("res://scripts/fighter/modules/WhaleBillingRules.gd")
const ChatgptDragonAura = preload("res://scripts/fighter/modules/ChatgptDragonAura.gd")
const GeminiStarCombo = preload("res://scripts/fighter/modules/GeminiStarCombo.gd")

static func _clear_char_mechanic_states(fighter: FighterController) -> void:
	WhaleBillingRules.clear_state(fighter)
	ChatgptDragonAura.clear_state(fighter)
	GeminiStarCombo.clear_state(fighter)

static func on_ready(fighter: FighterController) -> void:
	# 在 AnimationPlayer 本帧采样后恢复速度，短至 16ms 的星弹也能压住一帧。物理顺序不变。
	fighter.process_priority = 1
	fighter.collision_layer = FighterController.CombatIds.LAYER_FIGHTER
	fighter.collision_mask = FighterController.CombatIds.LAYER_WORLD
	# CharacterBody3D 抗卡边：小安全边距 + 低滑移角 + 50°可站坡角，消除 90° 边角吸住与半空急停。
	fighter.safe_margin = 0.04
	fighter.wall_min_slide_angle = deg_to_rad(10.0)
	fighter.floor_max_angle = deg_to_rad(50.0)
	fighter.floor_stop_on_slope = false
	var col: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.72
	col.shape = cap
	col.position.y = 0.86
	fighter.add_child(col)
	fighter._body_collider = col
	fighter._is_mobile_platform = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	fighter.prev_yaw = fighter.rotation.y
	fighter.net_target_pos = fighter.global_position
	fighter.net_target_yaw = fighter.rotation.y

static func on_exit_tree(fighter: FighterController) -> void:
	_clear_char_mechanic_states(fighter)
	fighter.clear_local_hitstop()
	fighter._skeleton_rig.dispose()
	fighter.input_buffer.clear()
	fighter._pending_cast_refund.clear()
	for orb: MeshInstance3D in fighter.orbit_orbs:
		if is_instance_valid(orb) and orb.get_parent() == null:
			orb.free()
	fighter.orbit_orbs.clear()
	for ghost: MeshInstance3D in fighter._ghosts:
		if is_instance_valid(ghost) and ghost.get_parent() == null:
			ghost.free()
	fighter._ghosts.clear()
	fighter._ghost_next = 0
	fighter.arena_ref = null
	fighter.opponent = null

static func setup_fighter(fighter: FighterController, id: String, slot: int, local: bool, ai: bool, arena: Node) -> void:
	fighter.clear_local_hitstop()
	fighter.char_id = id
	fighter.fighter_slot = slot
	fighter.is_local_player = local
	fighter.is_ai = ai
	fighter.arena_ref = arena
	fighter.add_to_group("fighters")
	if fighter.parkour == null:
		fighter.parkour = ParkourController.new()
		fighter.add_child(fighter.parkour)
	fighter.parkour.setup(fighter)
	fighter.char_info = GameState.get_char(id)
	fighter.max_hp = float(fighter.char_info["max_hp"])
	fighter.hp = fighter.max_hp
	fighter.mp = fighter.max_mp
	fighter.ult = 100.0 if GameState.mode == GameState.GameMode.TRAINING else 35.0
	fighter._ult_was_full = fighter.ult >= fighter.max_ult
	fighter._domain_ready_guard = 0.0
	fighter.move_speed = float(fighter.char_info["move_speed"])

	fighter._clear_orbit_orbs()
	for old_ghost: MeshInstance3D in fighter._ghosts:
		if is_instance_valid(old_ghost):
			old_ghost.queue_free()
	fighter._ghosts.clear()
	fighter._ghost_next = 0
	for old_node: Node in [fighter.model_root, fighter._fighter_ring, fighter.shield_mesh, fighter.think_ring, fighter.silence_label]:
		if is_instance_valid(old_node):
			old_node.queue_free()
	fighter.anim_player = null
	fighter.anim_cur = ""
	fighter.model_root = Node3D.new()
	fighter.add_child(fighter.model_root)
	reset_feel_state(fighter)

	FighterVisuals.load_model(fighter)
	fighter._skeleton_rig.bind(fighter.model_root)
	FighterVisuals.build_indicators(fighter)

	fighter.net_target_pos = fighter.global_position
	fighter.net_target_yaw = fighter.rotation.y
	fighter.prev_yaw = fighter.rotation.y
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	fighter.lock_changed.emit(fighter.lock_on)

static func reset_for_new_round(fighter: FighterController, spawn_pos: Vector3, face_pos: Vector3) -> void:
	_clear_char_mechanic_states(fighter)
	if fighter.char_info.has("move_speed"):
		fighter.move_speed = float(fighter.char_info["move_speed"])
	fighter.clear_local_hitstop()
	fighter._training_release_frame = -1
	fighter.is_dead = false
	fighter.hp = fighter.max_hp
	fighter.mp = fighter.max_mp
	fighter.ult = 0.0
	fighter._ult_was_full = false
	fighter._domain_ready_guard = 0.0
	for slot: String in fighter.cooldowns:
		fighter.cooldowns[slot] = 0.0
	fighter.state_name = "idle"
	fighter.state_timer = 0.0
	fighter.invuln_timer = 0.0
	fighter._dodge_invulnerable = false
	fighter._perfect_dodge_cd = 0.0
	fighter._perfect_trail = 0.0
	for ghost: MeshInstance3D in fighter._ghosts:
		if is_instance_valid(ghost):
			ghost.hide()
	fighter.dodge_elapsed = 0.0
	fighter.dodge_dir = Vector3.ZERO
	fighter._surge_pending = false
	fighter.ghost_timer = 0.0
	fighter.ghost_count = 0
	fighter.hitstun_timer = 0.0
	fighter.hitstun_duration = 0.0
	fighter.hit_direction = Vector3.ZERO
	fighter.last_hit_kind = ""
	fighter.silence_timer = 0.0
	fighter.overload_timer = 0.0
	fighter.status_popup_cooldown = 0.0
	fighter.shield_timer = 0.0
	fighter._shield_feedback_cd = 0.0
	fighter.deep_think_timer = 0.0
	fighter.domain_buff_id = ""
	fighter.domain_debuff_id = ""
	fighter.domain_status_text = ""
	fighter.domain_billing_acc = 0.0
	fighter.last_cast_slot = ""
	fighter.cast_slot = ""
	fighter.cast_elapsed = 0.0
	fighter.cast_duration = 0.0
	fighter.cast_release_at = 0.0
	fighter.cast_aim = Vector3.FORWARD
	fighter.cast_fired = false
	fighter._pre_domain_invuln = 0.0
	fighter._pre_domain_dodge = false
	fighter._pending_cast_refund.clear()
	fighter.remote_action_only = false
	fighter.attack_step = 0
	fighter.attack_combo_window = 0.0
	fighter.attack_elapsed = 0.0
	fighter.attack_duration = 0.0
	fighter.attack_active_started = false
	fighter.attack_hit_done = false
	fighter.net_sync_timer = 0.0
	FighterVisuals.clear_cast_glow(fighter)
	fighter.combo_count = 0
	fighter.combo_decay = 0.0
	fighter._clear_orbit_orbs()
	fighter.orbit_timer = 0.0
	fighter.orbit_fire_timer = 0.0
	reset_feel_state(fighter)
	fighter.start_dust_cooldown = 0.0
	fighter.velocity = Vector3.ZERO
	fighter.wish_dir = Vector3.ZERO
	fighter.virtual_move_vec = Vector2.ZERO
	fighter.aim_dir_override = Vector3.ZERO
	fighter.jumps_left = FighterController.MAX_JUMPS
	fighter.air_dashes_left = FighterController.MAX_AIR_DASHES
	fighter._coyote_timer = 0.0
	fighter._parkour_jump_edge = false
	fighter._virtual_jump_pending = false
	fighter.is_wall_sliding = false
	fighter.wall_slide_normal = Vector3.ZERO
	if fighter.parkour != null:
		fighter.parkour.reset_for_new_round()
	fighter.global_position = spawn_pos
	var facing: Vector3 = face_pos - spawn_pos
	if not Vector2(facing.x, facing.z).is_zero_approx():
		fighter.rotation.y = atan2(-facing.x, -facing.z)
	fighter.prev_yaw = fighter.rotation.y
	fighter.net_target_pos = spawn_pos
	fighter.net_target_yaw = fighter.rotation.y
	fighter.reset_physics_interpolation()
	fighter.anim_cur = ""
	fighter._play_anim("Idle", 0.0)
	fighter._skeleton_rig.reset_for_round()
	fighter._update_visual_status(0.0)
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)
	fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	fighter.combo_changed.emit(0)
	fighter._emit_air_charges()

static func reset_feel_state(fighter: FighterController) -> void:
	fighter.prev_flat_vel = Vector3.ZERO
	fighter.measured_accel = Vector3.ZERO
	fighter.yaw_velocity = 0.0
	fighter.brake_timer = 0.0
	fighter.brake_speed = 0.0
	fighter.brake_dir = Vector3.ZERO
	fighter.brake_dust_done = false
	fighter.takeoff_timer = 0.0
	fighter.landing_timer = 0.0
	fighter.landing_impact = 0.0
	fighter.dodge_recovery_timer = 0.0
	fighter._coast_left = 0.0
	fighter._coast_velocity = Vector3.ZERO
	fighter._step_elapsed = 0.0
	fighter.flash_timer = 0.0
	fighter._flash_until_usec = 0
	if is_instance_valid(fighter._hit_light):
		fighter._hit_light.visible = false
	fighter.input_buffer.clear()
	fighter._reset_visual_pose()

static func physics_step(fighter: FighterController, delta: float) -> void:
	var dt: float = minf(delta, 0.04)
	if not is_finite(delta) or dt <= 0.0:
		return
	if fighter.is_dead:
		if not fighter.is_on_floor():
			fighter.velocity.y -= fighter.gravity * dt
		fighter.velocity.x = move_toward(fighter.velocity.x, 0.0, 10.0 * dt)
		fighter.velocity.z = move_toward(fighter.velocity.z, 0.0, 10.0 * dt)
		fighter.move_and_slide()
		FighterVisualPose.measure_motion(fighter, dt)
		FighterVisualPose.update_procedural_body_lean(fighter, dt)
		fighter._skeleton_rig.tick(fighter, dt)
		return

	# 外部直接施加的硬直或封技可能短于一帧，先处理前摇中断再扣计时器。
	if fighter.state_name == "cast" and not fighter.cast_fired and (fighter.hitstun_timer > 0.0 or fighter.silence_timer > 0.0):
		fighter._abort_cast()
	fighter._tick_timers(dt)
	GeminiStarCombo.tick_speed_surge(fighter)
	fighter._perfect_trail = maxf(0.0, fighter._perfect_trail - dt)
	if fighter._perfect_trail > 0.0 or (fighter.state_name == "dodge" and fighter.ghost_count < 4):
		fighter.ghost_timer -= dt
		if fighter.ghost_timer <= 0.0:
			fighter._spawn_dodge_ghost()
	fighter._update_visual_status(dt)
	if fighter.orbit_timer > 0.0:
		FighterSkills.update_orbit_orbs(fighter, dt)

	if not FighterActionNet.is_lan_sim_owner(fighter):
		FighterActionNet.tick_remote_action(fighter, dt)
		var old_pos: Vector3 = fighter.global_position
		fighter.global_position = fighter.global_position.lerp(fighter.net_target_pos, minf(1.0, dt * 18.0))
		fighter.rotation.y = lerp_angle(fighter.rotation.y, fighter.net_target_yaw, minf(1.0, dt * 18.0))
		if fighter._surge_pending and fighter.state_name == "dodge":
			fighter._check_surge_contact()
		fighter.velocity = (fighter.global_position - old_pos) / dt
		FighterVisualPose.measure_motion(fighter, dt)
		FighterVisualPose.update_procedural_body_lean(fighter, dt)
		fighter._skeleton_rig.tick(fighter, dt)
		return

	var was_on_floor: bool = fighter.is_on_floor()
	fighter._parkour_jump_edge = fighter._virtual_jump_pending and not KeybindManager.is_rebind_open
	fighter._virtual_jump_pending = false
	if fighter.is_local_player and not fighter.is_ai and fighter.state_name != "victory":
		FighterInput.handle_player_input(fighter, dt)
	var action_started_pre: bool = fighter._consume_input_buffer()
	if fighter.is_dead:
		return

	var parkour_active: bool = false
	if fighter.parkour != null and fighter.hitstun_timer <= 0.0 and fighter.state_name != "attack" and fighter.state_name != "cast" and fighter.state_name != "dodge" and fighter.state_name != "victory":
		parkour_active = fighter.parkour.step_traversal(fighter.wish_dir, fighter._parkour_jump_edge and fighter.overload_timer <= 0.0, dt)
		if parkour_active:
			var p_anim: String = fighter.parkour.get_recommended_anim()
			if p_anim != "":
				fighter._play_anim(p_anim, 0.06, 0.55 if fighter.parkour.is_wall_sliding else 1.15)
			fighter.state_name = "climb" if fighter.parkour.is_climbing else ("mantle" if fighter.parkour.is_mantling else "jump")
			if not action_started_pre:
				fighter._consume_input_buffer()
	if fighter.parkour != null:
		fighter.is_wall_sliding = fighter.parkour.is_wall_sliding
		fighter.wall_slide_normal = fighter.parkour.wall_normal if fighter.parkour.is_wall_sliding else Vector3.ZERO
	else:
		fighter.is_wall_sliding = false
		fighter.wall_slide_normal = Vector3.ZERO

	if not parkour_active:
		if fighter.hitstun_timer > 0.0:
			FighterLocomotion.update_hit_motion(fighter, dt)
		elif fighter.state_name == "dodge":
			FighterLocomotion.update_dodge(fighter, dt)
		elif fighter.state_name == "attack":
			FighterMelee.update_attack(fighter, dt)
		elif fighter.state_name == "cast":
			FighterSkills.update_cast(fighter, dt)
		elif fighter.state_name == "victory":
			fighter.velocity.x = move_toward(fighter.velocity.x, 0.0, 22.0 * dt)
			fighter.velocity.z = move_toward(fighter.velocity.z, 0.0, 22.0 * dt)
			fighter._play_anim("Victory", 0.12, 1.0)
		else:
			FighterLocomotion.update_locomotion(fighter, dt)

		# 状态尾帧立即消费缓冲，无空窗吃键；若本帧开头已启动新动作则不再二次消费，避免 dodge <-> jump 互吞。
		if not action_started_pre and not fighter.is_dead and fighter.hitstun_timer <= 0.0 and fighter.state_name != "victory":
			fighter._consume_input_buffer()

		var gravity_scale: float = FighterLocomotion.current_gravity_scale(fighter, dt)
		if not was_on_floor:
			fighter.velocity.y -= fighter.gravity * gravity_scale * dt
		elif fighter.velocity.y < 0.0:
			fighter.velocity.y = -0.5

	if fighter.is_dead:
		return
	var impact_vy: float = fighter.velocity.y
	var mantling: bool = fighter.parkour != null and fighter.parkour.is_mantling
	if not mantling:
		fighter.move_and_slide()
	# 跳跃 / 空中 Shift 闪现撞上建筑上沿或 90° 边角：物理移动后立即尝试顺滑登台，避免闪现死卡角上。
	var edge_assist_ok: bool = (not mantling and fighter.parkour != null and not fighter.is_on_floor() and fighter.hitstun_timer <= 0.0
		and (fighter.state_name == "jump" or fighter.state_name == "dodge" or fighter.state_name == "climb") and not fighter.parkour.is_climbing)
	if edge_assist_ok:
		var move_hint: Vector3 = fighter.wish_dir if fighter.wish_dir.length_squared() > 0.04 else Vector3(fighter.velocity.x, 0.0, fighter.velocity.z)
		if move_hint.length_squared() > 0.04 and fighter.parkour.try_edge_assist(move_hint, dt):
			fighter._consume_input_buffer()
	if fighter._surge_pending:
		if fighter.state_name == "dodge":
			fighter._check_surge_contact()
		else:
			fighter._surge_pending = false
	var landed_this_frame: bool = not was_on_floor and fighter.is_on_floor()
	if landed_this_frame and impact_vy < -1.5:
		FighterLocomotion.on_landed(fighter, -impact_vy)
	# 土狼时间：脚刚离开平台边缘仍保留 0.11s 地面跳资格；落地则回满空中资源。
	if fighter.is_on_floor():
		var charges_changed: bool = fighter.jumps_left != FighterController.MAX_JUMPS or fighter.air_dashes_left != FighterController.MAX_AIR_DASHES
		fighter.jumps_left = FighterController.MAX_JUMPS
		fighter.air_dashes_left = FighterController.MAX_AIR_DASHES
		fighter._coyote_timer = FighterController.COYOTE_TIME
		if charges_changed or landed_this_frame:
			fighter._emit_air_charges()
	else:
		fighter._coyote_timer = maxf(0.0, fighter._coyote_timer - dt)
	FighterLocomotion.clamp_to_arena(fighter)
	FighterVisuals.update_step_dust(fighter, dt)
	FighterVitals.update_domain_billing(fighter, dt)
	FighterVisualPose.measure_motion(fighter, dt)
	FighterVisualPose.update_procedural_body_lean(fighter, dt)
	fighter._skeleton_rig.tick(fighter, dt)
	FighterActionNet.broadcast_net_state(fighter, dt)

# KO、胜者定格、断线都可能在前摇内关闭物理帧，不能等下帧清理。
static func stop_round_actions(fighter: FighterController) -> void:
	if fighter.state_name == "cast" and not fighter.cast_fired:
		fighter._abort_cast(false)
	else:
		FighterVisuals.clear_cast_glow(fighter)
	fighter.clear_local_hitstop()
	fighter._surge_pending = false
	fighter.remote_action_only = false
	fighter._dodge_invulnerable = false
	fighter._virtual_jump_pending = false
	fighter._parkour_jump_edge = false
	fighter.is_wall_sliding = false
	fighter.wall_slide_normal = Vector3.ZERO
	fighter.wish_dir = Vector3.ZERO
	fighter.virtual_move_vec = Vector2.ZERO
	fighter.input_buffer.clear()
	if is_instance_valid(fighter.parkour) and (fighter.parkour.is_climbing or fighter.parkour.is_wall_sliding or fighter.parkour.is_mantling or fighter.parkour.is_edge_assist):
		fighter.parkour.cancel_traversal()

static func finish_ko(fighter: FighterController, emit_signal: bool = true) -> void:
	if fighter.is_dead:
		return
	fighter.is_dead = true
	_clear_char_mechanic_states(fighter)
	stop_round_actions(fighter)
	fighter.hitstun_timer = 0.0
	fighter.silence_timer = 0.0
	fighter.overload_timer = 0.0
	fighter.shield_timer = 0.0
	fighter.deep_think_timer = 0.0
	fighter.domain_buff_id = ""
	fighter.domain_debuff_id = ""
	fighter.domain_status_text = ""
	fighter.domain_billing_acc = 0.0
	fighter._perfect_trail = 0.0
	fighter._clear_orbit_orbs()
	fighter.orbit_timer = 0.0
	fighter.orbit_fire_timer = 0.0
	fighter.state_name = "ko"
	fighter.state_timer = 0.0
	fighter._reset_visual_pose()
	fighter._skeleton_rig.reset_for_round()
	if is_instance_valid(fighter.shield_mesh):
		fighter.shield_mesh.visible = false
	if is_instance_valid(fighter.think_ring):
		fighter.think_ring.visible = false
	if is_instance_valid(fighter.silence_label):
		fighter.silence_label.text = ""
	fighter._update_visual_status(0.0)
	fighter._play_anim("KO_Death", 0.08, 1.0)
	AudioManager.play("ko", 3.0)
	if emit_signal:
		fighter.defeated.emit(fighter)

static func play_victory(fighter: FighterController) -> void:
	stop_round_actions(fighter)
	fighter.state_name = "victory"
	fighter.state_timer = 0.0
	fighter._reset_visual_pose()
	fighter._skeleton_rig.reset_for_round()
	fighter.velocity.x = 0.0
	fighter.velocity.z = 0.0
	fighter._play_anim("Victory", 0.12, 1.0)
