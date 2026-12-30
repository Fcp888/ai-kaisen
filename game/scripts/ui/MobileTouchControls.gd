extends Control
class_name MobileTouchControls
## 手机端多指虚拟摇杆与动作触控层（对标《火影忍者手游》《异人之下手游》）
## - 严格按 touch event.index 多指隔离：左手摇杆 + 右手普攻/技能/跳/闪/锁 + 右半屏拖动视角可同时触发
## - PC 在「触控模式：始终开启」下可用鼠标拖拽摇杆、点击技能，空白区保留战斗输入
## - 零外部贴图依赖，纯抗锯齿矢量绘制，无糊眼外发光

signal move_vector_changed(vec: Vector2)
signal action_triggered(action: String)
signal camera_dragged(delta: Vector2)

const STICK_RADIUS: float = 64.0
const STICK_HIT_RADIUS: float = 108.0
const STICK_KNOB_RADIUS: float = 26.0
const STICK_DEADZONE: float = 0.15
const MOUSE_FINGER_ID: int = -99
const TOP_RESERVED := 116.0
const AUX_HIT_PADDING := 8.0
const LOOK_DEADZONE := 5.0
const PRESS_DURATION := 0.21

var controls_active: bool = false
var training_panel: Control
var _app_paused := false
var _focus_lost := false
var _window_unfocused := false
var _layout_scale := 1.0
var _locked_visual: bool = true
var _show_cycle_target: bool = false

# 多指状态（按 finger_index 严格隔离）
var _stick_finger: int = -1
var _stick_vec: Vector2 = Vector2.ZERO
var _stick_origin := Vector2.ZERO
var _cam_finger: int = -1
var _cam_last_pos: Vector2 = Vector2.ZERO
var _cam_origin := Vector2.ZERO
var _cam_committed := false
var _cam_speed := 0.0
var _cam_sample_us := 0
var _cam_drag_dist: float = 0.0
var _cam_down_ms := 0
var _last_cam_tap_ms: int = 0
var _last_cam_tap_pos: Vector2 = Vector2.ZERO
var _button_fingers: Dictionary = {}   # finger_index -> action_id
var _action_pulses: Dictionary = {}    # action_id -> remaining flash [0..1]
var _jumps := 2
var _dashes := 1
var _can_jump := true
var _can_dodge := true
var _airborne := false

# 领域（skill_f）满能外圈提示：仅在触控激活且就绪时推进呼吸相位并重绘
var _ult_ready: bool = false
var _ult_critical: bool = false
var _ult_pulse_time: float = 0.0

# 手感偏好：尺寸、透明度与浮动摇杆（固定模式下始终使用 get_stick_center()，逻辑与原版一致）
var _touch_scale: float = 1.0
var _floating_stick_enabled: bool = false
var _dynamic_stick_center: Vector2 = Vector2.ZERO
var _touch_area := Rect2()

# 由 HUD 同步过来的右下角 5 个 SkillDisc 圆形热区（{action: {"center": Vector2, "radius": float}}）
var _skill_hit_circles: Dictionary = {}
# 副动作按钮布局（闪避 / 跳跃 / 锁敌 / 切目标）
var _aux_buttons: Array[Dictionary] = []

func _enter_tree() -> void:
	_app_paused = false
	_focus_lost = false
	_window_unfocused = false
	if not GameState.touch_prefs_changed.is_connected(_sync_touch_prefs):
		GameState.touch_prefs_changed.connect(_sync_touch_prefs)
	_sync_touch_prefs()
	_on_controls_resized()

func _ready() -> void:
	if resized.is_connected(_on_controls_resized):
		return
	name = "MobileTouchControls"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	resized.connect(_on_controls_resized)
	hidden.connect(reset_touches)
	if _touch_area != _get_touch_area():
		_on_controls_resized()

func _exit_tree() -> void:
	reset_touches()
	if GameState.touch_prefs_changed.is_connected(_sync_touch_prefs):
		GameState.touch_prefs_changed.disconnect(_sync_touch_prefs)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_app_paused = true
			reset_touches()
		NOTIFICATION_APPLICATION_RESUMED:
			_app_paused = false
		NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_window_unfocused = true
			reset_touches()
		NOTIFICATION_WM_WINDOW_FOCUS_IN:
			_window_unfocused = false
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focus_lost = true
			reset_touches()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focus_lost = false
		NOTIFICATION_PAUSED:
			reset_touches()

func _get_touch_area() -> Rect2:
	var area := Rect2(Vector2.ZERO, size)
	# 技能盘在 HUD 的 SafeAreaRoot 下，触控层与它同级。仅在布局变化时读取内缩。
	var safe := get_node_or_null("../SafeAreaRoot") as Control
	if safe != null:
		var clipped := area.intersection(Rect2(safe.position - position, safe.size))
		if clipped.has_area():
			return clipped
	return area

# 以右下锚点同时缩放技能扇面与副按键，保留顶部按钮带和左右手分界。
static func layout_scale_for(area_size: Vector2) -> float:
	return clampf(minf(area_size.x / 736.0, (area_size.y - TOP_RESERVED) / 370.0), 0.1, 1.0)

func _on_controls_resized() -> void:
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0:
		reset_touches()
		return
	var area := _get_touch_area()
	# HUD 下一次延迟同步之前，按右下锚点平移旧热区，避免一帧内点到旧位置。
	var next_scale := layout_scale_for(area.size)
	if not is_equal_approx(_layout_scale, next_scale):
		_skill_hit_circles.clear()
	_layout_scale = next_scale
	var shift := area.end - _touch_area.end
	for info: Dictionary in _skill_hit_circles.values():
		info.center += shift
	_touch_area = area
	reset_touches()
	_rebuild_aux_layout()

func set_controls_active(active: bool) -> void:
	if controls_active == active and visible == active:
		return
	controls_active = active
	visible = active
	if not active:
		reset_touches()

func set_lock_state(locked: bool) -> void:
	if _locked_visual != locked:
		_locked_visual = locked
		if visible:
			queue_redraw()

## 只改变显示。落指仍立即透传给战斗输入缓冲，绝不依据上一帧的状态挡掉取消动作。
func set_movement_state(jumps: int, dashes: int, jump_ok: bool, dodge_ok: bool, airborne: bool) -> void:
	if _jumps == jumps and _dashes == dashes and _can_jump == jump_ok and _can_dodge == dodge_ok and _airborne == airborne:
		return
	_jumps = jumps
	_dashes = dashes
	_can_jump = jump_ok
	_can_dodge = dodge_ok
	_airborne = airborne
	if controls_active and is_visible_in_tree():
		queue_redraw()

## 由 HUD 同步领域就绪/濒死反杀状态；controls_active=false 或稳态 ready=false 时不触发任何重绘
func set_ult_ready_state(ready: bool, critical: bool = false) -> void:
	var next_critical := ready and critical
	if _ult_ready == ready and _ult_critical == next_critical:
		return
	if ready:
		_ult_pulse_time = 0.0
	_ult_ready = ready
	_ult_critical = next_critical
	if controls_active and is_visible_in_tree():
		queue_redraw()

func set_target_switch_visible(show_btn: bool) -> void:
	if _show_cycle_target != show_btn:
		_show_cycle_target = show_btn
		if not show_btn:
			for finger in _button_fingers.keys():
				if _button_fingers[finger] == "cycle_target":
					_handle_pointer_up(finger, true)
			_action_pulses.erase("cycle_target")
		_rebuild_aux_layout()

## HUD 已将各技能盘的矩形转换到本节点的局部坐标。
func set_skill_disc_rects(rects: Dictionary) -> void:
	if _touch_area != _get_touch_area():
		_on_controls_resized()
	var circles := {}
	for action_key in rects:
		var r: Variant = rects[action_key]
		if r is Rect2:
			var rect := r as Rect2
			if not rect.is_finite() or not rect.has_area() or not _touch_area.encloses(rect):
				continue
			var center := rect.get_center()
			var margin := (center - _touch_area.position).min(_touch_area.end - center)
			var radius := minf(maxf(rect.size.x, rect.size.y) * 0.5 + 10.0 * _layout_scale, minf(margin.x, margin.y))
			if radius > 6.0:
				circles[str(action_key)] = {"center": center, "radius": radius}
	if circles == _skill_hit_circles:
		return
	_skill_hit_circles = circles
	if visible:
		queue_redraw()

func reset_touches() -> void:
	var had_stick := _stick_vec != Vector2.ZERO or _stick_finger != -1
	var dirty := had_stick or not _button_fingers.is_empty() or not _action_pulses.is_empty() \
			or _dynamic_stick_center != get_stick_center()
	_stick_finger = -1
	_stick_vec = Vector2.ZERO
	_stick_origin = Vector2.ZERO
	_dynamic_stick_center = get_stick_center()
	_clear_look()
	_last_cam_tap_ms = 0
	_last_cam_tap_pos = Vector2.ZERO
	_button_fingers.clear()
	_action_pulses.clear()
	if had_stick:
		move_vector_changed.emit(Vector2.ZERO)
	if dirty and is_visible_in_tree():
		queue_redraw()

func _stick_radius() -> float:
	return STICK_RADIUS * _touch_scale * _layout_scale

func _stick_hit_radius() -> float:
	return STICK_HIT_RADIUS * _touch_scale * _layout_scale

func _stick_knob_radius() -> float:
	return STICK_KNOB_RADIUS * _touch_scale * _layout_scale

func get_stick_center() -> Vector2:
	return Vector2(_touch_area.position.x, _touch_area.end.y) + Vector2(128, -126) * _touch_scale * _layout_scale

func _sync_touch_prefs() -> void:
	modulate.a = GameState.get_touch_opacity_alpha()
	var next_scale := GameState.get_touch_scale_factor()
	if _touch_scale == next_scale and _floating_stick_enabled == GameState.touch_floating_stick:
		return
	_touch_scale = next_scale
	_floating_stick_enabled = GameState.touch_floating_stick
	reset_touches()
	_rebuild_aux_layout()

func _get_active_stick_center() -> Vector2:
	return _dynamic_stick_center if _floating_stick_enabled else get_stick_center()

func _clamp_dynamic_stick_center(pos: Vector2) -> Vector2:
	var pad := _stick_hit_radius()
	var mid := _touch_area.get_center()
	var lower := Vector2(_touch_area.position.x + pad, maxf(_touch_area.position.y + TOP_RESERVED + pad, mid.y))
	var upper := Vector2(mid.x - pad, _touch_area.end.y - pad)
	return pos.clamp(lower.min(upper), upper)

func get_stick_vector() -> Vector2:
	return _stick_vec

func _rebuild_aux_layout() -> void:
	_aux_buttons.clear()
	var w := _touch_area.end.x
	var h := _touch_area.end.y
	# 跳闪沿 Q 盘左侧排成一列，中心距约 95px。最大档含热区扩展仍留 10px。
	# 三档只变半径，肌肉记忆与落指中心一致。
	_aux_buttons.append({
		"action": "dodge",
		"label": "闪",
		"center": Vector2(w - 322.0, h - 56.0),
		"radius": 30.0 * _touch_scale,
		"accent": Color(0.32, 0.92, 0.88),
	})
	_aux_buttons.append({
		"action": "jump",
		"label": "跳",
		"center": Vector2(w - 318.0, h - 151.0),
		"radius": 30.0 * _touch_scale,
		"accent": Color(0.56, 0.86, 1.0),
	})
	_aux_buttons.append({
		"action": "lock_toggle",
		"label": "锁",
		"center": Vector2(w - 261.0, h - 247.0),
		"radius": 25.0 * _touch_scale,
		"accent": Color(1.0, 0.84, 0.36),
	})
	if _show_cycle_target:
		_aux_buttons.append({
			"action": "cycle_target",
			"label": "切",
			"center": Vector2(w - 58.0, h - 318.0),
			"radius": 24.0 * _touch_scale,
			"accent": Color(0.76, 0.64, 1.0),
		})
	if _layout_scale < 1.0:
		for btn in _aux_buttons:
			btn.center = _touch_area.end + (btn.center - _touch_area.end) * _layout_scale
			btn.radius = maxf(1.0, (btn.radius + AUX_HIT_PADDING) * _layout_scale - AUX_HIT_PADDING)
	if is_visible_in_tree():
		queue_redraw()

func _process(delta: float) -> void:
	if not controls_active or not is_visible_in_tree() or _app_paused or _focus_lost or _window_unfocused or not can_process():
		return
	var dirty := _ult_ready or not _action_pulses.is_empty()
	if _floating_stick_enabled and _stick_finger == -1 and _dynamic_stick_center != get_stick_center():
		var home_center := get_stick_center()
		var next_c := _dynamic_stick_center.lerp(home_center, clampf(delta * 14.0, 0.0, 1.0))
		if next_c.distance_to(home_center) < 0.5:
			next_c = home_center
		_dynamic_stick_center = next_c
		dirty = true
	if not dirty:
		return
	if _ult_ready:
		_ult_pulse_time += delta
	for k in _action_pulses.keys():
		var next_v: float = float(_action_pulses[k]) - delta / PRESS_DURATION
		if next_v <= 0.0:
			_action_pulses.erase(k)
		else:
			_action_pulses[k] = next_v
	queue_redraw()

func _input(event: InputEvent) -> void:
	if not controls_active or not is_visible_in_tree() or _app_paused or _focus_lost or _window_unfocused or not can_process():
		return
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0 or is_zero_approx(get_global_transform_with_canvas().determinant()):
		reset_touches()
		return
	# Android 首指生成的模拟鼠标事件不能再占用一个指针。
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		var te := event as InputEventScreenTouch
		if te.index < 0:
			if te.canceled:
				reset_touches()
			return
		if te.canceled or not te.pressed:
			var canceled := te.canceled
			if te.index == _cam_finger and not canceled:
				# 系统可能合并中间拖动，只在抬手时给出最终坐标。
				var release := _to_local_pos(te.position)
				canceled = not release.is_finite() or not _touch_area.has_point(release)
				if not canceled and release != _cam_last_pos:
					_handle_pointer_drag(te.index, release, release - _cam_last_pos)
			if _handle_pointer_up(te.index, canceled):
				get_viewport().set_input_as_handled()
		elif _handle_pointer_down(te.index, _to_local_pos(te.position)):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var de := event as InputEventScreenDrag
		if de.index < 0:
			return
		var local_pos := _to_local_pos(de.position)
		var basis_inv := get_global_transform_with_canvas().affine_inverse()
		if _handle_pointer_drag(de.index, local_pos, basis_inv.basis_xform(de.relative), basis_inv.basis_xform(de.velocity)):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		# PC 在「始终开启」模式下允许直接用鼠标拖动摇杆与点击触控按钮预览测试
		var mb := event as InputEventMouseButton
		if mb.canceled and mb.button_index in [MOUSE_BUTTON_NONE, MOUSE_BUTTON_LEFT]:
			if _handle_pointer_up(MOUSE_FINGER_ID, true):
				get_viewport().set_input_as_handled()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var local_pos := _to_local_pos(mb.position)
		if mb.pressed and not mb.canceled:
			if _handle_pointer_down(MOUSE_FINGER_ID, local_pos, true):
				get_viewport().set_input_as_handled()
		else:
			if _handle_pointer_up(MOUSE_FINGER_ID):
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _stick_finger == MOUSE_FINGER_ID:
		var mm := event as InputEventMouseMotion
		if not (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_handle_pointer_up(MOUSE_FINGER_ID, true)
			return
		if _handle_pointer_drag(MOUSE_FINGER_ID, _to_local_pos(mm.position), mm.relative):
			get_viewport().set_input_as_handled()

func _to_local_pos(vp_pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * vp_pos

func _hit_test_action(pos: Vector2) -> String:
	# 1) 优先命中 3+1 副按钮
	for btn in _aux_buttons:
		var c: Vector2 = btn["center"]
		var r: float = float(btn["radius"]) + AUX_HIT_PADDING
		if pos.distance_squared_to(c) <= r * r:
			return str(btn["action"])
	# 2) 命中右下 5 个 SkillDisc 圆形热区（按距离圆心最近者胜出，防止边缘重叠误触）
	var best_act := ""
	var best_dist_sq := INF
	for act_key in _skill_hit_circles:
		var info: Dictionary = _skill_hit_circles[act_key]
		var c: Vector2 = info["center"]
		var r: float = float(info["radius"])
		var d2 := pos.distance_squared_to(c)
		if d2 <= r * r and d2 < best_dist_sq:
			best_dist_sq = d2
			best_act = str(act_key)
	return best_act

func _handle_pointer_down(finger_id: int, pos: Vector2, is_mouse: bool = false) -> bool:
	# 系统漏发抬起后复用 ID，仅撤销该指，保留其他手指的输入。
	_handle_pointer_up(finger_id, true)
	# 仅限制落指，已捕获手指在屏幕外抬起也须释放。
	if not pos.is_finite() or not _touch_area.has_point(pos) or pos.y < _touch_area.position.y + TOP_RESERVED:
		return false
	# _input 先于 GUI 分发，训练按钮和统计面板上的落指须交给 Control。
	if is_instance_valid(training_panel) and training_panel.is_visible_in_tree():
		var panel_pos := training_panel.get_global_transform_with_canvas().affine_inverse() * (get_global_transform_with_canvas() * pos)
		if Rect2(Vector2.ZERO, training_panel.size).has_point(panel_pos):
			return false
	# 1) 左下虚拟摇杆热区
	var stick_c := get_stick_center()
	var mid := _touch_area.get_center()
	var local := pos - _touch_area.position
	var in_stick_zone := pos.y >= mid.y if _floating_stick_enabled else (
			pos.distance_to(stick_c) <= _stick_hit_radius() or
			(local.x < _touch_area.size.x * 0.34 and local.y > _touch_area.size.y * 0.56))
	if pos.x < mid.x and _stick_finger == -1 and in_stick_zone:
		_stick_finger = finger_id
		_stick_origin = pos if _floating_stick_enabled else stick_c
		if _floating_stick_enabled:
			# 贴边时仅内移绘制中心，方向仍以真实落指点为零，防止按下即满推。
			_dynamic_stick_center = _clamp_dynamic_stick_center(pos)
		_update_stick_from_pos(pos, true)
		return true
	# 2) 右下动作与技能圆盘
	var hit_action := _hit_test_action(pos)
	if hit_action != "":
		_last_cam_tap_ms = 0
		_last_cam_tap_pos = Vector2.ZERO
		_button_fingers[finger_id] = hit_action
		_action_pulses[hit_action] = 1.0
		_trigger_haptic(hit_action)
		action_triggered.emit(hit_action)
		queue_redraw()
		return true
	# 3) 左侧第二指不能串到视角。鼠标空白区留给 PC 战斗。
	if not is_mouse and _cam_finger == -1 and pos.x >= mid.x:
		_cam_finger = finger_id
		_cam_down_ms = Time.get_ticks_msec()
		_cam_origin = pos
		_cam_sample_us = Time.get_ticks_usec()
		_cam_last_pos = pos
		_cam_drag_dist = 0.0
		return true
	return false

func _clear_look() -> void:
	_cam_finger = -1
	_cam_origin = Vector2.ZERO
	_cam_last_pos = Vector2.ZERO
	_cam_drag_dist = 0.0
	_cam_down_ms = 0
	_cam_sample_us = 0
	_cam_speed = 0.0
	_cam_committed = false

static func look_gain(speed: float) -> float:
	return lerpf(0.72, 1.08, smoothstep(80.0, 1150.0, speed))

func _handle_pointer_drag(finger_id: int, pos: Vector2, relative: Vector2, velocity: Vector2 = Vector2.ZERO) -> bool:
	if not pos.is_finite():
		return _handle_pointer_up(finger_id, true)
	if finger_id == _stick_finger:
		_update_stick_from_pos(pos)
		return true
	if finger_id == _cam_finger:
		# 位移使用触控层局部坐标。速度仅决定增益，不把平滑后的向量拖到反向或抬手之后。
		var delta := pos - _cam_last_pos
		if delta.is_zero_approx() and relative.is_finite():
			delta = relative
		if not is_finite(delta.length_squared()):
			return _handle_pointer_up(finger_id, true)
		var now := Time.get_ticks_usec()
		var dt := clampf(float(now - _cam_sample_us) * 0.000001, 1.0 / 240.0, 0.05)
		_cam_sample_us = now
		_cam_last_pos = pos
		var displacement := pos - _cam_origin
		_cam_drag_dist = maxf(_cam_drag_dist, displacement.length())
		if not _cam_committed:
			# 只在起手扣一次死区。连续细调不会逐帧丢位移，原地抖动也不会累积成滑动。
			var slop := LOOK_DEADZONE * maxf(0.7, _layout_scale)
			if _cam_drag_dist <= slop:
				return true
			_cam_committed = true
			_last_cam_tap_ms = 0
			_last_cam_tap_pos = Vector2.ZERO
			delta = displacement - displacement.normalized() * slop
		if delta.length_squared() > 0.0001:
			var speed := velocity.length()
			if not is_finite(speed) or speed < 1.0:
				speed = delta.length() / dt
			speed = minf(speed, 1800.0)
			_cam_speed = speed if _cam_speed <= 0.0 else lerpf(_cam_speed, speed, 1.0 - exp(-dt * 32.0))
			camera_dragged.emit(delta * look_gain(_cam_speed))
		return true
	return _button_fingers.has(finger_id)

func _handle_pointer_up(finger_id: int, canceled: bool = false) -> bool:
	if finger_id == _stick_finger:
		_stick_finger = -1
		_stick_vec = Vector2.ZERO
		_stick_origin = Vector2.ZERO
		move_vector_changed.emit(Vector2.ZERO)
		queue_redraw()
		return true
	if finger_id == _cam_finger:
		var tap_pos := _cam_origin
		var now := Time.get_ticks_msec()
		var is_tap := not canceled and not _cam_committed and now - _cam_down_ms <= 340
		_clear_look()
		if not is_tap:
			_last_cam_tap_ms = 0
			_last_cam_tap_pos = Vector2.ZERO
			return true
		if (_last_cam_tap_ms > 0 and now - _last_cam_tap_ms <= 340
				and tap_pos.distance_to(_last_cam_tap_pos) <= 56.0):
			_last_cam_tap_ms = 0
			_last_cam_tap_pos = Vector2.ZERO
			action_triggered.emit("camera_recenter")
			_trigger_haptic("camera_recenter")
		else:
			_last_cam_tap_ms = now
			_last_cam_tap_pos = tap_pos
		return true
	if _button_fingers.has(finger_id):
		var action: String = _button_fingers[finger_id]
		_button_fingers.erase(finger_id)
		if canceled and not _button_fingers.values().has(action):
			_action_pulses.erase(action)
		queue_redraw()
		return true
	return false

func _update_stick_from_pos(pos: Vector2, just_pressed: bool = false) -> void:
	var offset := pos - _stick_origin
	var dist := offset.length()
	var norm := clampf(dist / maxf(_stick_radius(), 0.001), 0.0, 1.0)
	var next_vec := Vector2.ZERO
	if is_finite(dist) and norm > STICK_DEADZONE:
		var scaled := (norm - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
		next_vec = offset.normalized() * clampf(scaled, 0.0, 1.0)
	if not next_vec.is_equal_approx(_stick_vec):
		_stick_vec = next_vec
		move_vector_changed.emit(_stick_vec)
	elif not just_pressed:
		return
	queue_redraw()

func _trigger_haptic(action: String) -> void:
	if not GameState.is_haptics_enabled():
		return
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		var ms := 24 if action in ["skill_f", "skill_e"] else 12
		if action == "camera_recenter":
			ms = 8
		Input.vibrate_handheld(ms)

## 按下立刻压实内圈，松手后扩散圈在原热区内收尾。不会跨过跳闪之间的间隙。
func _draw_press(center: Vector2, radius: float, pad: float, ink: Color, held: bool, pulse: float) -> void:
	if held:
		draw_arc(center, radius + pad * 0.32, 0.0, TAU, 56, Color("#FFF1BD"), 2.6, true)
	if pulse <= 0.0:
		return
	var wave_radius := radius + pad * (0.80 - 0.92 * pulse * pulse)
	var light := ink.lerp(Color.WHITE, 0.58)
	draw_arc(center, maxf(1.0, wave_radius), 0.0, TAU, 56, Color(light, pulse), 1.2 + 1.8 * pulse, true)

func _draw() -> void:
	if not controls_active or not size.is_finite() or size.x <= 0.0 or size.y <= 0.0:
		return
	var font := get_theme_default_font()

	# 1) 左下虚拟摇杆底盘 + 方向高亮弧 + 拇指球
	var sc := _get_active_stick_center()
	var stick_radius := _stick_radius()
	var knob_radius := _stick_knob_radius()
	var active_stick := _stick_finger != -1
	draw_circle(sc, stick_radius + 4.0 * _touch_scale, Color(0.015, 0.024, 0.048, 0.72), true, -1.0, true)
	draw_circle(sc, stick_radius, Color(0.045, 0.075, 0.145, 0.62), true, -1.0, true)
	var rim_col := Color(0.45, 0.92, 1.0, 0.92) if active_stick else Color(0.88, 0.74, 0.38, 0.68)
	draw_arc(sc, stick_radius, 0.0, TAU, 64, rim_col, 2.0, true)
	draw_arc(sc, stick_radius * 0.48, 0.0, TAU, 48, Color(0.88, 0.74, 0.38, 0.24), 1.0, true)
	# 四向细刻度
	for i in range(4):
		var a := float(i) * PI * 0.5
		var dir := Vector2(cos(a), sin(a))
		draw_line(sc + dir * (stick_radius - 10.0 * _touch_scale), sc + dir * (stick_radius - 2.0 * _touch_scale), Color(0.95, 0.86, 0.58, 0.42), 1.4, true)
	# 推杆方向高亮弧
	if _stick_vec.length() > 0.05:
		var ang := _stick_vec.angle()
		draw_arc(sc, stick_radius + 1.5 * _touch_scale, ang - 0.55, ang + 0.55, 24, Color(0.32, 0.95, 1.0, 0.95), 3.4, true)
	var knob_pos := sc + _stick_vec * (stick_radius - knob_radius * 0.55)
	draw_circle(knob_pos, knob_radius + 3.0 * _touch_scale, Color(0.01, 0.018, 0.036, 0.88), true, -1.0, true)
	draw_circle(knob_pos, knob_radius, Color(0.18, 0.44, 0.64, 0.88) if active_stick else Color(0.12, 0.19, 0.31, 0.84), true, -1.0, true)
	draw_arc(knob_pos, knob_radius, 0.0, TAU, 40, Color(0.96, 0.86, 0.52, 0.92), 2.0, true)
	draw_circle(knob_pos, 6.0 * _touch_scale, Color(0.75, 0.98, 1.0, 0.90 if active_stick else 0.55), true, -1.0, true)

	# 2) 右下技能盘按压反馈涟漪（叠加在 HUD SkillDisc 外缘，不遮字）
	var held_actions := _button_fingers.values()
	for act_key in _skill_hit_circles:
		var info: Dictionary = _skill_hit_circles[act_key]
		var c: Vector2 = info["center"]
		var pad := 10.0 * _layout_scale
		var r := maxf(1.0, float(info["radius"]) - pad)
		var held := held_actions.has(act_key)
		var pulse := float(_action_pulses.get(act_key, 0.0))
		var ink := Color("#FFD362") if act_key == "skill_f" else Color("#73E2FF")
		_draw_press(c, r, pad, ink, held, pulse)

	# 2.1) 领域就绪外圈：暗金细底线 + 炽金呼吸环；濒死反杀切换为快节奏金红双环（纯锐线、无外发光）
	if _ult_ready and _skill_hit_circles.has("skill_f"):
		var ult_info: Dictionary = _skill_hit_circles["skill_f"]
		var uc: Vector2 = ult_info["center"]
		var ur: float = float(ult_info["radius"])
		if _ult_critical:
			var fast_phase := _ult_pulse_time * TAU / 0.68
			var fast_wave := 0.5 + 0.5 * sin(fast_phase)
			var outer_wave := 0.5 + 0.5 * sin(fast_phase - 0.85)
			var outer_col := Color(1.0, 0.24, 0.16).lerp(Color(1.0, 0.64, 0.24), outer_wave)
			outer_col.a = 0.62 + 0.34 * outer_wave
			draw_arc(uc, ur + 0.8 + fast_wave * 1.4, 0.0, TAU, 96, Color(1.0, 0.85, 0.38, 0.64 + 0.32 * fast_wave), 2.2, true)
			draw_arc(uc, ur + 4.6 + outer_wave * 2.2, 0.0, TAU, 96, outer_col, 2.0, true)
		else:
			var wave := 0.5 - 0.5 * cos(_ult_pulse_time * TAU / 1.6)
			var gold_col := Color(0.86, 0.64, 0.22).lerp(Color(1.0, 0.90, 0.54), wave)
			gold_col.a = 0.58 + 0.38 * wave
			draw_arc(uc, ur + 0.4, 0.0, TAU, 96, Color(0.56, 0.40, 0.14, 0.48), 1.2, true)
			draw_arc(uc, ur + 1.6 + wave * 2.2, 0.0, TAU, 96, gold_col, 1.8 + 0.6 * wave, true)

	# 3) 3+1 副动作圆形触控按钮（闪避 / 跳跃 / 锁敌 / 切目标）
	for btn in _aux_buttons:
		var act := str(btn["action"])
		var c: Vector2 = btn["center"]
		var r: float = float(btn["radius"])
		var acc: Color = btn["accent"]
		var held := held_actions.has(act)
		var pulse := float(_action_pulses.get(act, 0.0))
		var draw_r := r * (1.0 - 0.075 * maxf(pulse, 0.65 if held else 0.0))
		var txt := str(btn["label"])
		var pips := 0
		var stock := 0
		if act == "lock_toggle":
			txt = "锁" if _locked_visual else "自"
			acc = Color(1.0, 0.84, 0.36) if _locked_visual else Color(0.62, 0.72, 0.84)
		elif act == "jump":
			pips = FighterController.MAX_JUMPS
			stock = _jumps
			if not _can_jump:
				acc = Color("#8497B5")
		elif act == "dodge":
			if _airborne:
				txt = "空闪"
				pips = FighterController.MAX_AIR_DASHES
				stock = _dashes
			if not _can_dodge:
				acc = Color("#8497B5")

		draw_circle(c, draw_r + 2.5, Color(0.01, 0.016, 0.032, 0.86), true, -1.0, true)
		var bg := acc.darkened(0.66) if held else Color(0.05, 0.08, 0.15, 0.82)
		bg.a = 0.90 if held else 0.82
		draw_circle(c, draw_r, bg, true, -1.0, true)
		draw_arc(c, draw_r, 0.0, TAU, 40, acc, 2.2 if held else 1.8, true)
		_draw_press(c, r, AUX_HIT_PADDING, acc, held, pulse)
		var fs := maxi(8, roundi(draw_r * (0.50 if txt.length() > 1 else 0.59)))
		var base := Vector2(c.x - draw_r, c.y + fs * 0.36 - (draw_r * 0.12 if pips > 0 else 0.0))
		draw_string_outline(font, base, txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, 3, Color(0.01, 0.02, 0.05, 0.95))
		draw_string(font, base, txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, acc.lightened(0.45))
		for i in range(pips):
			var center := c + Vector2((float(i) - (pips - 1) * 0.5) * 0.32, 0.48) * draw_r
			var full := i < stock
			draw_circle(center, maxf(1.0, draw_r * 0.087), acc, full, -1.0 if full else 1.2, true)
