extends Node
## v0.11.2 手机端多指触控、SafeArea、设置持久化与斜切三层延迟残影血条无头回归测试

var checks: int = 0
var failures: int = 0

func _ready() -> void:
	call_deferred("_run")

func _expect(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("[MOBILE_HUD_QA] PASS  ", msg)
	else:
		failures += 1
		push_error("[MOBILE_HUD_QA] FAIL  " + msg)
		print("[MOBILE_HUD_QA] FAIL  ", msg)

func _run() -> void:
	await get_tree().process_frame

	# 1. GameState 触控模式枚举与信号
	var orig_mode: int = int(GameState.touch_control_mode)
	var mode_events: Array = []
	var cb := func(active: bool): mode_events.append(active)
	if GameState.has_signal("touch_mode_changed"):
		GameState.touch_mode_changed.connect(cb)
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	_expect(GameState.is_touch_controls_active() == true, "GameState ALWAYS_ON 激活触控")
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_OFF)
	_expect(GameState.is_touch_controls_active() == false, "GameState ALWAYS_OFF 关闭触控")
	_expect(mode_events.size() >= 2 and mode_events[0] == true and mode_events[1] == false, "GameState touch_mode_changed 信号按序触发")
	if GameState.has_signal("touch_mode_changed") and GameState.touch_mode_changed.is_connected(cb):
		GameState.touch_mode_changed.disconnect(cb)

	# 2. SettingsPanel 触控按钮循环与恢复默认（备份并还原 user://settings.cfg 不污染本机配置）
	var cfg_abs := ProjectSettings.globalize_path(SettingsPanel.SAVE_PATH)
	var had_cfg := FileAccess.file_exists(SettingsPanel.SAVE_PATH)
	var cfg_backup := FileAccess.get_file_as_bytes(SettingsPanel.SAVE_PATH) if had_cfg else PackedByteArray()
	var sp := SettingsPanel.new()
	add_child(sp)
	await get_tree().process_frame
	var tbtn := sp.find_child("TouchModeButton", true, false) as Button
	_expect(tbtn != null, "SettingsPanel 包含 TouchModeButton")
	if tbtn != null:
		GameState.set_touch_control_mode(GameState.TouchControlMode.AUTO)
		sp.open_panel()
		tbtn.pressed.emit()
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.ALWAYS_ON), "SettingsPanel 点击循环 AUTO -> ALWAYS_ON")
		tbtn.pressed.emit()
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.ALWAYS_OFF), "SettingsPanel 点击循环 ALWAYS_ON -> ALWAYS_OFF")
		sp.restore_defaults()
		_expect(int(GameState.touch_control_mode) == int(GameState.TouchControlMode.AUTO), "SettingsPanel restore_defaults 复位为 AUTO")
		sp.close_panel()
	sp.queue_free()
	await get_tree().process_frame
	if had_cfg:
		var wf := FileAccess.open(SettingsPanel.SAVE_PATH, FileAccess.WRITE)
		if wf != null:
			wf.store_buffer(cfg_backup)
			wf.close()
	elif FileAccess.file_exists(SettingsPanel.SAVE_PATH):
		DirAccess.remove_absolute(cfg_abs)

	# 3. MobileTouchControls 严格多指隔离并发测试（手指0拖摇杆 + 手指1按闪避 + 手指2右半屏滑视角）
	var mtc := MobileTouchControls.new()
	mtc.size = Vector2(1280, 720)
	add_child(mtc)
	await get_tree().process_frame
	mtc.set_controls_active(true)
	mtc.set_skill_disc_rects({
		"attack": Rect2(Vector2(1110, 560), Vector2(96, 96)),
		"skill_q": Rect2(Vector2(1000, 600), Vector2(68, 68)),
	})
	var moves: Array[Vector2] = []
	var acts: Array[String] = []
	var drags: Array[Vector2] = []
	mtc.move_vector_changed.connect(func(v: Vector2): moves.append(v))
	mtc.action_triggered.connect(func(a: String): acts.append(a))
	mtc.camera_dragged.connect(func(d: Vector2): drags.append(d))

	var sc := mtc.get_stick_center()
	var t0_down := InputEventScreenTouch.new()
	t0_down.index = 0; t0_down.pressed = true; t0_down.position = sc + Vector2(52, -18)
	mtc._input(t0_down)
	_expect(mtc.get_stick_vector().length() > 0.5 and mtc.get_stick_vector().x > 0.4, "多指测试：手指0推摇杆输出有效模拟方向")

	var t1_down := InputEventScreenTouch.new()
	t1_down.index = 1; t1_down.pressed = true; t1_down.position = Vector2(1158, 608)
	mtc._input(t1_down)
	_expect(acts.has("attack"), "多指测试：按住摇杆同时手指1点普攻成功触发")

	var t2_down := InputEventScreenTouch.new()
	t2_down.index = 2; t2_down.pressed = true; t2_down.position = Vector2(820, 320)
	mtc._input(t2_down)
	var t2_drag := InputEventScreenDrag.new()
	t2_drag.index = 2; t2_drag.position = Vector2(860, 305); t2_drag.relative = Vector2(40, -15)
	mtc._input(t2_drag)
	_expect(drags.size() >= 1 and drags[0].x > 30.0, "多指测试：手指2右半屏滑动触发视角增量且不打断摇杆")
	_expect(mtc.get_stick_vector().length() > 0.5, "多指测试：并发滑动后摇杆仍保持活跃")

	mtc.reset_touches()
	_expect(mtc.get_stick_vector() == Vector2.ZERO, "MobileTouchControls.reset_touches 清空全部活跃手指并归零摇杆")
	mtc.queue_free()
	await get_tree().process_frame

	# 4. 真实 Arena 场景联调：血条斜切残影 + 触控模式 HUD 自适应 + 虚拟摇杆真实驱人移动与出招
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = "star_temple"
	GameState.local_char_id = "whale"
	GameState.remote_char_id = "chatgpt"
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)

	var ps := load("res://scenes/Arena.tscn") as PackedScene
	var arena := ps.instantiate() as ArenaMain
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	await get_tree().process_frame
	arena.match_state = "fighting"
	arena.p1.set_physics_process(true)
	arena.p2.set_physics_process(true)

	_expect(arena.hud != null and arena.hud.p1_hp is ProgressBar and arena.hud.p2_hp is ProgressBar, "HUD p1_hp / p2_hp 保持 ProgressBar 类型兼容")
	_expect(arena.hud.get("touch_controls") != null and arena.hud.touch_controls.visible, "ALWAYS_ON 下 HUD 自动显示 MobileTouchControls")
	if arena.hud.get("_hint_bg") != null:
		_expect(not arena.hud._hint_bg.visible, "触控模式激活时自动隐藏 PC 底部键盘提示条")

	# 验证掉血触发延迟残影
	var hp_before := arena.p2.hp
	arena.p2.hp = maxf(10.0, hp_before - 320.0)
	arena.p2.hp_changed.emit(arena.p2.hp, arena.p2.max_hp)
	for _i in range(4):
		await get_tree().process_frame
	_expect(arena.hud.p2_hp.value < hp_before - 250.0, "主血条即时扣减至新血量")
	var ghost_val: float = float(arena.hud.p2_hp.get("ghost_value")) if arena.hud.p2_hp.get("ghost_value") != null else arena.hud.p2_ghost_val
	_expect(ghost_val > arena.p2.hp + 100.0, "受击瞬间残影血条悬停于旧血量上方形成清晰掉血残影")

	# 验证虚拟摇杆驱动真实位移 & 动作脉冲
	var start_pos := arena.p1.global_position
	arena.hud.touch_move_changed.emit(Vector2(1.0, 0.0))
	for _i in range(12):
		await get_tree().physics_frame
	var moved_dist := arena.p1.global_position.distance_to(start_pos)
	_expect(moved_dist > 0.45, "虚拟摇杆矢量经 ArenaMain 真实驱动角色移动 (dist=%.2fm)" % moved_dist)
	arena.hud.touch_move_changed.emit(Vector2.ZERO)

	var lock_before := arena.p1.lock_on
	arena.hud.touch_action_triggered.emit("lock_toggle")
	_expect(arena.p1.lock_on != lock_before, "触控锁敌按钮切换角色锁敌状态")

	arena.hud.touch_action_triggered.emit("attack")
	for _i in range(4):
		await get_tree().physics_frame
	_expect(arena.p1.state_name == "attack" or arena.p1.attack_step >= 1, "触控普攻脉冲真实触发角色普攻状态")

	# 恢复原始模式
	arena.queue_free()
	await get_tree().process_frame
	GameState.set_touch_control_mode(orig_mode)

	print("MOBILE_HUD_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
