extends RefCounted
## 触控层几何布局、命中判定、摇杆数学与多指输入路由（无状态静态辅助，不反向加载 MobileTouchControls）。

const STICK_DEADZONE: float = 0.15
const MOUSE_FINGER_ID: int = -99
const TOP_RESERVED: float = 116.0
const AUX_HIT_PADDING: float = 8.0
const LOOK_DEADZONE: float = 5.0

# 以右下锚点同时缩放技能扇面与副按键，保留顶部按钮带和左右手分界。
static func layout_scale_for(area_size: Vector2) -> float:
	return clampf(minf(area_size.x / 736.0, (area_size.y - TOP_RESERVED) / 370.0), 0.1, 1.0)

static func get_touch_area(host: Control) -> Rect2:
	var area: Rect2 = Rect2(Vector2.ZERO, host.size)
	# 技能盘在 HUD 的 SafeAreaRoot 下，触控层与它同级。仅在布局变化时读取内缩。
	var safe: Control = host.get_node_or_null("../SafeAreaRoot") as Control
	if safe != null:
		var clipped: Rect2 = area.intersection(Rect2(safe.position - host.position, safe.size))
		if clipped.has_area():
			return clipped
	return area

static func get_stick_center(touch_area: Rect2, touch_scale: float, layout_scale: float) -> Vector2:
	return Vector2(touch_area.position.x, touch_area.end.y) + Vector2(128.0, -126.0) * touch_scale * layout_scale

static func clamp_dynamic_stick_center(pos: Vector2, touch_area: Rect2, hit_radius: float) -> Vector2:
	var mid: Vector2 = touch_area.get_center()
	var lower: Vector2 = Vector2(touch_area.position.x + hit_radius, maxf(touch_area.position.y + TOP_RESERVED + hit_radius, mid.y))
	var upper: Vector2 = Vector2(mid.x - hit_radius, touch_area.end.y - hit_radius)
	return pos.clamp(lower.min(upper), upper)

static func build_aux_buttons(touch_area: Rect2, touch_scale: float, layout_scale: float, show_cycle_target: bool) -> Array[Dictionary]:
	var buttons: Array[Dictionary] = []
	var w: float = touch_area.end.x
	var h: float = touch_area.end.y
	# 跳闪沿 Q 盘左侧排成一列，中心距约 95px。最大档含热区扩展仍留 10px。
	# 三档只变半径，肌肉记忆与落指中心一致。
	buttons.append({
		"action": "dodge",
		"label": "闪",
		"center": Vector2(w - 322.0, h - 56.0),
		"radius": 30.0 * touch_scale,
		"accent": Color(0.32, 0.92, 0.88),
	})
	buttons.append({
		"action": "jump",
		"label": "跳",
		"center": Vector2(w - 318.0, h - 151.0),
		"radius": 30.0 * touch_scale,
		"accent": Color(0.56, 0.86, 1.0),
	})
	buttons.append({
		"action": "lock_toggle",
		"label": "锁",
		"center": Vector2(w - 261.0, h - 247.0),
		"radius": 25.0 * touch_scale,
		"accent": Color(1.0, 0.84, 0.36),
	})
	if show_cycle_target:
		buttons.append({
			"action": "cycle_target",
			"label": "切",
			"center": Vector2(w - 58.0, h - 318.0),
			"radius": 24.0 * touch_scale,
			"accent": Color(0.76, 0.64, 1.0),
		})
	if layout_scale < 1.0:
		for btn: Dictionary in buttons:
			var center: Vector2 = btn["center"]
			var radius: float = float(btn["radius"])
			btn["center"] = touch_area.end + (center - touch_area.end) * layout_scale
			btn["radius"] = maxf(1.0, (radius + AUX_HIT_PADDING) * layout_scale - AUX_HIT_PADDING)
	return buttons

static func build_skill_hit_circles(rects: Dictionary, touch_area: Rect2, layout_scale: float) -> Dictionary:
	var circles: Dictionary = {}
	for action_key: Variant in rects:
		var r: Variant = rects[action_key]
		if r is Rect2:
			var rect: Rect2 = r as Rect2
			if not rect.is_finite() or not rect.has_area() or not touch_area.encloses(rect):
				continue
			var center: Vector2 = rect.get_center()
			var margin: Vector2 = (center - touch_area.position).min(touch_area.end - center)
			var radius: float = minf(maxf(rect.size.x, rect.size.y) * 0.5 + 10.0 * layout_scale, minf(margin.x, margin.y))
			if radius > 6.0:
				circles[str(action_key)] = {"center": center, "radius": radius}
	return circles

static func hit_test_action(pos: Vector2, aux_buttons: Array[Dictionary], skill_hit_circles: Dictionary) -> String:
	# 1) 优先命中 3+1 副按钮
	for btn: Dictionary in aux_buttons:
		var c: Vector2 = btn["center"]
		var r: float = float(btn["radius"]) + AUX_HIT_PADDING
		if pos.distance_squared_to(c) <= r * r:
			return str(btn["action"])
	# 2) 命中右下 5 个 SkillDisc 圆形热区（按距离圆心最近者胜出，防止边缘重叠误触）
	var best_act: String = ""
	var best_dist_sq: float = INF
	for act_key: Variant in skill_hit_circles:
		var info: Dictionary = skill_hit_circles[act_key]
		var c: Vector2 = info["center"]
		var r: float = float(info["radius"])
		var d2: float = pos.distance_squared_to(c)
		if d2 <= r * r and d2 < best_dist_sq:
			best_dist_sq = d2
			best_act = str(act_key)
	return best_act

static func is_point_blocked_by_panel(host: Control, training_panel: Control, pos: Vector2) -> bool:
	# _input 先于 GUI 分发，训练按钮和统计面板上的落指须交给 Control。
	if not is_instance_valid(training_panel) or not training_panel.is_visible_in_tree():
		return false
	var panel_transform: Transform2D = training_panel.get_global_transform_with_canvas()
	if not panel_transform.is_finite() or is_zero_approx(panel_transform.determinant()):
		return true
	var panel_pos: Vector2 = panel_transform.affine_inverse() * (host.get_global_transform_with_canvas() * pos)
	return Rect2(Vector2.ZERO, training_panel.size).has_point(panel_pos)

static func compute_stick_vector(pos: Vector2, stick_origin: Vector2, stick_radius: float) -> Vector2:
	var offset: Vector2 = pos - stick_origin
	var dist: float = offset.length()
	var norm: float = clampf(dist / maxf(stick_radius, 0.001), 0.0, 1.0)
	if is_finite(dist) and norm > STICK_DEADZONE:
		var scaled: float = (norm - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
		return offset.normalized() * clampf(scaled, 0.0, 1.0)
	return Vector2.ZERO

static func look_gain(speed: float) -> float:
	return lerpf(0.72, 1.08, smoothstep(80.0, 1150.0, speed))

static func trigger_haptic(action: String) -> void:
	if not GameState.is_haptics_enabled():
		return
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		var ms: int = 24 if action in ["skill_f", "skill_e"] else 12
		if action == "camera_recenter":
			ms = 8
		Input.vibrate_handheld(ms)

static func route_input(tc: Variant, event: InputEvent) -> void:
	# 首指生成的模拟鼠标事件不能再占用一个指针。未捕获的移动不需要坐标变换。
	if event.device == InputEvent.DEVICE_ID_EMULATION or not tc._input_enabled():
		return
	var button_fingers: Dictionary = tc._button_fingers
	if event is InputEventMouseMotion:
		if int(tc._stick_finger) != MOUSE_FINGER_ID and not button_fingers.has(MOUSE_FINGER_ID):
			return
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			handle_pointer_up(tc, MOUSE_FINGER_ID, true)
			return
	elif event is InputEventMouseButton:
		var mb_check: InputEventMouseButton = event as InputEventMouseButton
		if mb_check.canceled and mb_check.button_index == MOUSE_BUTTON_NONE:
			if handle_pointer_up(tc, MOUSE_FINGER_ID, true):
				tc.get_viewport().set_input_as_handled()
			return
		if mb_check.button_index != MOUSE_BUTTON_LEFT:
			return
	elif event is InputEventScreenDrag:
		var de_check: InputEventScreenDrag = event as InputEventScreenDrag
		if de_check.index < 0 or (de_check.index != int(tc._stick_finger) and de_check.index != int(tc._cam_finger) and not button_fingers.has(de_check.index)):
			return
	elif event is InputEventScreenTouch:
		var te_check: InputEventScreenTouch = event as InputEventScreenTouch
		if te_check.index < 0:
			if te_check.canceled:
				tc.reset_touches()
			return
	else:
		return

	var canvas: Transform2D = tc.get_global_transform_with_canvas()
	var touch_area: Rect2 = tc._touch_area
	if not touch_area.has_area() or not canvas.is_finite() or is_zero_approx(canvas.determinant()):
		tc.reset_touches()
		return
	var inv: Transform2D = canvas.affine_inverse()
	var handled: bool = false
	if event is InputEventScreenTouch:
		var te: InputEventScreenTouch = event as InputEventScreenTouch
		if te.canceled or not te.pressed:
			var canceled: bool = te.canceled
			if te.index == int(tc._cam_finger) and not canceled:
				# 系统可能合并中间拖动，只在抬手时给出最终坐标。
				var release: Vector2 = inv * te.position
				canceled = not release.is_finite() or not touch_area.has_point(release)
				var cam_last: Vector2 = tc._cam_last_pos
				if not canceled and release != cam_last:
					handle_pointer_drag(tc, te.index, release, release - cam_last)
			handled = handle_pointer_up(tc, te.index, canceled)
		else:
			handled = handle_pointer_down(tc, te.index, inv * te.position)
	elif event is InputEventScreenDrag:
		var de: InputEventScreenDrag = event as InputEventScreenDrag
		if de.index == int(tc._cam_finger):
			handled = handle_pointer_drag(tc, de.index, inv * de.position, inv.basis_xform(de.relative), inv.basis_xform(de.velocity))
		else:
			handled = handle_pointer_drag(tc, de.index, inv * de.position, Vector2.ZERO)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and not mb.canceled:
			handled = handle_pointer_down(tc, MOUSE_FINGER_ID, inv * mb.position, true)
		else:
			handled = handle_pointer_up(tc, MOUSE_FINGER_ID, mb.canceled)
	elif event is InputEventMouseMotion:
		var mm_ev: InputEventMouseMotion = event as InputEventMouseMotion
		handled = handle_pointer_drag(tc, MOUSE_FINGER_ID, inv * mm_ev.position, Vector2.ZERO)
	if handled and tc.is_inside_tree():
		tc.get_viewport().set_input_as_handled()

static func handle_pointer_down(tc: Variant, finger_id: int, pos: Vector2, is_mouse: bool = false) -> bool:
	if finger_id < 0 and finger_id != MOUSE_FINGER_ID:
		return false
	# 系统漏发抬起后复用 ID，仅撤销该指，保留其他手指的输入。
	handle_pointer_up(tc, finger_id, true)
	var touch_area: Rect2 = tc._touch_area
	# 仅限制落指，已捕获手指在屏幕外抬起也须释放。
	if not pos.is_finite() or not touch_area.has_point(pos) or pos.y < touch_area.position.y + TOP_RESERVED:
		return false
	if is_point_blocked_by_panel(tc as Control, tc.training_panel as Control, pos):
		return false
	# 1) 左下虚拟摇杆热区
	var stick_c: Vector2 = tc.get_stick_center()
	var mid: Vector2 = touch_area.get_center()
	var local: Vector2 = pos - touch_area.position
	var hit_radius: float = tc._stick_hit_radius()
	var floating: bool = bool(tc._floating_stick_enabled)
	var in_stick_zone: bool = pos.y >= mid.y if floating else (
		pos.distance_squared_to(stick_c) <= hit_radius * hit_radius or
		(local.x < touch_area.size.x * 0.34 and local.y > touch_area.size.y * 0.56))
	if pos.x < mid.x and int(tc._stick_finger) == -1 and in_stick_zone:
		if bool(tc._returning_stick):
			tc._returning_stick = false
			tc._sync_processing()
		tc._stick_finger = finger_id
		tc._stick_origin = pos if floating else stick_c
		if floating:
			# 贴边时仅内移绘制中心，方向仍以真实落指点为零，防止按下即满推。
			tc._dynamic_stick_center = tc._clamp_dynamic_stick_center(pos)
		tc._update_stick_from_pos(pos, true)
		return true
	# 2) 右下动作与技能圆盘
	var hit_action: String = tc._hit_test_action(pos)
	if hit_action != "":
		tc._last_cam_tap_ms = 0
		tc._last_cam_tap_pos = Vector2.ZERO
		tc._button_fingers[finger_id] = hit_action
		tc._held_counts[hit_action] = int(tc._held_counts.get(hit_action, 0)) + 1
		tc._action_pulses[hit_action] = 1.0
		tc._sync_processing()
		tc._redraw_action(hit_action)
		trigger_haptic(hit_action)
		tc.action_triggered.emit(hit_action)
		return true
	# 3) 左侧第二指不能串到视角。鼠标空白区留给 PC 战斗。
	if not is_mouse and int(tc._cam_finger) == -1 and pos.x >= mid.x:
		tc._cam_finger = finger_id
		tc._cam_down_ms = Time.get_ticks_msec()
		tc._cam_origin = pos
		tc._cam_sample_us = Time.get_ticks_usec()
		tc._cam_last_pos = pos
		tc._cam_drag_dist = 0.0
		return true
	return false

static func handle_pointer_drag(tc: Variant, finger_id: int, pos: Vector2, relative: Vector2, velocity: Vector2 = Vector2.ZERO) -> bool:
	if finger_id == -1:
		return false
	if not pos.is_finite():
		return handle_pointer_up(tc, finger_id, true)
	if finger_id == int(tc._stick_finger):
		tc._update_stick_from_pos(pos)
		return true
	if finger_id == int(tc._cam_finger):
		# 位移使用触控层局部坐标。速度仅决定增益，不把平滑后的向量拖到反向或抬手之后。
		var cam_last: Vector2 = tc._cam_last_pos
		var delta: Vector2 = pos - cam_last
		if delta.is_zero_approx() and relative.is_finite():
			delta = relative
		if not is_finite(delta.length_squared()):
			return handle_pointer_up(tc, finger_id, true)
		var now: int = Time.get_ticks_usec()
		var dt: float = clampf(float(now - int(tc._cam_sample_us)) * 0.000001, 1.0 / 240.0, 0.05)
		tc._cam_sample_us = now
		tc._cam_last_pos = pos
		var cam_origin: Vector2 = tc._cam_origin
		var displacement: Vector2 = pos - cam_origin
		tc._cam_drag_dist = maxf(float(tc._cam_drag_dist), displacement.length())
		if not bool(tc._cam_committed):
			# 只在起手扣一次死区。连续细调不会逐帧丢位移，原地抖动也不会累积成滑动。
			var slop: float = LOOK_DEADZONE * maxf(0.7, float(tc._layout_scale))
			if float(tc._cam_drag_dist) <= slop:
				return true
			tc._cam_committed = true
			tc._last_cam_tap_ms = 0
			tc._last_cam_tap_pos = Vector2.ZERO
			delta = displacement - displacement.normalized() * slop
		if delta.length_squared() > 0.0001:
			var speed: float = velocity.length()
			if not is_finite(speed) or speed < 1.0:
				speed = delta.length() / dt
			speed = minf(speed, 1800.0)
			var prev_speed: float = float(tc._cam_speed)
			tc._cam_speed = speed if prev_speed <= 0.0 else lerpf(prev_speed, speed, 1.0 - exp(-dt * 32.0))
			tc.camera_dragged.emit(delta * look_gain(float(tc._cam_speed)))
		return true
	var button_fingers: Dictionary = tc._button_fingers
	return button_fingers.has(finger_id)

static func handle_pointer_up(tc: Variant, finger_id: int, canceled: bool = false) -> bool:
	if finger_id == -1:
		return false
	if finger_id == int(tc._stick_finger):
		tc._stick_finger = -1
		tc._stick_vec = Vector2.ZERO
		tc._stick_origin = Vector2.ZERO
		var home: Vector2 = tc.get_stick_center()
		if canceled:
			tc._dynamic_stick_center = home
		var dyn_center: Vector2 = tc._dynamic_stick_center
		tc._returning_stick = bool(tc._floating_stick_enabled) and dyn_center != home
		tc._sync_processing()
		tc.move_vector_changed.emit(Vector2.ZERO)
		tc.queue_redraw()
		return true
	if finger_id == int(tc._cam_finger):
		var tap_pos: Vector2 = tc._cam_origin
		var now: int = Time.get_ticks_msec()
		var is_tap: bool = not canceled and not bool(tc._cam_committed) and now - int(tc._cam_down_ms) <= 340
		tc._clear_look()
		if not is_tap:
			tc._last_cam_tap_ms = 0
			tc._last_cam_tap_pos = Vector2.ZERO
			return true
		var last_tap_ms: int = int(tc._last_cam_tap_ms)
		var last_tap_pos: Vector2 = tc._last_cam_tap_pos
		if last_tap_ms > 0 and now - last_tap_ms <= 340 and tap_pos.distance_to(last_tap_pos) <= 56.0:
			tc._last_cam_tap_ms = 0
			tc._last_cam_tap_pos = Vector2.ZERO
			tc.action_triggered.emit("camera_recenter")
			trigger_haptic("camera_recenter")
		else:
			tc._last_cam_tap_ms = now
			tc._last_cam_tap_pos = tap_pos
		return true
	var button_fingers: Dictionary = tc._button_fingers
	if button_fingers.has(finger_id):
		var action: String = str(button_fingers[finger_id])
		button_fingers.erase(finger_id)
		var held_counts: Dictionary = tc._held_counts
		var count: int = int(held_counts[action]) - 1
		if count > 0:
			held_counts[action] = count
			return true
		held_counts.erase(action)
		if canceled:
			tc._action_pulses.erase(action)
			tc._sync_processing()
		tc._redraw_action(action)
		return true
	return false
