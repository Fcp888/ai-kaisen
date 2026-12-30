extends RefCounted

const CombatFeelConfig = preload("res://scripts/combat/CombatFeelConfig.gd")
const CombatQaDomainChecks = preload("res://scripts/qa/CombatQaDomainChecks.gd")
const STEP: float = 1.0 / 60.0

static func _check(qa: Node, ok: bool, label: String) -> void:
	qa.call("_check", ok, label)

static func run_camera_edges(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var old_shake: bool = AudioManager.camera_shake_enabled
	var old_radius: float = arena.arena_builder.arena_radius
	var old_lock: bool = player.lock_on
	var old_winner: FighterController = arena._winner
	AudioManager.camera_shake_enabled = false
	var corner: Vector3 = arena._clear_camera_path(Vector3(14, 15, 4.56), Vector3(16, 15, 4.56))
	_check(qa, corner.x < 14.85 and corner.x >= 14.0, "camera near plane clears a corner missed by its center ray")
	player.set_lock_on(false)
	arena._update_camera(0.0, true)
	arena.free_cam_yaw = PI * 0.5
	arena._update_camera(0.0, true)
	_check(qa, arena.camera.global_position.x < 14.85 and arena.camera.global_transform.is_finite(), "free camera stays on the player side of cover")
	arena._winner = player
	arena.cam_current_pos = Vector3(16, 15, 2.7)
	arena._orbit_winner(STEP)
	_check(qa, arena.camera.global_position.x < 14.85 and arena.camera.global_position.is_equal_approx(arena.cam_current_pos),
		"winner orbit writes its wall correction back to the follow position")
	arena._winner = old_winner
	arena.arena_builder.arena_radius = GameState.ARENA_RADIUS_GIANT
	var center: Vector3 = Vector3.UP * 24.0
	player.reset_for_new_round(center, center + Vector3.FORWARD)
	dummy.reset_for_new_round(center + Vector3.FORWARD * 44.0, center)
	player.set_lock_on(true)
	arena._update_camera(0.0, true)
	var smooth: bool = arena._giant_cam_pull > 0.0 and arena._giant_cam_lift > 0.0
	dummy.global_position = center + Vector3.BACK * 44.0
	for _i: int in range(42):
		var last: Vector3 = arena.camera.global_position
		arena._update_camera(STEP)
		var pos: Vector3 = arena.camera.global_position
		var span: float = Vector2(pos.x, pos.z).length()
		smooth = smooth and span > 4.0 and span <= GameState.ARENA_RADIUS_GIANT + 1.8 and last.distance_to(pos) < 3.0
	_check(qa, smooth and arena.camera.global_position.z < 0.0, "opposite GIANT lock switch orbits the player without crossing the pivot")
	dummy.global_position = center + Vector3.UP * 4.0
	arena.cam_current_look = Vector3(NAN, 0, 0)
	arena._update_camera(STEP)
	_check(qa, arena.camera.global_transform.is_finite() and arena.lock_reticle.global_transform.is_finite(),
		"vertical lock recovers a nonfinite look cache without a singular basis")
	AudioManager.camera_shake_enabled = true
	arena._on_shake_changed(false)
	arena.trigger_camera_punch(Vector3.RIGHT, 0.6, 2.6)
	arena.trigger_camera_punch(Vector3.LEFT, 0.05, 0.25)
	arena.trigger_fov_punch(NAN)
	arena.add_screen_shake(NAN)
	_check(qa, arena._push.x > 0.0 and arena._fov_peak == -2.6 and is_finite(arena.shake_amount),
		"weak follow-up cannot erase a heavy punch and invalid feedback cannot poison the camera")
	arena._on_shake_changed(false)
	AudioManager.camera_shake_enabled = old_shake
	arena.arena_builder.arena_radius = old_radius
	player.set_lock_on(old_lock)

## 个性化镜头：GameState 单一数据源 / 持久化 / ArenaMain 五参数实时消费 / 面板交互与零泄漏销毁。
## 全程备份并还原 user://settings.cfg 与内存默认值，不污染本机配置与后续测试。
static func run_camera_prefs_and_panel(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var player: FighterController = qa.get("player") as FighterController
	var dummy: FighterController = qa.get("dummy") as FighterController
	var cfg_abs: String = ProjectSettings.globalize_path(GameState.SETTINGS_PATH)
	var had_cfg: bool = FileAccess.file_exists(GameState.SETTINGS_PATH)
	var cfg_backup: PackedByteArray = FileAccess.get_file_as_bytes(GameState.SETTINGS_PATH) if had_cfg else PackedByteArray()
	var old_lock: bool = player.lock_on

	GameState.reset_camera_prefs()
	_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.THIRD_PERSON and GameState.camera_height_level == 1
		and GameState.camera_distance_level == 1 and is_equal_approx(GameState.camera_sensitivity, 1.0)
		and not GameState.camera_invert_y, "camera prefs default to third-person / mid height / mid distance / 1.0 sens")
	_check(qa, GameState.get_camera_view_label() == "第三人称（标准）" and GameState.get_camera_height_label() == "中视角"
		and GameState.get_camera_distance_label() == "中", "camera default labels")

	var events: Array[int] = []
	var cb: Callable = func() -> void: events.append(1)
	GameState.camera_prefs_changed.connect(cb)
	GameState.set_camera_prefs(GameState.CameraViewMode.OVER_SHOULDER, 2, 0, 1.5, true)
	_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.OVER_SHOULDER and GameState.camera_height_level == 2
		and GameState.camera_distance_level == 0 and is_equal_approx(GameState.camera_sensitivity, 1.5)
		and GameState.camera_invert_y and events.size() == 1, "set_camera_prefs applies and emits once")
	_check(qa, GameState.get_camera_view_label() == "越肩近景" and GameState.get_camera_height_label() == "高视角"
		and GameState.get_camera_distance_label() == "近", "camera non-default labels")
	var saved: ConfigFile = ConfigFile.new()
	_check(qa, saved.load(GameState.SETTINGS_PATH) == OK
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_view_mode", -1)) == GameState.CameraViewMode.OVER_SHOULDER
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_height_level", -1)) == 2
		and int(saved.get_value(GameState.SETTINGS_SECTION, "camera_distance_level", -1)) == 0
		and is_equal_approx(float(saved.get_value(GameState.SETTINGS_SECTION, "camera_sensitivity", 0.0)), 1.5)
		and bool(saved.get_value(GameState.SETTINGS_SECTION, "camera_invert_y", false)) == true,
		"camera prefs persisted to user://settings.cfg")
	GameState.set_camera_prefs(9, -3, 7, 99.0, true)
	_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON and GameState.camera_height_level == 0
		and GameState.camera_distance_level == 2 and is_equal_approx(GameState.camera_sensitivity, GameState.CAMERA_SENS_MAX),
		"camera prefs clamp out-of-range values")
	GameState.set_camera_prefs(0, 1, 1, NAN, false)
	_check(qa, is_equal_approx(GameState.camera_sensitivity, 1.0), "non-finite sensitivity falls back to 1.0")
	GameState.reset_camera_prefs()
	_check(qa, GameState.camera_view_mode == 0 and GameState.camera_height_level == 1 and GameState.camera_distance_level == 1
		and is_equal_approx(GameState.camera_sensitivity, 1.0) and not GameState.camera_invert_y,
		"reset_camera_prefs restores defaults")
	GameState.camera_prefs_changed.disconnect(cb)

	# ArenaMain 实时消费：默认机位不变 / 越肩拉近 / 第一人称隐藏头模并切回恢复 / 高度 / 距离。
	player.reset_for_new_round(Vector3(-4.0, 0.05, 0.0), Vector3(4.0, 0.05, 0.0))
	dummy.reset_for_new_round(Vector3(4.0, 0.05, 0.0), Vector3(-4.0, 0.05, 0.0))
	player.set_lock_on(true, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	GameState.reset_camera_prefs()
	arena._update_camera(0.0, true)
	var base_pos: Vector3 = arena.camera.global_position
	var base_dist: float = base_pos.distance_to(player.global_position)
	_check(qa, player.model_root.visible, "default third-person keeps local model visible")
	arena._update_camera(0.0, true)
	_check(qa, arena.camera.global_position.is_equal_approx(base_pos), "default camera params identical after re-update")

	GameState.set_camera_prefs(GameState.CameraViewMode.OVER_SHOULDER, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var os_pos: Vector3 = arena.camera.global_position
	_check(qa, not os_pos.is_equal_approx(base_pos) and os_pos.distance_to(player.global_position) < base_dist,
		"over-shoulder pulls camera closer than default third-person")

	GameState.set_camera_prefs(GameState.CameraViewMode.FIRST_PERSON, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var eye: Vector3 = player.global_position + Vector3.UP * 1.56
	_check(qa, not player.model_root.visible and arena.camera.global_position.distance_to(eye) < 0.6,
		"first-person sits at eye height and hides local model")
	GameState.set_camera_prefs(GameState.CameraViewMode.THIRD_PERSON, 1, 1, 1.0, false)
	arena._update_camera(0.0, true)
	_check(qa, player.model_root.visible and arena.camera.global_position.distance_to(eye) > 1.0,
		"switching back to third-person restores local model visibility")

	GameState.set_camera_prefs(0, 0, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var low_y: float = arena.camera.global_position.y
	GameState.set_camera_prefs(0, 2, 1, 1.0, false)
	arena._update_camera(0.0, true)
	var high_y: float = arena.camera.global_position.y
	_check(qa, high_y > low_y + 1.0, "high camera level sits above low level")
	GameState.set_camera_prefs(0, 1, 0, 1.0, false)
	arena._update_camera(0.0, true)
	var near_dist: float = arena.camera.global_position.distance_to(player.global_position)
	GameState.set_camera_prefs(0, 1, 2, 1.0, false)
	arena._update_camera(0.0, true)
	var far_dist: float = arena.camera.global_position.distance_to(player.global_position)
	_check(qa, far_dist > near_dist + 0.5, "far camera distance sits beyond near distance")

	# 灵敏度与 Y 轴反转：鼠标与触控两条输入路径均实时消费。
	GameState.reset_camera_prefs()
	player.set_lock_on(false, false)
	arena.free_cam_yaw = 0.0
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	arena._update_camera(0.0, true)
	arena.apply_mouse_camera_delta(Vector2(100.0, 0.0))
	var yaw_s1: float = arena.cam_user_yaw
	arena.cam_user_yaw = 0.0
	GameState.set_camera_prefs(0, 1, 1, 2.0, false)
	arena.apply_mouse_camera_delta(Vector2(100.0, 0.0))
	var yaw_s2: float = arena.cam_user_yaw
	_check(qa, absf(yaw_s1) > 0.1 and is_equal_approx(yaw_s2, yaw_s1 * 2.0), "mouse yaw scales with camera sensitivity")
	GameState.set_camera_prefs(0, 1, 1, 1.0, false)
	arena.cam_user_pitch = 0.0
	arena.apply_mouse_camera_delta(Vector2(0.0, 100.0))
	var pitch_normal: float = arena.cam_user_pitch
	arena.cam_user_pitch = 0.0
	GameState.set_camera_prefs(0, 1, 1, 1.0, true)
	arena.apply_mouse_camera_delta(Vector2(0.0, 100.0))
	var pitch_inverted: float = arena.cam_user_pitch
	_check(qa, pitch_normal < 0.0 and pitch_inverted > 0.0 and is_equal_approx(pitch_normal, -pitch_inverted),
		"invert Y flips vertical pitch input sign")
	GameState.set_camera_prefs(0, 1, 1, 1.0, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = 0.0
	arena._on_touch_camera_dragged(Vector2(100.0, 50.0))
	var touch_yaw: float = arena.cam_user_yaw
	var touch_pitch: float = arena.cam_user_pitch
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = 0.0
	GameState.set_camera_prefs(0, 1, 1, 1.5, true)
	arena._on_touch_camera_dragged(Vector2(100.0, 50.0))
	_check(qa, is_equal_approx(arena.cam_user_yaw, touch_yaw * 1.5) and is_equal_approx(arena.cam_user_pitch, -touch_pitch * 1.5),
		"touch camera drag honors sensitivity and invert Y")
	GameState.reset_camera_prefs()
	player.set_lock_on(old_lock, false)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	arena._update_camera(0.0, true)

	# CameraSettingsPanel：打开 / 关闭 / 按钮循环 / 滑块 / 恢复默认 / Esc / 销毁零泄漏。
	var panel: CameraSettingsPanel = CameraSettingsPanel.new()
	qa.add_child(panel)
	await qa.get_tree().process_frame
	_check(qa, not panel.visible and panel.layer == 32, "camera panel starts hidden on layer 32")
	var closed_sig: Dictionary = {"n": 0}
	var closed_cb: Callable = func() -> void: closed_sig["n"] = int(closed_sig["n"]) + 1
	panel.closed.connect(closed_cb)
	panel.open_panel()
	await qa.get_tree().process_frame
	var card: Control = panel.find_child("CameraSettingsCard", true, false) as Control
	_check(qa, panel.visible and card != null and card.size.y <= 520.0,
		"camera panel card height <= 520 (h=%.0f)" % (card.size.y if card != null else -1.0))
	var vbtn: Button = panel.find_child("CameraViewButton", true, false) as Button
	var hbtn: Button = panel.find_child("CameraHeightButton", true, false) as Button
	var dbtn: Button = panel.find_child("CameraDistButton", true, false) as Button
	var slider: HSlider = panel.find_child("CameraSensSlider", true, false) as HSlider
	var invert: CheckButton = panel.find_child("CameraInvertYToggle", true, false) as CheckButton
	_check(qa, vbtn != null and hbtn != null and dbtn != null and slider != null and invert != null,
		"camera panel exposes all five controls")
	if vbtn != null and hbtn != null and dbtn != null and slider != null and invert != null:
		GameState.reset_camera_prefs()
		panel._sync_controls()
		vbtn.pressed.emit()
		_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.OVER_SHOULDER and vbtn.text == "越肩近景",
			"view button cycles to over-shoulder")
		vbtn.pressed.emit()
		_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON and dbtn.disabled,
			"view button cycles to first-person and disables distance")
		vbtn.pressed.emit()
		_check(qa, GameState.camera_view_mode == GameState.CameraViewMode.THIRD_PERSON and not dbtn.disabled,
			"view button wraps to third-person and re-enables distance")
		hbtn.pressed.emit()
		_check(qa, GameState.camera_height_level == 2 and hbtn.text == "高视角", "height button cycles mid -> high")
		dbtn.pressed.emit()
		_check(qa, GameState.camera_distance_level == 2 and dbtn.text == "远", "distance button cycles mid -> far")
		slider.value = 1.5
		_check(qa, is_equal_approx(GameState.camera_sensitivity, 1.5) and panel.sens_readout.text.contains("150%"),
			"sensitivity slider applies 1.5x and updates readout")
		invert.button_pressed = true
		_check(qa, GameState.camera_invert_y and invert.text == "反转 Y 轴", "invert toggle enables Y inversion")
		panel.restore_defaults()
		_check(qa, GameState.camera_view_mode == 0 and GameState.camera_height_level == 1 and GameState.camera_distance_level == 1
			and is_equal_approx(GameState.camera_sensitivity, 1.0) and not GameState.camera_invert_y,
			"panel restore_defaults resets all camera prefs")
		var saved2: ConfigFile = ConfigFile.new()
		_check(qa, saved2.load(GameState.SETTINGS_PATH) == OK
			and int(saved2.get_value(GameState.SETTINGS_SECTION, "camera_view_mode", -1)) == 0
			and is_equal_approx(float(saved2.get_value(GameState.SETTINGS_SECTION, "camera_sensitivity", 0.0)), 1.0),
			"panel restore_defaults persists defaults")
		panel.close_panel()
		_check(qa, not panel.visible and int(closed_sig["n"]) == 1, "close_panel hides and emits closed once")
		panel.open_panel()
		var esc: InputEventKey = InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		panel._input(esc)
		_check(qa, not panel.visible and int(closed_sig["n"]) == 2, "Esc closes camera panel")
	panel.closed.disconnect(closed_cb)
	qa.remove_child(panel)
	_check(qa, not GameState.camera_prefs_changed.is_connected(panel._sync_controls)
		and not qa.get_viewport().size_changed.is_connected(panel._apply_safe_area),
		"camera panel exit disconnects prefs and resize listeners")
	panel.free()
	await qa.get_tree().process_frame

	# 还原内存默认值与原始配置文件字节。
	GameState.reset_camera_prefs()
	if had_cfg:
		var wf: FileAccess = FileAccess.open(GameState.SETTINGS_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(cfg_backup)
			wf.close()
	elif FileAccess.file_exists(GameState.SETTINGS_PATH):
		DirAccess.remove_absolute(cfg_abs)

## 在场景上方同步步进，不加载模型、不推进战斗时钟。复用 ArenaMain 的真实结界查询。
static func run_ai_tactics(qa: Node) -> void:
	var arena: ArenaMain = qa.get("arena") as ArenaMain
	var old_format: GameState.MatchFormat = GameState.match_format
	var scores: Vector3i = Vector3i(GameState.round_wins_p1, GameState.round_wins_p2, GameState.current_round_num)
	var modes: Array[int] = GameState.slot_domain_barriers.duplicate()
	var customs: Array[bool] = [GameState.is_slot_barrier_customized(0), GameState.is_slot_barrier_customized(1)]
	var roster: Array[FighterController] = arena.fighters
	var trapped: Dictionary = arena._domain_trapped_ids
	var old_state: String = arena.match_state
	var old_radius: float = arena.arena_builder.arena_radius
	var field: DomainOverlay = arena.domain_overlay
	var original: Dictionary = {}
	for key: String in ["owner_fighter", "is_active", "clash_active", "global_position", "active_radius", "is_closed_barrier"]:
		original[key] = field.get(key)

	var fixture: Node3D = Node3D.new()
	arena.add_child(fixture)
	fixture.global_position = Vector3.UP * 60.0
	arena.match_state = "fighting"
	arena.arena_builder.arena_radius = GameState.ARENA_RADIUS
	arena.fighters = []
	arena._domain_trapped_ids = {}
	field.is_active = false
	field.clash_active = false
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.set_slot_domain_barrier(0, GameState.DomainBarrierMode.CLOSED)
	GameState.set_slot_domain_barrier(1, GameState.DomainBarrierMode.OPEN)
	for slot: int in range(4):
		var actor: FighterController = FighterController.new()
		fixture.add_child(actor)
		actor.set_physics_process(false)
		actor.fighter_slot = slot
		actor.team_id = slot % 2
		actor.is_ai = true
		actor.is_local_player = false
		actor.arena_ref = arena
		actor.char_id = GameState.DEFAULT_SLOT_CHARS[slot]
		actor.char_info = GameState.get_char(actor.char_id)
		actor.max_hp = float(actor.char_info["max_hp"])
		actor.hp = actor.max_hp
		actor.move_speed = float(actor.char_info["move_speed"])
		arena.fighters.append(actor)
	var first: FighterAI = FighterAI.new()
	var second: FighterAI = FighterAI.new()
	fixture.add_child(first)
	fixture.add_child(second)
	first.setup(arena.fighters[0], 2)
	second.setup(arena.fighters[1], FighterAI.DIFF_MASTER)
	first.set_physics_process(false)
	second.set_physics_process(false)
	CombatQaDomainChecks.run_ai_mixed_domains(qa, first, second, field)
	_ai_team_peel(qa, arena, first)
	_ai_ffa_pressure(qa, arena, first, fixture)
	_ai_reactions(qa, first)

	for key: String in original:
		field.set(key, original[key])
	arena._domain_trapped_ids = trapped
	arena.fighters = roster
	arena.arena_builder.arena_radius = old_radius
	arena.match_state = old_state
	for slot: int in range(2):
		GameState.set_slot_domain_barrier(slot, modes[slot], customs[slot])
	GameState.match_format = old_format
	GameState.round_wins_p1 = scores.x
	GameState.round_wins_p2 = scores.y
	GameState.current_round_num = scores.z
	var actor_id: int = first.fighter.get_instance_id()
	fixture.free()
	_check(qa, not is_instance_valid(first) and not is_instance_valid(second) and not is_instance_id_valid(actor_id),
			"AI fixture frees both brains and their fighters synchronously")

static func _ai_team_peel(qa: Node, arena: ArenaMain, brain: FighterAI) -> void:
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	var me: FighterController = brain.fighter
	var near: FighterController = arena.fighters[1]
	var ally: FighterController = arena.fighters[2]
	var attacker: FighterController = arena.fighters[3]
	me.position = Vector3.ZERO
	near.position = Vector3.RIGHT * 4.5
	ally.position = Vector3.LEFT * 7.0
	attacker.position = Vector3.LEFT * 9.0
	me.opponent = ally
	ally.hp = ally.max_hp * 0.18
	_check(qa, not brain._valid_enemy(ally) and brain._pick_best_enemy() == near, "AI 2v2 rejects wounded ally as target")
	me.opponent = near
	attacker.opponent = ally
	attacker.state_name = "attack"
	attacker.combo_count = 3
	attacker.combo_decay = 0.6
	ally.hitstun_timer = 0.3
	_check(qa, brain._pick_best_enemy() == attacker and brain._peeling, "AI 2v2 peels combo despite closer locked enemy")
	brain._op = attacker
	brain._update_geometry()
	ally.position = me.position
	var split: Vector3 = brain._spread_from_ally(brain._dir)
	_check(qa, split.is_finite() and absf(split.dot(brain._side)) > 0.5, "AI 2v2 overlapping allies take separate lanes")
	near.hp = 0.0
	attacker.is_dead = true
	_check(qa, brain._pick_best_enemy() == null and not brain._peeling, "AI 2v2 never falls back to only living ally")
	near.hp = near.max_hp
	attacker.is_dead = false
	attacker.opponent = null
	attacker.state_name = "idle"
	attacker.combo_count = 0
	attacker.combo_decay = 0.0
	ally.hitstun_timer = 0.0

static func _ai_ffa_pressure(qa: Node, arena: ArenaMain, brain: FighterAI, fixture: Node3D) -> void:
	GameState.match_format = GameState.MatchFormat.FFA_4P
	var me: FighterController = brain.fighter
	var near: FighterController = arena.fighters[1]
	var weak: FighterController = arena.fighters[2]
	var flank: FighterController = arena.fighters[3]
	weak.position = Vector3.RIGHT * 8.0
	weak.hp = weak.max_hp * 0.08
	flank.position = Vector3.LEFT * 11.0
	_check(qa, brain._pick_best_enemy() == weak and brain._breakaway.is_zero_approx(),
			"AI FFA prioritizes reachable low HP even with equal team IDs")
	near.opponent = me
	near.state_name = "attack"
	flank.position = Vector3.LEFT * 4.5
	flank.opponent = me
	brain.combo_left = 2
	_check(qa, brain._pick_best_enemy() == near and brain.combo_left == 0, "AI FFA prioritizes close attacker while surrounded")
	brain._op = near
	brain._update_geometry()
	brain._apply_movement(STEP, false)
	_check(qa, brain._breakaway.is_finite() and absf(brain._breakaway.z) > 0.9 and me.velocity.is_finite() \
			and absf(me.velocity.z) > 0.1, "AI symmetric pincer produces finite sideways movement")
	near.state_name = "idle"
	near.opponent = null
	flank.opponent = null
	flank.position = Vector3.LEFT * 11.0
	weak.hp = NAN
	_check(qa, brain._pick_best_enemy() == near and brain._breakaway.is_zero_approx(), "AI ignores invalid HP and clears retreat")
	weak.hp = weak.max_hp
	me.hp = me.max_hp * 0.3
	me.mp = 10.0
	var taken: StageProps.EnergyPickup = StageProps.EnergyPickup.new()
	var safe: StageProps.EnergyPickup = StageProps.EnergyPickup.new()
	fixture.add_child(taken)
	fixture.add_child(safe)
	taken.kind = "hp"
	safe.kind = "mp"
	taken.position = Vector3.RIGHT * 5.0
	safe.position = Vector3.LEFT * 4.0
	taken.add_to_group("pickup")
	safe.add_to_group("pickup")
	brain._pickup_scan_at = 0.0
	_check(qa, brain._find_needed_pickup() == safe, "AI FFA avoids losing the race to a guarded HP shard")
	safe.hide()
	_check(qa, brain._find_needed_pickup() == null, "AI drops a collected shard before the next scan")
	me.hp = me.max_hp
	me.mp = me.max_mp
	me.velocity = Vector3.ZERO

static func _ai_reactions(qa: Node, brain: FighterAI) -> void:
	var me: FighterController = brain.fighter
	var foe: FighterController = brain._op
	foe.position = Vector3(2.0, 0.6, 0.0)
	foe.last_hit_kind = CombatFeelConfig.HIT_KIND_LAUNCH
	foe.hitstun_duration = 0.5
	foe.hitstun_timer = 0.32
	foe.velocity = Vector3.UP * 4.0
	brain._update_geometry()
	brain.difficulty = 1
	_check(qa, not FighterAI.AiTactics.try_follow_up(brain), "AI standard skips advanced launch follow-up")
	brain.difficulty = FighterAI.DIFF_MASTER
	_check(qa, FighterAI.AiTactics.launched(foe) and FighterAI.AiTactics.try_follow_up(brain) \
			and brain._continue_combo(STEP) and me.state_name == "attack", "AI air melee follows visible launch stun")
	me.state_name = "jump"
	foe.hitstun_timer = 0.0
	_check(qa, not FighterAI.AiTactics.launched(foe), "AI stale launch tag does not extend the juggle window")
	foe.state_name = "attack"
	foe.attack_step = 4
	foe.attack_duration = foe._attack_duration(4)
	foe.attack_elapsed = 0.21
	foe.attack_hit_done = false
	_check(qa, not brain._try_evade(false) and brain._opp_react_at > brain._clock, "AI cannot dodge on first sight of heavy windup")
	brain._opp_dodge_go = true
	brain._clock = brain._opp_react_at + STEP
	me.air_dashes_left = 0
	_check(qa, not brain._try_evade(false) and me.air_dashes_left == 0, "AI respects exhausted air dash quota")
	me.air_dashes_left = 1
	_check(qa, brain._try_evade(false) and me.state_name == "dodge" and me.air_dashes_left == 0,
			"AI delayed heavy response spends exactly one air dash")
	brain.reset_timers()
	_check(qa, brain._breakaway.is_zero_approx() and not brain._peeling and brain._dodge_jump_after < 0.0 \
			and brain._threat_seen.is_empty(), "AI round reset clears pressure and dodge follow-up state")
