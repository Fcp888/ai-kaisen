extends Control
class_name MobileTouchControls
## 手机端多指虚拟摇杆与动作触控层（对标《火影忍者手游》《异人之下手游》）
## - 严格按 touch event.index 多指隔离：左手摇杆 + 右手普攻/技能/跳/闪/锁 + 右半屏拖动视角可同时触发
## - 支持 PC 在「触控模式：始终开启」下使用鼠标直接拖拽摇杆、点击技能与拖动视角预览测试
## - 零外部贴图依赖，纯抗锯齿矢量绘制，无糊眼外发光

signal move_vector_changed(vec: Vector2)
signal action_triggered(action: String)
signal camera_dragged(delta: Vector2)

const STICK_RADIUS: float = 64.0
const STICK_HIT_RADIUS: float = 108.0
const STICK_KNOB_RADIUS: float = 26.0
const STICK_DEADZONE: float = 0.15
const MOUSE_FINGER_ID: int = -99

var controls_active: bool = false
var _locked_visual: bool = true
var _show_cycle_target: bool = false

# 多指状态（按 finger_index 严格隔离）
var _stick_finger: int = -1
var _stick_vec: Vector2 = Vector2.ZERO
var _cam_finger: int = -1
var _cam_last_pos: Vector2 = Vector2.ZERO
var _cam_drag_dist: float = 0.0
var _last_cam_tap_ms: int = 0
var _last_cam_tap_pos: Vector2 = Vector2.ZERO
var _button_fingers: Dictionary = {}   # finger_index -> action_id
var _action_pulses: Dictionary = {}    # action_id -> remaining flash [0..1]

# 领域（skill_f）满能外圈提示：仅在触控激活且就绪时推进呼吸相位并重绘
var _ult_ready: bool = false
var _ult_critical: bool = false
var _ult_pulse_time: float = 0.0

# 手感偏好：尺寸、透明度与浮动摇杆（固定模式下始终使用 get_stick_center()，逻辑与原版一致）
var _touch_scale: float = 1.0
var _floating_stick_enabled: bool = false
var _dynamic_stick_center: Vector2 = Vector2.ZERO

# 由 HUD 同步过来的右下角 5 个 SkillDisc 圆形热区（{action: {"center": Vector2, "radius": float}}）
var _skill_hit_circles: Dictionary = {}
# 副动作按钮布局（闪避 / 跳跃 / 锁敌 / 切目标）
var _aux_buttons: Array[Dictionary] = []

func _ready() -> void:
	name = "MobileTouchControls"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	resized.connect(_on_controls_resized)
	hidden.connect(reset_touches)
	_rebuild_aux_layout()
	_dynamic_stick_center = get_stick_center()
	_sync_touch_prefs()
	if GameState.has_signal("touch_prefs_changed") and not GameState.is_connected("touch_prefs_changed", _on_touch_prefs_changed):
		GameState.connect("touch_prefs_changed", _on_touch_prefs_changed)

func _exit_tree() -> void:
	reset_touches()
	if GameState.has_signal("touch_prefs_changed") and GameState.is_connected("touch_prefs_changed", _on_touch_prefs_changed):
		GameState.disconnect("touch_prefs_changed", _on_touch_prefs_changed)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_PAUSED]:
		reset_touches()

func _on_controls_resized() -> void:
	reset_touches()
	_dynamic_stick_center = get_stick_center()
	_rebuild_aux_layout()

func set_controls_active(active: bool) -> void:
	if active:
		_sync_touch_prefs()
	if controls_active == active and visible == active:
		return
	controls_active = active
	visible = active
	if not active:
		reset_touches()
	else:
		_rebuild_aux_layout()
		queue_redraw()

func set_lock_state(locked: bool) -> void:
	if _locked_visual != locked:
		_locked_visual = locked
		if visible:
			queue_redraw()

## 由 HUD 同步领域就绪/濒死反杀状态；controls_active=false 或稳态 ready=false 时不触发任何重绘
func set_ult_ready_state(ready: bool, critical: bool = false) -> void:
	var next_critical := ready and critical
	if _ult_ready == ready and _ult_critical == next_critical:
		return
	var was_ring_visible := controls_active and _ult_ready
	if ready and (not _ult_ready or next_critical != _ult_critical):
		_ult_pulse_time = 0.0
	_ult_ready = ready
	_ult_critical = next_critical
	# 仅在激活态点亮或熄灭旧环时请求重绘，其余情况零重绘开销
	if controls_active and (ready or was_ring_visible):
		queue_redraw()

func set_target_switch_visible(show_btn: bool) -> void:
	if _show_cycle_target != show_btn:
		_show_cycle_target = show_btn
		_rebuild_aux_layout()
		if visible:
			queue_redraw()

## 由 HUD 传入右下扇形技能盘的局部圆心与半径（与本节点同父级尺寸一致）
func set_skill_disc_rects(rects: Dictionary) -> void:
	_skill_hit_circles.clear()
	for action_key in rects:
		var r: Variant = rects[action_key]
		if r is Rect2:
			var rect := r as Rect2
			if not rect.is_finite() or not rect.has_area():
				continue
			_skill_hit_circles[str(action_key)] = {
				"center": rect.get_center(),
				"radius": maxf(rect.size.x, rect.size.y) * 0.5 + 10.0,
			}
	_rebuild_aux_layout()
	if visible:
		queue_redraw()

func reset_touches() -> void:
	var had_stick := not _stick_vec.is_zero_approx() or _stick_finger != -1
	_stick_finger = -1
	_stick_vec = Vector2.ZERO
	_cam_finger = -1
	_cam_drag_dist = 0.0
	_last_cam_tap_ms = 0
	_button_fingers.clear()
	_action_pulses.clear()
	if had_stick:
		move_vector_changed.emit(Vector2.ZERO)
	queue_redraw()

func _stick_radius() -> float:
	return STICK_RADIUS * _touch_scale

func _stick_hit_radius() -> float:
	return STICK_HIT_RADIUS * _touch_scale

func _stick_knob_radius() -> float:
	return STICK_KNOB_RADIUS * _touch_scale

func get_stick_center() -> Vector2:
	return Vector2(128.0 * _touch_scale, maxf(size.y - 126.0 * _touch_scale, 220.0))

func _on_touch_prefs_changed() -> void:
	_sync_touch_prefs()

func _sync_touch_prefs() -> void:
	if GameState.has_method("get_touch_opacity_alpha"):
		modulate.a = float(GameState.call("get_touch_opacity_alpha"))
	var floating_val: Variant = GameState.get("touch_floating_stick")
	_floating_stick_enabled = bool(floating_val) if floating_val != null else false
	var next_scale := GameState.get_touch_scale_factor()
	if not is_finite(next_scale) or next_scale <= 0.0:
		next_scale = 1.0
	if next_scale != _touch_scale:
		_touch_scale = next_scale
		_rebuild_aux_layout()
	if not _floating_stick_enabled or _stick_finger == -1:
		_dynamic_stick_center = get_stick_center()
	queue_redraw()

func _get_active_stick_center() -> Vector2:
	return _dynamic_stick_center if _floating_stick_enabled else get_stick_center()

func _clamp_dynamic_stick_center(pos: Vector2) -> Vector2:
	var w := size.x if size.x > 10.0 else 1280.0
	var h := size.y if size.y > 10.0 else 720.0
	var pad := _stick_radius() + 16.0 * _touch_scale
	var min_x := pad
	var max_x := maxf(min_x, minf(w * 0.5, w - pad))
	var min_y := maxf(116.0 + pad, h * 0.5)
	var max_y := maxf(min_y, h - pad)
	return Vector2(clampf(pos.x, min_x, max_x), clampf(pos.y, min_y, max_y))

func get_stick_vector() -> Vector2:
	return _stick_vec

func _rebuild_aux_layout() -> void:
	if _floating_stick_enabled and _stick_finger != -1:
		_dynamic_stick_center = _clamp_dynamic_stick_center(_dynamic_stick_center)
	_aux_buttons.clear()
	var w := size.x if size.x > 10.0 else 1280.0
	var h := size.y if size.y > 10.0 else 720.0
	# 贴合 HUD 右下角普攻/Q/E/R/F 扇形外缘排布，保证黄金呼吸间距、零贴边、拇指自然可达
	# 大号为闪、锁之间留出热区间距。跳键在非标准档上移，避开 R 的额外 10px 热区。
	var growth := maxf(_touch_scale - 1.0, 0.0) * 40.0
	var jump_lift := 0.0 if _touch_scale == 1.0 else 4.0 + growth * 2.0
	_aux_buttons.append({
		"action": "dodge",
		"label": "闪",
		"center": Vector2(w - 310.0 - growth, h - 68.0),
		"radius": 30.0 * _touch_scale,
		"accent": Color(0.32, 0.92, 0.88),
	})
	_aux_buttons.append({
		"action": "jump",
		"label": "跳",
		"center": Vector2(w - 58.0, h - 300.0 - jump_lift),
		"radius": 30.0 * _touch_scale,
		"accent": Color(0.56, 0.86, 1.0),
	})
	_aux_buttons.append({
		"action": "lock_toggle",
		"label": "锁",
		"center": Vector2(w - 308.0 - growth, h - 146.0 - growth),
		"radius": 25.0 * _touch_scale,
		"accent": Color(1.0, 0.84, 0.36),
	})
	if _show_cycle_target:
		_aux_buttons.append({
			"action": "cycle_target",
			"label": "切",
			"center": Vector2(w - 280.0 - growth, h - 220.0 - growth),
			"radius": 24.0 * _touch_scale,
			"accent": Color(0.76, 0.64, 1.0),
		})

func _process(delta: float) -> void:
	var home_center := get_stick_center()
	if not _floating_stick_enabled:
		if not _dynamic_stick_center.is_equal_approx(home_center):
			_dynamic_stick_center = home_center
			if visible:
				queue_redraw()
	elif _stick_finger == -1 and not _dynamic_stick_center.is_equal_approx(home_center):
		var next_c := _dynamic_stick_center.lerp(home_center, clampf(delta * 14.0, 0.0, 1.0))
		if next_c.distance_to(home_center) < 0.5:
			next_c = home_center
		_dynamic_stick_center = next_c
		if visible:
			queue_redraw()

	var ult_pulsing := controls_active and visible and _ult_ready
	if ult_pulsing:
		_ult_pulse_time += delta
	if not visible:
		return
	if _action_pulses.is_empty():
		if ult_pulsing:
			queue_redraw()
		return
	var dirty := ult_pulsing
	for k in _action_pulses.keys():
		var next_v: float = float(_action_pulses[k]) - delta * 3.8
		if next_v <= 0.0:
			_action_pulses.erase(k)
		else:
			_action_pulses[k] = next_v
		dirty = true
	if dirty:
		queue_redraw()

func _input(event: InputEvent) -> void:
	if not controls_active or not is_visible_in_tree():
		return
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0 or is_zero_approx(get_global_transform_with_canvas().determinant()):
		reset_touches()
		return
	# Android 首指生成的模拟鼠标事件不能再占用一个指针。
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		var te := event as InputEventScreenTouch
		if te.canceled or not te.pressed:
			if _handle_pointer_up(te.index, te.canceled):
				get_viewport().set_input_as_handled()
		elif _handle_pointer_down(te.index, _to_local_pos(te.position)):
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var de := event as InputEventScreenDrag
		var local_pos := _to_local_pos(de.position)
		if _handle_pointer_drag(de.index, local_pos, de.relative):
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		# PC 在「始终开启」模式下允许直接用鼠标拖动摇杆与点击触控按钮预览测试
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var local_pos := _to_local_pos(mb.position)
		if mb.pressed:
			if _handle_pointer_down(MOUSE_FINGER_ID, local_pos, true):
				get_viewport().set_input_as_handled()
		else:
			if _handle_pointer_up(MOUSE_FINGER_ID):
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if _stick_finger == MOUSE_FINGER_ID or _cam_finger == MOUSE_FINGER_ID:
			var mm := event as InputEventMouseMotion
			var local_pos := _to_local_pos(mm.position)
			if _handle_pointer_drag(MOUSE_FINGER_ID, local_pos, mm.relative):
				get_viewport().set_input_as_handled()

func _to_local_pos(vp_pos: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * vp_pos

func _hit_test_action(pos: Vector2) -> String:
	# 1) 优先命中 3+1 副按钮
	for btn in _aux_buttons:
		var c: Vector2 = btn["center"]
		var r: float = float(btn["radius"]) + 8.0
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
	# 避开顶部 112px 血条与右上设置/帮助按钮区，绝不抢占顶部点击
	if pos.y < 116.0:
		return false
	# 1) 左下虚拟摇杆热区
	var stick_c := get_stick_center()
	var in_stick_zone := (pos.distance_to(stick_c) <= _stick_hit_radius() or (pos.x < size.x * 0.34 and pos.y > size.y * 0.56))
	if _floating_stick_enabled:
		in_stick_zone = pos.x < size.x * 0.5 and pos.y >= size.y * 0.5
	if _stick_finger == -1 and in_stick_zone:
		_stick_finger = finger_id
		if _floating_stick_enabled:
			_dynamic_stick_center = _clamp_dynamic_stick_center(pos)
		_update_stick_from_pos(pos)
		return true
	# 2) 右下动作与技能圆盘
	var hit_action := _hit_test_action(pos)
	if hit_action != "":
		_button_fingers[finger_id] = hit_action
		_action_pulses[hit_action] = 1.0
		_trigger_haptic(hit_action)
		action_triggered.emit(hit_action)
		queue_redraw()
		return true
	# 3) 右半屏空白区域单指滑动微调镜头（鼠标预览时不抢普通战斗点击，仅真触摸或上半右侧滑）
	if not is_mouse and _cam_finger == -1 and pos.x >= size.x * 0.44 and pos.y >= 116.0:
		_cam_finger = finger_id
		_cam_last_pos = pos
		_cam_drag_dist = 0.0
		return true
	return false

func _handle_pointer_drag(finger_id: int, pos: Vector2, relative: Vector2) -> bool:
	if finger_id == _stick_finger:
		_update_stick_from_pos(pos)
		return true
	if finger_id == _cam_finger:
		var delta := relative if relative.length_squared() > 0.0001 else (pos - _cam_last_pos)
		_cam_drag_dist += delta.length()
		_cam_last_pos = pos
		if delta.length_squared() > 0.0001:
			camera_dragged.emit(delta)
		return true
	if _button_fingers.has(finger_id):
		return true
	return false

func _handle_pointer_up(finger_id: int, canceled: bool = false) -> bool:
	if finger_id == _stick_finger:
		_stick_finger = -1
		_stick_vec = Vector2.ZERO
		move_vector_changed.emit(Vector2.ZERO)
		queue_redraw()
		return true
	if finger_id == _cam_finger:
		_cam_finger = -1
		if canceled or _cam_drag_dist >= 18.0:
			_last_cam_tap_ms = 0
			return true
		var now := Time.get_ticks_msec()
		if (_last_cam_tap_ms > 0 and now - _last_cam_tap_ms <= 340
				and _cam_last_pos.distance_to(_last_cam_tap_pos) <= 56.0):
			_last_cam_tap_ms = 0
			action_triggered.emit("camera_recenter")
			_trigger_haptic("camera_recenter")
		else:
			_last_cam_tap_ms = now
			_last_cam_tap_pos = _cam_last_pos
		return true
	if _button_fingers.has(finger_id):
		_button_fingers.erase(finger_id)
		queue_redraw()
		return true
	return false

func _update_stick_from_pos(pos: Vector2) -> void:
	var offset := pos - _get_active_stick_center()
	var dist := offset.length()
	var norm := clampf(dist / maxf(_stick_radius(), 0.001), 0.0, 1.0)
	var next_vec := Vector2.ZERO
	if norm > STICK_DEADZONE:
		var scaled := (norm - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
		next_vec = offset.normalized() * clampf(scaled, 0.0, 1.0)
	if not next_vec.is_equal_approx(_stick_vec):
		_stick_vec = next_vec
		move_vector_changed.emit(_stick_vec)
	queue_redraw()

func _trigger_haptic(action: String) -> void:
	if not GameState.is_haptics_enabled():
		return
	if OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios"):
		var ms := 24 if action in ["skill_f", "skill_e"] else 12
		if action == "camera_recenter":
			ms = 8
		Input.vibrate_handheld(ms)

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
	for act_key in _skill_hit_circles:
		var info: Dictionary = _skill_hit_circles[act_key]
		var c: Vector2 = info["center"]
		var r: float = float(info["radius"]) - 6.0
		var held := _button_fingers.values().has(act_key)
		var pulse := float(_action_pulses.get(act_key, 0.0))
		if held:
			draw_arc(c, r + 3.5, 0.0, TAU, 48, Color(1.0, 0.92, 0.55, 0.92), 3.0, true)
		if pulse > 0.01:
			draw_arc(c, r + 4.0 + (1.0 - pulse) * 14.0, 0.0, TAU, 48, Color(0.45, 0.95, 1.0, 0.82 * pulse), 2.2, true)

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
		var held := _button_fingers.values().has(act)
		var pulse := float(_action_pulses.get(act, 0.0))
		var draw_r := r * (0.91 if held else 1.0)
		var txt := str(btn["label"])
		if act == "lock_toggle":
			txt = "锁" if _locked_visual else "自"
			acc = Color(1.0, 0.84, 0.36) if _locked_visual else Color(0.62, 0.72, 0.84)

		draw_circle(c, draw_r + 2.5, Color(0.01, 0.016, 0.032, 0.86), true, -1.0, true)
		var bg := acc.darkened(0.66) if held else Color(0.05, 0.08, 0.15, 0.82)
		bg.a = 0.90 if held else 0.82
		draw_circle(c, draw_r, bg, true, -1.0, true)
		draw_arc(c, draw_r, 0.0, TAU, 40, acc, 2.2 if held else 1.8, true)
		if pulse > 0.01:
			draw_arc(c, draw_r + 3.0 + (1.0 - pulse) * 10.0, 0.0, TAU, 36, Color(acc.r, acc.g, acc.b, 0.78 * pulse), 2.0, true)
		var fs := roundi((17.0 if r >= 28.0 * _touch_scale else 15.0) * _touch_scale)
		draw_string_outline(font, Vector2(c.x - draw_r, c.y + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, 3, Color(0.01, 0.02, 0.05, 0.95))
		draw_string(font, Vector2(c.x - draw_r, c.y + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_CENTER, draw_r * 2.0, fs, acc.lightened(0.45))
