extends RefCounted
## MobileAndHudQA 触控子模块：多指隔离、中断复位、透明度/缩放/浮动摇杆、宽屏安全区与 Arena 触控输入校验

static func _expect(qa: Node, cond: bool, msg: String) -> void:
	qa.call("_expect", cond, msg)

static func _touch(tc: MobileTouchControls, finger: int, pos: Vector2, pressed: bool = true) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = tc.get_global_transform_with_canvas() * pos
	event.pressed = pressed
	tc._input(event)

static func _drag(tc: MobileTouchControls, finger: int, pos: Vector2, delta: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = finger
	event.position = tc.get_global_transform_with_canvas() * (pos + delta)
	event.relative = delta
	tc._input(event)

static func _touch_circles_clear(tc: MobileTouchControls, safe: Rect2) -> bool:
	if tc._aux_buttons.size() != 4 or tc._skill_hit_circles.size() != 5:
		return false
	var centers: Array[Vector2] = [tc.get_stick_center()]
	var radii: Array[float] = [tc._stick_hit_radius()]
	for btn: Dictionary in tc._aux_buttons:
		if tc._hit_test_action(btn.center) != btn.action:
			return false
		centers.append(btn.center)
		radii.append(btn.radius + MobileTouchControls.AUX_HIT_PADDING)
	for key: String in tc._skill_hit_circles:
		var disc: Dictionary = tc._skill_hit_circles[key]
		if tc._hit_test_action(disc.center) != key:
			return false
		centers.append(disc.center)
		radii.append(disc.radius)
	for i: int in range(centers.size()):
		var pad: Vector2 = Vector2.ONE * radii[i]
		if not centers[i].is_finite() or not is_finite(radii[i]) or radii[i] <= 0.0 \
				or not safe.encloses(Rect2(centers[i] - pad, pad * 2.0)):
			return false
		for j: int in range(i):
			if centers[i].distance_to(centers[j]) <= radii[i] + radii[j]:
				return false
	return true

static func check_wide_touch_layout(qa: Node, hud: HUD) -> void:
	var tc: MobileTouchControls = hud.touch_controls
	var old_scale: int = GameState.touch_scale_level
	var old_floating: bool = GameState.touch_floating_stick
	var old_cycle: bool = tc._show_cycle_target
	tc.set_target_switch_visible(true)
	var safe: Rect2 = hud._safe_root.get_rect()
	var screen := Rect2(Vector2.ZERO, Vector2(1600, 720))
	var scale_factors: Array[float] = [0.85, 1.0, 1.15]
	for level: int in range(3):
		GameState.set_touch_prefs(GameState.touch_opacity_level, false, level)
		_expect(qa, tc.size.is_equal_approx(screen.size) and screen.encloses(safe)
				and is_equal_approx(tc._touch_scale, scale_factors[level]) and _touch_circles_clear(tc, safe),
				"1600×720 缩放档 %d 摇杆、4 个副按钮、5 个 HUD 技能盘热区均在安全区内，45 对圆无交叠" % level)
	tc.set_target_switch_visible(old_cycle)
	GameState.set_touch_prefs(GameState.touch_opacity_level, old_floating, old_scale)

## v0.15.6 回归：MobileTouchControls 跳/空闪豆点与「空闪」滞空切换。
static func _check_movement_state_dots(qa: Node, tc: MobileTouchControls) -> void:
	tc.set_movement_state(1, 0, true, false, true)
	var air_ok: bool = tc._jumps == 1 and tc._dashes == 0 and tc._can_jump and not tc._can_dodge and tc._airborne
	tc.set_movement_state(2, 1, true, true, false)
	var ground_ok: bool = tc._jumps == 2 and tc._dashes == 1 and tc._can_jump and tc._can_dodge and not tc._airborne
	tc.set_movement_state(0, 0, false, false, false)
	var exhausted_ok: bool = tc._jumps == 0 and tc._dashes == 0 and not tc._can_jump and not tc._can_dodge and not tc._airborne
	tc.set_movement_state(2, 1, true, true, false)
	_expect(qa, air_ok and ground_ok and exhausted_ok,
		"MobileTouchControls 跳/空闪豆点、跳闪灰置与滞空「空闪」状态实时切换")

## v0.15.6 回归：右半屏镜头拖拽死区一次扣除与速度增益有界。
static func _check_camera_deadzone(qa: Node, tc: MobileTouchControls) -> void:
	var drags: Array[Vector2] = []
	var on_drag := func(d: Vector2) -> void: drags.append(d)
	tc.camera_dragged.connect(on_drag)
	var gain_ok: bool = is_equal_approx(MobileTouchControls.look_gain(0.0), 0.72) \
			and is_equal_approx(MobileTouchControls.look_gain(1400.0), 1.08)
	var gain_prev: float = -1.0
	for s: float in [0.0, 80.0, 200.0, 500.0, 1150.0, 1400.0]:
		var g: float = MobileTouchControls.look_gain(s)
		if g < gain_prev - 0.001:
			gain_ok = false
		gain_prev = g
	var right := Vector2(tc.size.x * 0.72, tc.size.y * 0.42)
	var down := InputEventScreenTouch.new()
	down.index = 30
	down.pressed = true
	down.position = tc.get_global_transform_with_canvas() * right
	tc._input(down)
	var sub_slop := InputEventScreenDrag.new()
	sub_slop.index = 30
	sub_slop.position = down.position + Vector2(3.0, 0.0)
	sub_slop.relative = Vector2(3.0, 0.0)
	tc._input(sub_slop)
	var no_emit_inside: bool = drags.is_empty() and not tc._cam_committed \
			and tc._cam_drag_dist <= MobileTouchControls.LOOK_DEADZONE + 0.01
	var cross := InputEventScreenDrag.new()
	cross.index = 30
	cross.position = down.position + Vector2(8.0, 0.0)
	cross.relative = Vector2(5.0, 0.0)
	tc._input(cross)
	var emitted_after: bool = drags.size() == 1 and tc._cam_committed \
			and tc._cam_drag_dist > MobileTouchControls.LOOK_DEADZONE
	var bounded: bool = emitted_after and drags[0].x >= 3.0 * 0.72 - 0.01 and drags[0].x <= 3.0 * 1.08 + 0.01
	var up := InputEventScreenTouch.new()
	up.index = 30
	up.pressed = false
	up.position = cross.position
	tc._input(up)
	var cleared: bool = tc._cam_finger == -1 and not tc._cam_committed and tc._cam_drag_dist == 0.0
	tc.camera_dragged.disconnect(on_drag)
	tc.reset_touches()
	_expect(qa, gain_ok and no_emit_inside and bounded and cleared,
		"右半屏镜头拖拽死区一次扣除、[0.72,1.08] 有界速度增益，抬手复位")

static func _check_touch_interruptions(qa: Node, tc: MobileTouchControls, moves: Array[Vector2], acts: Array[String], drags: Array[Vector2]) -> void:
	var initial: Vector2 = tc.size
	var haptics: bool = GameState.is_haptics_enabled()
	GameState.apply_haptics_enabled(false)
	var edge := Vector2(2.0, initial.y - 2.0)
	var camera: Vector2 = initial * Vector2(0.68, 0.38)
	var attack := Vector2(1158, 608)
	var skill := Vector2(1034, 634)
	for cause: String in ["resized", "后台暂停", "切换缩放"]:
		GameState.set_touch_prefs(1, true, 1)
		var old_drags: int = drags.size()
		var old_actions: int = acts.size()
		_touch(tc, 3, edge)
		var neutral: bool = tc.get_stick_vector() == Vector2.ZERO
		_drag(tc, 3, edge, Vector2(64, -12))
		# 旧逻辑会把 44%–50% 带内的第二指当成相机，导致真正的视角手指失效。
		_touch(tc, 4, initial * Vector2(0.47, 0.7))
		_touch(tc, 5, camera)
		_touch(tc, 5, camera, false) # 留下首击，验证中断同时清除双击回正的时间窗
		_touch(tc, 5, camera)
		_touch(tc, 6, attack)
		var releases_ok: bool = true
		for _tap: int in range(12):
			_touch(tc, 7, skill)
			_touch(tc, 7, Vector2(-1, -1), false)
			releases_ok = releases_ok and not tc._button_fingers.has(7) and tc._button_fingers.get(6) == "attack"
		_touch(tc, 7, skill)
		_drag(tc, 5, camera, Vector2(44, -6))
		GameState.set_touch_prefs(2, true, 1) # 只改透明度不能断触
		var armed: bool = neutral and releases_ok and tc._stick_finger == 3 and tc.get_stick_vector().length() > 0.5 \
				and tc._cam_finger == 5 and drags.size() == old_drags + 1 and acts.size() == old_actions + 14 \
				and tc._button_fingers.get(6) == "attack" and tc._button_fingers.get(7) == "skill_q"
		var old_moves: int = moves.size()
		match cause:
			"resized":
				tc.size = initial + Vector2(36, 8)
			"后台暂停":
				tc.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
				_touch(tc, 8, attack)
				tc.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
			"切换缩放":
				GameState.set_touch_prefs(2, true, 2)
		var cleared: bool = tc._stick_finger == -1 and tc._cam_finger == -1 and tc._button_fingers.is_empty() \
				and tc._action_pulses.is_empty() and tc._last_cam_tap_ms == 0 and tc._cam_drag_dist == 0.0 \
				and tc._get_active_stick_center() == tc.get_stick_center() and tc.get_stick_vector() == Vector2.ZERO
		for id: int in range(3, 8):
			_drag(tc, id, camera, Vector2(60, 0))
			_touch(tc, id, Vector2(-1, -1), false)
		_expect(qa, armed and cleared and moves.size() == old_moves + 1 and moves.back() == Vector2.ZERO
				and acts.size() == old_actions + 14 and drags.size() == old_drags + 1
				and tc.get_stick_vector() == Vector2.ZERO, cause + "中断浮动摇杆、多指连点与视角，仅归零一次，迟到拖动和松手无效")
		tc.size = initial
		tc.reset_touches()
	GameState.apply_haptics_enabled(haptics)

## 3. MobileTouchControls 严格多指隔离并发、透明度/缩放/浮动摇杆与死区回归
static func run_touch_controls_suite(qa: Node, orig_opacity: int, orig_floating: bool, orig_scale: int) -> void:
	var mtc := MobileTouchControls.new()
	mtc.size = Vector2(1280, 720)
	qa.add_child(mtc)
	await qa.get_tree().process_frame
	mtc.set_controls_active(true)
	mtc.set_skill_disc_rects({
		"attack": Rect2(Vector2(1110, 560), Vector2(96, 96)),
		"skill_q": Rect2(Vector2(1000, 600), Vector2(68, 68)),
	})
	var moves: Array[Vector2] = []
	var acts: Array[String] = []
	var drags: Array[Vector2] = []
	mtc.move_vector_changed.connect(func(v: Vector2) -> void: moves.append(v))
	mtc.action_triggered.connect(func(a: String) -> void: acts.append(a))
	mtc.camera_dragged.connect(func(d: Vector2) -> void: drags.append(d))

	var sc: Vector2 = mtc.get_stick_center()
	var t0_down := InputEventScreenTouch.new()
	t0_down.index = 0
	t0_down.pressed = true
	t0_down.position = sc + Vector2(52, -18)
	mtc._input(t0_down)
	_expect(qa, mtc.get_stick_vector().length() > 0.5 and mtc.get_stick_vector().x > 0.4, "多指测试：手指0推摇杆输出有效模拟方向")

	var t1_down := InputEventScreenTouch.new()
	t1_down.index = 1
	t1_down.pressed = true
	t1_down.position = Vector2(1158, 608)
	mtc._input(t1_down)
	_expect(qa, acts.has("attack"), "多指测试：按住摇杆同时手指1点普攻成功触发")

	var t2_down := InputEventScreenTouch.new()
	t2_down.index = 2
	t2_down.pressed = true
	t2_down.position = Vector2(820, 320)
	mtc._input(t2_down)
	var t2_drag := InputEventScreenDrag.new()
	t2_drag.index = 2
	t2_drag.position = Vector2(860, 305)
	t2_drag.relative = Vector2(40, -15)
	mtc._input(t2_drag)
	_expect(qa, drags.size() >= 1 and drags[0].x > 30.0, "多指测试：手指2右半屏滑动触发视角增量且不打断摇杆")
	_expect(qa, mtc.get_stick_vector().length() > 0.5, "多指测试：并发滑动后摇杆仍保持活跃")

	mtc.reset_touches()
	_expect(qa, mtc.get_stick_vector() == Vector2.ZERO, "MobileTouchControls.reset_touches 清空全部活跃手指并归零摇杆")
	var initial_size: Vector2 = mtc.size
	for cause: String in ["隐藏", "缩放", "取消"]:
		mtc._input(t0_down)
		mtc._input(t1_down)
		_expect(qa, mtc.get_stick_vector() != Vector2.ZERO and mtc._button_fingers.get(1) == "attack", cause + "前摇杆和普攻同时按住")
		var move_count: int = moves.size()
		var action_count: int = acts.size()
		match cause:
			"隐藏":
				mtc.hide()
			"缩放":
				mtc.size = initial_size + Vector2(16, 8)
			"取消":
				for down: InputEventScreenTouch in [t0_down, t1_down]:
					var cancel: InputEventScreenTouch = down.duplicate() as InputEventScreenTouch
					cancel.canceled = true
					mtc._input(cancel)
		_expect(qa, mtc._stick_finger == -1 and mtc._button_fingers.is_empty()
			and mtc.get_stick_vector() == Vector2.ZERO and moves.size() == move_count + 1
			and moves.back() == Vector2.ZERO, cause + "释放按住状态并仅发送一次归零")
		mtc.show()
		mtc.size = initial_size
		var stale := InputEventScreenDrag.new()
		stale.index = 0
		stale.position = t0_down.position
		mtc._input(stale)
		mtc._process(0.5)
		_expect(qa, moves.size() == move_count + 1 and acts.size() == action_count
			and mtc.get_stick_vector() == Vector2.ZERO, cause + "后残留拖动不产生幽灵输入")
		mtc.reset_touches()

	var t2_up := InputEventScreenTouch.new()
	t2_up.index = 2
	t2_up.pressed = false
	t2_up.position = t2_down.position
	mtc._input(t2_down)
	mtc._input(t2_up)
	mtc._input(t2_down)
	mtc._input(t2_drag)
	t2_up.position = t2_drag.position
	mtc._input(t2_up)
	var cam_drag_ok: bool = not acts.has("camera_recenter")
	mtc.reset_touches()
	t2_up.position = t2_down.position
	mtc._input(t2_down)
	mtc._input(t2_up)
	var single_ok: bool = not acts.has("camera_recenter")
	mtc._input(t2_down)
	mtc._input(t2_up)
	_expect(qa, cam_drag_ok and single_ok and acts.count("camera_recenter") == 1,
		"右侧空白区单击或点按后拖动超过 30px 不回正，快速双击仅回正一次")

	# 3.0b 跳跃 / 闪避副按键交替触发：闪避按住时另一指立即点跳跃双触发，同指快速交替不互锁（v0.11.6）
	var jump_btn: Dictionary = {}
	var dodge_btn: Dictionary = {}
	for btn: Dictionary in mtc._aux_buttons:
		if str(btn["action"]) == "jump":
			jump_btn = btn
		elif str(btn["action"]) == "dodge":
			dodge_btn = btn
	var alt_ok: bool = not jump_btn.is_empty() and not dodge_btn.is_empty()
	if alt_ok:
		var acts_before: int = acts.size()
		_touch(mtc, 8, dodge_btn["center"])
		_touch(mtc, 9, jump_btn["center"])
		var both_held: bool = mtc._button_fingers.get(8) == "dodge" and mtc._button_fingers.get(9) == "jump"
		_touch(mtc, 8, dodge_btn["center"], false)
		_touch(mtc, 9, jump_btn["center"], false)
		for tap_action: String in ["jump", "dodge", "jump"]:
			var center: Vector2 = jump_btn["center"] if tap_action == "jump" else dodge_btn["center"]
			_touch(mtc, 8, center)
			_touch(mtc, 8, center, false)
		alt_ok = both_held and mtc._button_fingers.is_empty() and mtc._stick_finger == -1 \
				and acts.size() == acts_before + 5 \
				and acts.slice(acts_before) == ["dodge", "jump", "jump", "dodge", "jump"]
	_expect(qa, alt_ok, "跳跃/闪避副按键：闪避按住时另一指跳跃双触发，同指跳闪跳交替按序透传且无互锁残留")
	mtc.reset_touches()

	# 3.1 触控透明度 3 档与浮动摇杆落盘/归零/回位（v0.11.3）
	var expected_alphas: Array[float] = [1.0, 0.8, 0.58]
	var expected_labels: Array[String] = ["透明 100%", "透明 80%", "透明 58%"]
	var opacity_sync_ok: bool = true
	for lv: int in range(3):
		GameState.set_touch_prefs(lv, false)
		opacity_sync_ok = opacity_sync_ok and int(GameState.touch_opacity_level) == lv and is_equal_approx(mtc.modulate.a, expected_alphas[lv]) and is_equal_approx(mtc.modulate.a, float(GameState.get_touch_opacity_alpha())) and GameState.get_touch_opacity_label() == expected_labels[lv]
	_expect(qa, opacity_sync_ok, "触控透明度 3 档（100%/80%/58%）同步 MobileTouchControls.modulate.a 与档位标签")

	GameState.set_touch_prefs(2, true)
	await qa.get_tree().process_frame
	var mw: float = mtc.size.x
	var mh: float = mtc.size.y
	var land_local := Vector2(mw * 0.30, mh * 0.66)
	var home_center: Vector2 = mtc.get_stick_center()
	var canvas_xf: Transform2D = mtc.get_global_transform_with_canvas()
	var f_land := InputEventScreenTouch.new()
	f_land.index = 7
	f_land.pressed = true
	f_land.position = canvas_xf * land_local
	mtc._input(f_land)
	var active_center: Vector2 = mtc._get_active_stick_center()
	_expect(qa, is_equal_approx(mtc.modulate.a, 0.58) and bool(GameState.touch_floating_stick) and bool(mtc._floating_stick_enabled) and mtc._stick_finger == 7 and active_center.distance_to(land_local) < 0.5 and active_center.distance_to(home_center) > MobileTouchControls.STICK_HIT_RADIUS, "set_touch_prefs(2, true) 同步 alpha=0.58，浮动摇杆在左下半屏非固定区任意点落盘")

	var drag_local: Vector2 = land_local + Vector2(56.0, -20.0)
	var f_drag := InputEventScreenDrag.new()
	f_drag.index = 7
	f_drag.position = canvas_xf * drag_local
	f_drag.relative = Vector2(56.0, -20.0)
	mtc._input(f_drag)
	var drag_vec: Vector2 = mtc.get_stick_vector()
	var drag_ok: bool = drag_vec.length() > 0.5 and drag_vec.x > 0.4
	var f_up := InputEventScreenTouch.new()
	f_up.index = 7
	f_up.pressed = false
	f_up.position = canvas_xf * drag_local
	mtc._input(f_up)
	var zero_up: bool = mtc.get_stick_vector() == Vector2.ZERO and mtc._stick_finger == -1 and moves.size() > 0 and moves[moves.size() - 1] == Vector2.ZERO
	for _i: int in range(30):
		mtc._process(0.05)
	var returned_home: bool = mtc._get_active_stick_center().distance_to(mtc.get_stick_center()) < 0.05
	var scale_factors: Array[float] = [0.85, 1.0, 1.15]
	var scale_sync_ok: bool = true
	for slv: int in range(3):
		GameState.set_touch_prefs(orig_opacity, false, slv)
		scale_sync_ok = scale_sync_ok and is_equal_approx(mtc._touch_scale, scale_factors[slv]) and is_equal_approx(mtc._stick_radius(), MobileTouchControls.STICK_RADIUS * scale_factors[slv])
	_expect(qa, scale_sync_ok, "触控缩放 3 档（85%/100%/115%）实时同步摇杆与副按键尺寸")
	_check_touch_interruptions(qa, mtc, moves, acts, drags)
	GameState.set_touch_prefs(orig_opacity, orig_floating, orig_scale)
	var prefs_restored: bool = int(GameState.touch_opacity_level) == orig_opacity and bool(GameState.touch_floating_stick) == orig_floating and int(GameState.touch_scale_level) == orig_scale and bool(mtc._floating_stick_enabled) == orig_floating and is_equal_approx(mtc.modulate.a, float(GameState.get_touch_opacity_alpha()))
	_expect(qa, drag_ok and zero_up and returned_home and prefs_restored, "浮动摇杆拖动输出有效方向、抬手立即归零并回位固定底盘，测后偏好复位")
	_check_movement_state_dots(qa, mtc)
	_check_camera_deadzone(qa, mtc)
	mtc.queue_free()
	await qa.get_tree().process_frame

## 验证虚拟摇杆驱动真实位移、镜头回正、锁敌、弹窗屏蔽与普攻脉冲
static func run_arena_touch_input_checks(qa: Node, arena: ArenaMain) -> void:
	var start_pos: Vector3 = arena.p1.global_position
	arena.hud.touch_move_changed.emit(Vector2(1.0, 0.0))
	for _i: int in range(12):
		await qa.get_tree().physics_frame
	var moved_dist: float = arena.p1.global_position.distance_to(start_pos)
	_expect(qa, moved_dist > 0.45, "虚拟摇杆矢量经 ArenaMain 真实驱动角色移动 (dist=%.2fm)" % moved_dist)
	arena.hud.touch_move_changed.emit(Vector2.ZERO)

	arena.cam_user_yaw = 0.65
	arena.cam_user_pitch = -0.35
	arena.hud.touch_action_triggered.emit("camera_recenter")
	_expect(qa, is_zero_approx(arena.cam_user_yaw) and is_zero_approx(arena.cam_user_pitch),
		"HUD 触控回正同时清零镜头水平和俯仰偏移")

	var lock_before: bool = arena.p1.lock_on
	arena.hud.touch_action_triggered.emit("lock_toggle")
	_expect(qa, arena.p1.lock_on != lock_before, "触控锁敌按钮切换角色锁敌状态")

	# 弹窗打开（设置面板 / 键位面板）时自动重置并隐藏触控层，关闭后立即恢复
	arena.hud.set_modal_blocked(true)
	await qa.get_tree().process_frame
	var blocked_settings: bool = not arena.hud.touch_controls.controls_active and not arena.hud.touch_controls.visible
	arena.hud.set_modal_blocked(false)
	await qa.get_tree().process_frame
	_expect(qa, blocked_settings and arena.hud.touch_controls.controls_active and arena.hud.touch_controls.visible,
		"设置弹窗打开时隐藏并重置触控层，关闭后恢复激活")
	arena.hud.keybind_panel.open_panel()
	await qa.get_tree().process_frame
	var blocked_kb: bool = not arena.hud.touch_controls.controls_active and not arena.hud.touch_controls.visible
	arena.hud.keybind_panel.close_panel()
	await qa.get_tree().process_frame
	_expect(qa, blocked_kb and arena.hud.touch_controls.controls_active and arena.hud.touch_controls.visible,
		"键位弹窗打开时隐藏触控层防拦截，关闭后恢复激活")

	arena.hud.touch_action_triggered.emit("attack")
	for _i: int in range(4):
		await qa.get_tree().physics_frame
	_expect(qa, arena.p1.state_name == "attack" or arena.p1.attack_step >= 1, "触控普攻脉冲真实触发角色普攻状态")

## AirChargeBadge：豆点文案、双分辨率触控布局零重叠、特写/结算跟随隐藏。
static func run_air_charge_badge_checks(qa: Node, arena: ArenaMain) -> void:
	var hud: HUD = arena.hud
	_expect(qa, hud.air_badge != null and hud.air_badge_label != null, "HUD 已创建 AirChargeBadge 与标签")
	if hud.air_badge == null or hud.air_badge_label == null:
		return
	hud.update_air_charges(1, 2, 0, 1)
	_expect(qa, hud.air_badge_label.text == "连跳 ●○  空闪 ○", "update_air_charges(1,2,0,1) 文本为 连跳 ●○  空闪 ○")
	hud.update_air_charges(0, 2, 0, 1)
	var empty_color: Color = hud.air_badge_label.get_theme_color("font_color")
	hud.update_air_charges(2, 2, 1, 1)
	_expect(qa, hud.air_badge_label.text == "连跳 ●●  空闪 ●" and empty_color.is_equal_approx(Color(1.0, 0.82, 0.45)),
		"满配额豆点文本正确，跳数耗尽时标签转警示金色")
	# 1280×720 与 1600×720 触控模式：徽章在视口内，且与锁定徽章/键位钮/雷达/左摇杆热区零重叠。
	var win: Window = qa.get_window()
	var old_size: Vector2i = win.size
	var old_scale_size: Vector2i = win.content_scale_size
	var old_mode: int = int(GameState.touch_control_mode)
	GameState.set_touch_control_mode(GameState.TouchControlMode.ALWAYS_ON)
	for res: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 720)]:
		win.size = res
		win.content_scale_size = res
		await qa.get_tree().process_frame
		await qa.get_tree().process_frame
		var vp: Vector2 = hud.get_viewport().get_visible_rect().size
		var rect: Rect2 = hud.air_badge.get_global_rect()
		var in_view: bool = rect.position.x >= 0.0 and rect.position.y >= 0.0 and rect.end.x <= vp.x and rect.end.y <= vp.y
		var overlap: bool = false
		for other: Control in [hud.lock_badge, hud.keybind_btn, hud._minimap]:
			if other != null and rect.intersects(other.get_global_rect()):
				overlap = true
		var tc: MobileTouchControls = hud.touch_controls
		if tc != null:
			var c: Vector2 = tc.get_stick_center()
			var r: float = MobileTouchControls.STICK_HIT_RADIUS * tc._touch_scale
			if rect.intersects(Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0))):
				overlap = true
		_expect(qa, in_view and not overlap,
			"%dx%d 触控 AirChargeBadge 在视口内且与锁定徽章/键位钮/雷达/左摇杆热区零重叠" % [res.x, res.y])
		if res.x == 1600:
			check_wide_touch_layout(qa, hud)
	win.size = old_size
	win.content_scale_size = old_scale_size
	GameState.set_touch_control_mode(old_mode)
	await qa.get_tree().process_frame
	# 领域特写暗场 / KO 特写期间跟随隐藏，结束后恢复。
	hud.set_cutin_dim(true)
	var dim_hidden: bool = not hud.air_badge.visible
	hud.set_cutin_dim(false)
	var dim_restored: bool = hud.air_badge.visible
	hud.set_cinematic_ko(true)
	var ko_hidden: bool = not hud.air_badge.visible
	hud.set_cinematic_ko(false)
	_expect(qa, dim_hidden and dim_restored and ko_hidden and hud.air_badge.visible,
		"领域特写暗场与 KO 特写期间 AirChargeBadge 跟随隐藏并恢复")
